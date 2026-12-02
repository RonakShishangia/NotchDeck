import AppKit
import CoreAudio
import Darwin

/// An app that is playing or recording sound right now, as Core Audio reports it.
struct AudioApp: Equatable {
    let bundleID: String
    let name: String
    /// The app's own process, so it can be activated or have its icon read. Helper processes are folded into it.
    let pid: pid_t
    var isPlaying: Bool
    var isRecording: Bool
}

/// Which apps are making sound, from Core Audio's process objects. Reading them needs no permission and reveals
/// nothing but the app: no titles, no web addresses, no audio.
///
/// Core Audio's per-process change notifications aren't reliable, so updates come from three places: the process
/// list changing, the output device starting or stopping, and a light re-check every second or two that runs only
/// while the Mac is actually playing something. When nothing plays, nothing runs.
@MainActor
final class AudioActivityMonitor {
    private(set) var apps: [AudioApp] = []
    /// False when this Mac's Core Audio doesn't offer process objects; the tile then behaves as it did before.
    private(set) var isAvailable = true
    var onChange: (@MainActor () -> Void)?

    /// Re-check every second while the Home tab is on screen, every two seconds otherwise.
    var isFast = false {
        didSet { if isFast != oldValue { scheduleTimer() } }
    }

    private let queue = DispatchQueue(label: "app.notchdeck.audio-activity")
    private var isRunning = false
    private var deviceIsRunning = false
    private var outputDevice = AudioObjectID(kAudioObjectUnknown)
    private var timer: Timer?
    private var listeners: [(object: AudioObjectID, address: AudioObjectPropertyAddress, block: AudioObjectPropertyListenerBlock)] = []
    private var deviceListener: (object: AudioObjectID, address: AudioObjectPropertyAddress, block: AudioObjectPropertyListenerBlock)?

    func start() {
        guard !isRunning else { return }
        isRunning = true
        listen(to: AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList) { [weak self] in self?.scan() }
        listen(to: AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in
            self?.watchOutputDevice()
        }
        watchOutputDevice()
        scan()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        for listener in listeners {
            var address = listener.address
            AudioObjectRemovePropertyListenerBlock(listener.object, &address, queue, listener.block)
        }
        listeners.removeAll()
        unwatchOutputDevice()
        timer?.invalidate()
        timer = nil
        if !apps.isEmpty {
            apps = []
            onChange?()
        }
    }

    /// Reads the processes again now, and calls `completion` once `apps` reflects them.
    func refresh(completion: (@MainActor () -> Void)? = nil) {
        scan(completion: completion)
    }

    // MARK: - Reading

