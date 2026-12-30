@preconcurrency import AVFoundation
import Speech

/// Turns speech into words for the teleprompter, only on this Mac. It listens only while the teleprompter plays with
/// Follow my voice on, and refuses to start if macOS would have to send the sound to Apple.
@MainActor
final class VoiceListener: ObservableObject {
    enum Problem: Equatable {
        case microphone, speech, unavailable, failed

        var message: String {
            switch self {
            case .microphone: String(localized: "NotchDeck isn't allowed to use the microphone.")
            case .speech: String(localized: "NotchDeck isn't allowed to recognise speech.")
            case .unavailable: String(localized: "On-device speech recognition isn't available for your language.")
            case .failed: String(localized: "The microphone couldn't be started.")
            }
        }
    }

    @Published private(set) var isListening = false
    @Published private(set) var problem: Problem?
    var onWords: ((String) -> Void)?

    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    /// Bumped on each start and stop, so answers from an earlier session are ignored.
    private var session = 0
    private var failures = 0

    func start() {
        guard !isListening else { return }
        problem = nil
        session += 1
        let session = session
        isListening = true
        Task {
            let problem = await Self.askPermission()
            guard session == self.session else { return }
            if let problem { fail(problem) } else { listen() }
        }
    }

    func stop() {
        session += 1
        isListening = false
        failures = 0
        task?.cancel()
        task = nil
        request?.endAudio()
        request = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func fail(_ problem: Problem) {
        stop()
        self.problem = problem
    }

    /// macOS asks the first time only.
    private nonisolated static func askPermission() async -> Problem? {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { return .microphone }
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        return speech == .authorized ? nil : .speech
    }

    private func listen() {
        guard let recognizer = SFSpeechRecognizer(), recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            return fail(.unavailable)
        }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return fail(.failed) }
        let feed = AudioFeed()
        Self.tap(input, format, feed)
        engine.prepare()
        do { try engine.start() } catch { return fail(.failed) }
        self.engine = engine
        recognize(with: recognizer, feed: feed)
    }

    /// Called on an audio thread, so it's kept off the main actor.
    private nonisolated static func tap(_ input: AVAudioInputNode, _ format: AVAudioFormat, _ feed: AudioFeed) {
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { buffer, _ in feed.append(buffer) }
    }

    /// One request ends at a long pause, so the next one starts straight away.
    private func recognize(with recognizer: SFSpeechRecognizer, feed: AudioFeed) {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        feed.set(request)
        self.request = request
        let session = session
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isOver = error != nil || result?.isFinal == true
            let failed = error != nil && text == nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, session == self.session, request === self.request else { return }
                    if let text, !text.isEmpty {
                        self.failures = 0
                        self.onWords?(text)
                    }
                    guard isOver else { return }
                    // Silence ends a request with an error, so only several in a row are a problem.
                    self.failures += failed ? 1 : 0
                    guard self.failures < 8 else { return self.fail(.failed) }
                    self.request = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + (failed ? 0.4 : 0)) { [weak self] in
                        MainActor.assumeIsolated {
                            guard let self, session == self.session else { return }
                            self.recognize(with: recognizer, feed: feed)
                        }
                    }
                }
            }
        }
    }
}

/// Passes sound from the microphone to whichever request is current.
private final class AudioFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func set(_ new: SFSpeechAudioBufferRecognitionRequest) { lock.withLock { request = new } }
    func append(_ buffer: AVAudioPCMBuffer) { lock.withLock { request?.append(buffer) } }
}
