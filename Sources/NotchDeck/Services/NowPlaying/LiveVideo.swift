import AppKit
import CoreMedia
import CoreVideo
import QuartzCore
import ScreenCaptureKit

/// Shows the window of the app holding the Home tile live, cropped to its moving part (the video). Opt-in, needs
/// Screen Recording, and captures only while the notch is open on Home. Frames go straight to a layer: nothing is
/// recorded, stored or sent, and SwiftUI never redraws per frame.
@MainActor
final class LiveVideo: NSObject, ObservableObject {
    enum State: Equatable {
        case off
        /// On, but Screen Recording isn't allowed yet.
        case needsPermission
        case starting
        case live
        /// The app's window couldn't be captured (no suitable window, or macOS refused).
        case unavailable
    }

    @Published private(set) var state: State = .off
    @Published var isEnabled: Bool = UserDefaults.standard.bool(forKey: "liveVideo") {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: "liveVideo")
            if isEnabled && !Self.hasPermission { Self.requestPermission() }
            reconcile()
        }
    }

    /// The layer the tile hosts. Frames and the crop are set on it directly.
    let layer: CALayer = {
        let layer = CALayer()
        layer.contentsGravity = .resizeAspect
        layer.backgroundColor = NSColor.black.cgColor
        return layer
    }()

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows macOS's Screen Recording prompt the first time; after that, macOS expects the user in System Settings.
    static func requestPermission() {
        if !CGRequestScreenCaptureAccess() { Log.media.info("Screen Recording isn't allowed yet") }
    }

    private var target: AudioApp?
    private var isVisible = false
    private var stream: SCStream?
    private var streamBundleID: String?
    private var generation = 0
    private let output = LiveFrameOutput()

    override init() {
        super.init()
        output.onFrame = { [weak self] surface, crop in self?.show(surface, crop: crop) }
    }

    /// Called whenever the tile's app or the notch's visibility changes.
    func update(app: AudioApp?, visible: Bool) {
        target = app
        isVisible = visible
        reconcile()
    }

    /// Re-checks the permission, for example after the user comes back from System Settings.
    func refresh() {
        reconcile()
    }

    private func reconcile() {
        let wanted = isEnabled && isVisible ? target : nil
        if let wanted, wanted.bundleID == streamBundleID, stream != nil || state == .starting { return }
        stop()
        guard let app = wanted else {
            state = .off
            return
        }
        guard Self.hasPermission else {
            state = .needsPermission
            return
        }
        start(app)
    }

    private func start(_ app: AudioApp) {
        state = .starting
        streamBundleID = app.bundleID
        generation += 1
        let current = generation
        Task { [weak self] in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                guard let self, self.generation == current else { return }
                let candidates = content.windows.map {
                    WindowCandidate(
                        id: $0.windowID, bundleID: $0.owningApplication?.bundleIdentifier, frame: $0.frame,
                        layer: $0.windowLayer, isOnScreen: $0.isOnScreen)
                }
                guard let best = Self.bestWindow(candidates, bundleID: app.bundleID),
                    let window = content.windows.first(where: { $0.windowID == best.id })
                else {
                    self.state = .unavailable
                    return
                }
                let stream = SCStream(
                    filter: SCContentFilter(desktopIndependentWindow: window),
                    configuration: Self.configuration(for: window.frame.size), delegate: self)
                try stream.addStreamOutput(self.output, type: .screen, sampleHandlerQueue: self.output.queue)
                self.output.reset()
                try await stream.startCapture()
                guard self.generation == current else {
                    try? await stream.stopCapture()
                    return
                }
                self.stream = stream
            } catch {
                guard let self, self.generation == current else { return }
                Log.media.error("Live video couldn't start: \(error.localizedDescription, privacy: .public)")
                self.state = .unavailable
            }
        }
    }

    private func stop() {
        generation += 1
        if let stream {
            Task { try? await stream.stopCapture() }
        }
        stream = nil
        streamBundleID = nil
        layer.contents = nil
    }

    private func show(_ surface: IOSurface, crop: CGRect?) {
        guard stream != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = surface
        layer.contentsRect = crop.map(Self.layerContentsRect(forTopLeft:)) ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        CATransaction.commit()
        if state != .live { state = .live }
    }

    /// Up to 960 pixels wide at 30 frames a second, without the pointer: enough for a 180-point tile, light on power.
    private static func configuration(for size: CGSize) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        let scale = min(1, 960 / max(size.width, 1))
        configuration.width = max(64, Int(size.width * scale))
        configuration.height = max(36, Int(size.height * scale))
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = false
        configuration.queueDepth = 3
        return configuration
    }

    // MARK: - Pure helpers

    struct WindowCandidate: Equatable {
        let id: CGWindowID
        let bundleID: String?
        let frame: CGRect
        let layer: Int
        let isOnScreen: Bool
    }

    /// The app's main content window: a normal window big enough to hold a video, on screen if possible, then the
    /// largest. Menus, panels and tiny windows are skipped.
    nonisolated static func bestWindow(_ windows: [WindowCandidate], bundleID: String) -> WindowCandidate? {
        windows
            .filter { $0.bundleID == bundleID && $0.layer == 0 && $0.frame.width >= 160 && $0.frame.height >= 90 }
            .max { score($0) < score($1) }
    }

    nonisolated private static func score(_ window: WindowCandidate) -> CGFloat {
        (window.isOnScreen ? 1_000_000_000 : 0) + window.frame.width * window.frame.height
    }

    /// Core Animation measures `contentsRect` from the bottom of the image; the crop is measured from the top.
    nonisolated static func layerContentsRect(forTopLeft rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
    }
}