    private func scan(completion: (@MainActor () -> Void)? = nil) {
        guard isRunning else { return }
        queue.async { [weak self] in
            let processes = Self.readProcesses()
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                if let processes {
                    self.apply(processes)
                } else if self.isAvailable {
                    self.isAvailable = false
                    Log.media.notice("Core Audio process objects aren't available; other apps won't show in the tile")
                    self.onChange?()
                }
                self.scheduleTimer()
                completion?()
            }
        }
    }

    private func apply(_ processes: [RawProcess]) {
        var byApp: [String: AudioApp] = [:]
        for process in processes where process.isPlaying || process.isRecording {
            guard let app = Self.owningApp(pid: process.pid, bundleID: process.bundleID),
                let bundleID = app.bundleIdentifier, bundleID != Bundle.main.bundleIdentifier
            else { continue }
            var entry =
                byApp[bundleID]
                ?? AudioApp(
                    bundleID: bundleID, name: app.localizedName ?? bundleID, pid: app.processIdentifier,
                    isPlaying: false, isRecording: false)
            entry.isPlaying = entry.isPlaying || process.isPlaying
            entry.isRecording = entry.isRecording || process.isRecording
            byApp[bundleID] = entry
        }
        let updated = byApp.values.sorted { $0.bundleID < $1.bundleID }
        if updated != apps {
            apps = updated
            onChange?()
        }
    }

    private func scheduleTimer() {
        let needed = isRunning && (deviceIsRunning || apps.contains(where: \.isPlaying))
        let interval: TimeInterval = isFast ? 1 : 2
        if !needed {
            timer?.invalidate()
            timer = nil
            return
        }
        if let timer, timer.timeInterval == interval { return }
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.scan() }
        }
        timer.tolerance = interval * 0.25
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: - Core Audio

    private struct RawProcess {
        let pid: pid_t
        let bundleID: String?
        let isPlaying: Bool
        let isRecording: Bool
    }

    /// Every process Core Audio knows, or nil if this Mac can't list them.
    nonisolated private static func readProcesses() -> [RawProcess]? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return nil }

        return objects.compactMap { object in
            guard let pid: pid_t = value(object, kAudioProcessPropertyPID), pid > 0 else { return nil }
            let output: UInt32 = value(object, kAudioProcessPropertyIsRunningOutput) ?? 0
            let input: UInt32 = value(object, kAudioProcessPropertyIsRunningInput) ?? 0
            return RawProcess(pid: pid, bundleID: bundleID(object), isPlaying: output != 0, isRecording: input != 0)
        }
    }

    nonisolated private static func value<T: FixedWidthInteger>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> T? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var result: T = 0
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &result) == noErr ? result : nil
    }

    nonisolated private static func bundleID(_ object: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var string: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &string) == noErr, let string else { return nil }
        let value = string.takeRetainedValue() as String
        return value.isEmpty ? nil : value
    }

    private func listen(to object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ handler: @escaping @MainActor () -> Void) {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            Task { @MainActor in handler() }
        }
        if AudioObjectAddPropertyListenerBlock(object, &address, queue, block) == noErr {
            listeners.append((object, address, block))
        }
    }

    /// Follows the default output device's "running somewhere" flag: the cheapest signal that anything started or
    /// stopped playing.
    private func watchOutputDevice() {
        unwatchOutputDevice()
        let device: AudioObjectID? = Self.value(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice)
        guard let device, device != kAudioObjectUnknown else { return }
        outputDevice = device
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.deviceChanged() }
        }
        if AudioObjectAddPropertyListenerBlock(device, &address, queue, block) == noErr {
            deviceListener = (device, address, block)
        }
        deviceChanged()
    }

    private func unwatchOutputDevice() {
        if let listener = deviceListener {
            var address = listener.address
            AudioObjectRemovePropertyListenerBlock(listener.object, &address, queue, listener.block)
        }
        deviceListener = nil
        outputDevice = AudioObjectID(kAudioObjectUnknown)
        deviceIsRunning = false
    }

    private func deviceChanged() {
        let running: UInt32? = Self.value(outputDevice, kAudioDevicePropertyDeviceIsRunningSomewhere)
        deviceIsRunning = (running ?? 0) != 0
        scan()
    }

    // MARK: - Which app a process belongs to

    /// The regular app a sound-making process belongs to. Browsers play through helper processes (Chrome's helper,
    /// WebKit's shared GPU process), so this asks macOS which app is responsible for the process, then falls back
    /// to the helper's bundle ID. Background and system processes have no regular app and are skipped.
    static func owningApp(pid: pid_t, bundleID: String?) -> NSRunningApplication? {
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular { return app }
        if let responsible = responsiblePID?(pid), responsible > 0, responsible != pid,
            let app = NSRunningApplication(processIdentifier: responsible), app.activationPolicy == .regular
        {
            return app
        }
        if let bundleID, let parent = appBundleID(forHelper: bundleID) {
            return NSRunningApplication.runningApplications(withBundleIdentifier: parent)
                .first { $0.activationPolicy == .regular }
        }
        return nil
    }

    /// "com.google.Chrome.helper" and "com.google.Chrome.helper.renderer" belong to "com.google.Chrome".
    nonisolated static func appBundleID(forHelper bundleID: String) -> String? {
        guard let range = bundleID.range(of: ".helper", options: .caseInsensitive), range.lowerBound > bundleID.startIndex
        else { return nil }
        return String(bundleID[..<range.lowerBound])
    }

    /// `responsibility_get_pid_responsible_for_pid` (libsystem, private): the app that launched an XPC helper,
    /// for example Safari for WebKit's GPU process. Looked up at run time; when it's missing, only the bundle-ID
    /// fallback applies. Disclosed in SECURITY.md.
    nonisolated private static let responsiblePID: (@convention(c) (pid_t) -> pid_t)? = {
        guard let handle = dlopen(nil, RTLD_NOW), let symbol = dlsym(handle, "responsibility_get_pid_responsible_for_pid") else {
            return nil
        }
        return unsafeBitCast(symbol, to: (@convention(c) (pid_t) -> pid_t).self)
    }()
}
