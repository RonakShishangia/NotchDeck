@preconcurrency import AVFoundation
import AppKit

/// Live camera mirror. The session runs only while `setActive(true)` — i.e. while the
/// Mirror tab is on screen — so the green camera light never stays on in the background.
@MainActor
final class CameraController: NSObject, ObservableObject {
    @Published private(set) var status: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published private(set) var devices: [AVCaptureDevice] = []
    @Published private(set) var isRunning = false
    @Published var selectedDeviceID: String? {
        didSet {
            guard oldValue != selectedDeviceID, isActive else { return }
            configureAndStart()
        }
    }
    @Published var mirrored: Bool = UserDefaults.standard.object(forKey: "cameraMirrored") as? Bool ?? true {
        didSet { UserDefaults.standard.set(mirrored, forKey: "cameraMirrored") }
    }

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "app.notchdeck.camera")
    private var isActive = false

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        if active { start() } else { stop() }
    }

    func openPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") else { return }
        NSWorkspace.shared.open(url)
    }

    func openPhotoBooth() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.PhotoBooth") else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    // MARK: - Session

    private func start() {
        status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            refreshDevices()
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Log.camera.info("Camera access \(granted ? "granted" : "denied", privacy: .public)")
                Task { @MainActor in
                    guard let self else { return }
                    self.status = granted ? .authorized : .denied
                    if granted && self.isActive {
                        self.refreshDevices()
                        self.configureAndStart()
                    }
                }
            }
        default:
            break
        }
    }

    private func refreshDevices() {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video,
            position: .unspecified
        )
        devices = discovery.devices
        if selectedDeviceID == nil || !devices.contains(where: { $0.uniqueID == selectedDeviceID }) {
            let preferred = devices.first { $0.deviceType == .builtInWideAngleCamera } ?? devices.first
            // Assign the backing value without triggering a second configure via didSet.
            isActive = false
            selectedDeviceID = preferred?.uniqueID
            isActive = true
        }
    }

    private func configureAndStart() {
        let device = devices.first { $0.uniqueID == selectedDeviceID } ?? AVCaptureDevice.default(for: .video)
        guard let device else { return }
        let session = self.session
        sessionQueue.async { [weak self] in
            session.beginConfiguration()
            for input in session.inputs { session.removeInput(input) }
            do {
                let input = try AVCaptureDeviceInput(device: device)
                if session.canAddInput(input) {
                    session.addInput(input)
                } else {
                    Log.camera.error("Session rejected camera input")
                }
            } catch {
                Log.camera.error("Could not open camera: \(error.localizedDescription, privacy: .public)")
            }
            if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
            session.commitConfiguration()
            if !session.isRunning { session.startRunning() }
            let running = session.isRunning
            Task { @MainActor in
                guard let self else { return }
                self.isRunning = running
                // The tab may have closed while the camera was starting.
                if !self.isActive { self.stop() }
            }
        }
    }

    private func stop() {
        let session = self.session
        sessionQueue.async { [weak self] in
            if session.isRunning { session.stopRunning() }
            Task { @MainActor in self?.isRunning = false }
        }
    }
}
