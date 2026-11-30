import AppKit
import Combine
import Sparkle

/// The Sparkle settings read from Info.plist: the appcast address (`SUFeedURL`) and the EdDSA public key
/// that every update must be signed with (`SUPublicEDKey`).
///
/// Builds that still carry the placeholder values (forks, local builds before the key pair exists) are
/// "not configured": the updater never starts, so it can't make network requests or show errors.
struct UpdateConfiguration: Equatable {
    var feedURL: URL?
    var publicEDKey: String?

    init(feedURL: String?, publicEDKey: String?) {
        self.feedURL = feedURL.flatMap(URL.init(string:))
        self.publicEDKey = publicEDKey
    }

    init(bundle: Bundle) {
        self.init(
            feedURL: bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String,
            publicEDKey: bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        )
    }

    /// An HTTPS feed and a base64 Ed25519 public key (32 bytes), which is what `generate_keys` prints.
    var isConfigured: Bool {
        guard let feedURL, feedURL.scheme == "https", feedURL.host() != nil else { return false }
        guard let publicEDKey, let key = Data(base64Encoded: publicEDKey) else { return false }
        return key.count == 32
    }
}

/// In-app updates through Sparkle: the status menu's "Check for Updates…" and the toggle in Settings › General.
///
/// NotchDeck has no Dock icon, so it opts in to Sparkle's gentle reminders: an update found by a background
/// check doesn't steal focus, and the status menu offers it as "Update Available…" until the user looks at it.
@MainActor
final class UpdateController: NSObject, ObservableObject {
    /// False when Info.plist has no real feed and key; the menu item and the Settings controls are then disabled.
    let isAvailable: Bool
    /// Where update checks go, for the explanation in Settings.
    let feedHost: String?

    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var hasPendingUpdate = false
    @Published var automaticallyChecksForUpdates = false {
        didSet {
            guard isAvailable, updater.automaticallyChecksForUpdates != automaticallyChecksForUpdates else { return }
            updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        }
    }

    // Created on first use, so a build that isn't configured never loads Sparkle's updater at all.
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self)
    private var updater: SPUUpdater { controller.updater }
    private var cancellables = Set<AnyCancellable>()

    init(configuration: UpdateConfiguration = UpdateConfiguration(bundle: .main)) {
        isAvailable = configuration.isConfigured
        feedHost = configuration.feedURL?.host()
        super.init()
    }

    /// Starts the updater, which schedules background checks if the user allowed them. Call once at launch.
    func start() {
        guard isAvailable else {
            Log.updates.notice("Updates are off: SUFeedURL and SUPublicEDKey aren't set in Info.plist")
            return
        }
        controller.startUpdater()

        updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in self?.canCheckForUpdates = value }
            .store(in: &cancellables)
        // Sparkle changes this itself when it asks for permission on the second launch.
        updater.publisher(for: \.automaticallyChecksForUpdates)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                guard let self, self.automaticallyChecksForUpdates != value else { return }
                self.automaticallyChecksForUpdates = value
            }
            .store(in: &cancellables)
        Log.updates.info("Updater started, feed host \(self.feedHost ?? "?", privacy: .public)")
    }

    /// Shows Sparkle's update window and checks now, or brings back an update that was already found.
    func checkForUpdates() {
        guard isAvailable else { return }
        controller.checkForUpdates(nil)
    }
}

extension UpdateController: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        // A user-initiated check already has the user's attention.
        if !state.userInitiated {
            hasPendingUpdate = true
            Log.updates.info("Update \(update.displayVersionString, privacy: .public) found by a scheduled check")
        }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        hasPendingUpdate = false
    }

    func standardUserDriverWillFinishUpdateSession() {
        hasPendingUpdate = false
    }
}