#if DEBUG
    extension LiveVideo {
        /// Shows the live state without capturing anything, for `--snapshot` renders.
        func debugShowLive() {
            state = .live
        }
    }
#endif

extension LiveVideo: SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            guard self.stream === stream else { return }
            Log.media.error("Live video stopped: \(error.localizedDescription, privacy: .public)")
            self.stream = nil
            self.streamBundleID = nil
            self.layer.contents = nil
            self.state = .unavailable
        }
    }
}

/// Receives frames on its own queue, tracks motion and hands each frame's surface to the main thread.
final class LiveFrameOutput: NSObject, SCStreamOutput {
    let queue = DispatchQueue(label: "app.notchdeck.live-video", qos: .userInteractive)
    var onFrame: (@MainActor (IOSurface, CGRect?) -> Void)?

    private var motion = MotionCrop()
    private var framesSinceEvaluation = 0

    func reset() {
        queue.async { [weak self] in
            self?.motion = MotionCrop()
            self?.framesSinceEvaluation = 0
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid, Self.isComplete(sampleBuffer),
            let pixelBuffer = sampleBuffer.imageBuffer,
            let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue()
        else { return }

        if let grid = MotionCrop.grid(from: pixelBuffer) { motion.add(grid) }
        framesSinceEvaluation += 1
        if framesSinceEvaluation >= 15 {
            framesSinceEvaluation = 0
            motion.evaluate()
        }
        let crop = motion.crop
        let deliver = onFrame
        let unmanagedSurface = Unmanaged.passRetained(surface)
        DispatchQueue.main.async {
            let surface = unmanagedSurface.takeRetainedValue()
            MainActor.assumeIsolated { deliver?(surface, crop) }
        }
    }

    /// Screen capture also sends idle and blank frames; only complete ones carry a new picture.
    private static func isComplete(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let raw = attachments.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw)
        else { return false }
        return status == .complete
    }
}

/// Finds the part of a window that keeps changing, which in a browser or player is the video, so the tile can crop
/// to it instead of showing the whole window shrunk down. It works on a coarse grid of brightness values, never on
/// the picture itself, and remembers motion for a few seconds so still scenes don't shrink the crop.
struct MotionCrop {
    static let columns = 48
    static let rows = 27

    /// The video's area as a share of the window, measured from the top-left. Nil means show the whole window.
    private(set) var crop: CGRect?

    private var previous: [UInt8]?
    private var heat = [Float](repeating: 0, count: MotionCrop.columns * MotionCrop.rows)
    private var lastBox: CGRect?

    /// Per-frame decay: a cell that changed in roughly the last five seconds still counts.
    private static let decay: Float = 0.985
    private static let hotLevel: Float = 0.25

    mutating func add(_ grid: [UInt8]) {
        defer { previous = grid }
        guard let previous, previous.count == grid.count, grid.count == heat.count else { return }
        for index in grid.indices {
            let changed = abs(Int(grid[index]) - Int(previous[index])) > 8
            heat[index] = heat[index] * Self.decay + (changed ? 1 : 0)
        }
    }

    /// Updates `crop` from recent motion. Called a couple of times a second.
    mutating func evaluate() {
        var minX = Self.columns, minY = Self.rows, maxX = -1, maxY = -1, hot = 0
        for y in 0..<Self.rows {
            for x in 0..<Self.columns where heat[y * Self.columns + x] > Self.hotLevel {
                hot += 1
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        // Too little motion (a paused video, a blinking caret): keep the current crop.
        guard hot >= 8 else { return }
        let box = CGRect(
            x: CGFloat(minX) / CGFloat(Self.columns), y: CGFloat(minY) / CGFloat(Self.rows),
            width: CGFloat(maxX - minX + 1) / CGFloat(Self.columns), height: CGFloat(maxY - minY + 1) / CGFloat(Self.rows))
        // A tiny moving area is a spinner or an animated icon, not a video.
        guard box.width * box.height >= 0.03 else { return }
        defer { lastBox = box }
        // Only follow a box that held steady since the last check, so the crop doesn't jitter.
        guard let lastBox, Self.isClose(lastBox, box) else { return }
        crop = box.width * box.height > 0.85 ? nil : box
    }

    private static func isClose(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 0.05 && abs(a.minY - b.minY) < 0.05 && abs(a.maxX - b.maxX) < 0.05 && abs(a.maxY - b.maxY) < 0.05
    }

    /// Samples a BGRA frame at the centre of each grid cell and returns the brightness of each.
    static func grid(from pixelBuffer: CVPixelBuffer) -> [UInt8]? {
        guard CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_32BGRA else { return nil }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard width >= columns, height >= rows else { return nil }
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        var grid = [UInt8](repeating: 0, count: columns * rows)
        for row in 0..<rows {
            let y = (row * height + height / 2) / rows
            for column in 0..<columns {
                let x = (column * width + width / 2) / columns
                let pixel = pixels + y * bytesPerRow + x * 4
                // BGRA: weight green most, like the eye does.
                let luma = (Int(pixel[2]) * 77 + Int(pixel[1]) * 150 + Int(pixel[0]) * 29) >> 8
                grid[row * columns + column] = UInt8(luma)
            }
        }
        return grid
    }
}
