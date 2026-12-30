import AppKit
import AudioToolbox
import CoreAudio

/// Decides when a new volume or brightness reading is a change someone made.
struct LevelWatch {
    /// Smaller steps than this don't start a pop-up. It keeps out the slow drift of automatic brightness.
    var threshold: Double
    private var last: Double?
    private var shownAt: Date?

    init(threshold: Double) { self.threshold = threshold }

    /// Whether to show this reading. The first is only where things stand. While a pop-up is up, every change counts,
    /// so the bar follows.
    mutating func update(_ level: Double, at now: Date) -> Bool {
        guard let last else {
            self.last = level
            return false
        }
        let change = abs(level - last)
        self.last = level
        let isShowing = shownAt.map { now.timeIntervalSince($0) < 1.6 } ?? false
        guard change > 0.001, isShowing || change >= threshold else { return false }
        shownAt = now
        return true
    }
}

/// Shows volume and brightness in the notch as they change. Both are off until you turn them on.
///
/// It only reads the levels. macOS keeps showing its own display too, because no app can turn that off.
@MainActor
final class LevelMonitor: ObservableObject {
    @Published var showsVolume: Bool = UserDefaults.standard.bool(forKey: "volumePopups") {
        didSet {
            UserDefaults.standard.set(showsVolume, forKey: "volumePopups")
            startVolume()
        }
    }
    @Published var showsBrightness: Bool = UserDefaults.standard.bool(forKey: "brightnessPopups") {
        didSet {
            UserDefaults.standard.set(showsBrightness, forKey: "brightnessPopups")
            startBrightness()
        }
    }

    var onPeek: ((Peek) -> Void)?

    func start() {
        startVolume()
        startBrightness()
    }

    static func volumePeek(level: Double, muted: Bool) -> Peek {
        let shown = muted ? 0 : level
        let symbol =
            shown == 0
            ? "speaker.slash.fill" : shown < 0.34 ? "speaker.wave.1.fill" : shown < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        return Peek(
            symbol: symbol, title: muted ? String(localized: "Muted") : String(localized: "Volume"), tint: .white, duration: 1.6,
            topic: "level", level: shown)
    }

    static func brightnessPeek(level: Double) -> Peek {
        Peek(symbol: "sun.max.fill", title: String(localized: "Brightness"), tint: .white, duration: 1.6, topic: "level", level: level)
    }

    // MARK: - Volume

    private var volumeWatch = LevelWatch(threshold: 0)
    private var wasMuted: Bool?
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var deviceListener: AudioObjectPropertyListenerBlock?

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static let volumeAddress = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
    private static let muteAddress = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
    private static let outputAddress = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)

    private static func read<Value>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ initial: Value) -> Value? {
        var address = address
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        guard AudioObjectHasProperty(object, &address) else { return nil }
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }
        guard status == noErr else { return nil }
        return value
    }

    /// Core Audio says when the volume, mute or output device changes, so nothing is polled.
    private func startVolume() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var output = Self.outputAddress
        if let deviceListener {
            AudioObjectRemovePropertyListenerBlock(system, &output, .main, deviceListener)
            self.deviceListener = nil
        }
        follow(AudioObjectID(kAudioObjectUnknown))
        guard showsVolume else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.followDefaultDevice() }
        }
        AudioObjectAddPropertyListenerBlock(system, &output, .main, listener)
        deviceListener = listener
        followDefaultDevice()
    }

    private func followDefaultDevice() {
        follow(
            Self.read(AudioObjectID(kAudioObjectSystemObject), Self.outputAddress, AudioObjectID(0)) ?? AudioObjectID(kAudioObjectUnknown))
    }

    private func follow(_ new: AudioObjectID) {
        var addresses = [Self.volumeAddress, Self.muteAddress]
        if let volumeListener, device != kAudioObjectUnknown {
            for index in addresses.indices { AudioObjectRemovePropertyListenerBlock(device, &addresses[index], .main, volumeListener) }
        }
        volumeListener = nil
        device = new
        // Another device has a level of its own. Switching to it isn't a volume change.
        volumeWatch = LevelWatch(threshold: 0)
        wasMuted = nil
        guard device != kAudioObjectUnknown else { return }
        readVolume()
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.readVolume() }
        }
        for index in addresses.indices { AudioObjectAddPropertyListenerBlock(device, &addresses[index], .main, listener) }
        volumeListener = listener
    }

    private func readVolume() {
        guard let level = Self.read(device, Self.volumeAddress, Float32(0)) else { return }
        let muted = Self.read(device, Self.muteAddress, UInt32(0)) == 1
        let muteChanged = wasMuted.map { $0 != muted } ?? false
        wasMuted = muted
        let levelChanged = volumeWatch.update(Double(level), at: Date())
        if levelChanged || muteChanged { onPeek?(Self.volumePeek(level: Double(level), muted: muted)) }
    }

    // MARK: - Brightness

    private var brightnessWatch = LevelWatch(threshold: 0.04)
    private var brightnessTimer: Timer?

    /// macOS has no public way to read the built-in display's brightness, so this asks the framework the system
    /// itself uses. If a macOS update removes it, the switch in Settings is unavailable and nothing else changes.
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private static let getBrightness: GetBrightness? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
            let function = dlsym(library, "DisplayServicesGetBrightness")
        else { return nil }
        return unsafeBitCast(function, to: GetBrightness.self)
    }()

    static var canReadBrightness: Bool { brightness() != nil }

    private static func brightness() -> Double? {
        guard let getBrightness,
            let display = NSScreen.screens.compactMap(\.displayID).first(where: { CGDisplayIsBuiltin($0) != 0 })
        else { return nil }
        var value: Float = 0
        return getBrightness(display, &value) == 0 ? Double(value) : nil
    }

    /// Read twice a second, only while this is on. One reading takes less than a tenth of a millisecond.
    private func startBrightness() {
        brightnessTimer?.invalidate()
        brightnessTimer = nil
        brightnessWatch = LevelWatch(threshold: 0.04)
        guard showsBrightness, Self.getBrightness != nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let level = Self.brightness() else { return }
                if self.brightnessWatch.update(level, at: Date()) { self.onPeek?(Self.brightnessPeek(level: level)) }
            }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        brightnessTimer = timer
    }
}
