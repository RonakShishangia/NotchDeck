import Foundation
import Testing

@testable import NotchDeck

@Suite("Update configuration")
struct UpdateConfigurationTests {
    /// A real-shaped public key: 32 bytes, base64, like `generate_keys` prints.
    private let publicKey = Data(repeating: 7, count: 32).base64EncodedString()
    private let feed = "https://example.github.io/NotchDeck/appcast.xml"

    @Test func aHTTPSFeedAndAKeyAreConfigured() {
        let configuration = UpdateConfiguration(feedURL: feed, publicEDKey: publicKey)
        #expect(configuration.isConfigured)
        #expect(configuration.feedURL?.host() == "example.github.io")
    }

    @Test func theInfoPlistPlaceholdersAreNotConfigured() {
        let configuration = UpdateConfiguration(
            feedURL: "https://OWNER.github.io/NotchDeck/appcast.xml", publicEDKey: "PASTE_PUBLIC_KEY_FROM_generate_keys")
        #expect(!configuration.isConfigured)
    }

    @Test func missingValuesAreNotConfigured() {
        #expect(!UpdateConfiguration(feedURL: nil, publicEDKey: publicKey).isConfigured)
        #expect(!UpdateConfiguration(feedURL: feed, publicEDKey: nil).isConfigured)
        #expect(!UpdateConfiguration(feedURL: "", publicEDKey: "").isConfigured)
    }

    @Test func aPlainHTTPFeedIsRefused() {
        #expect(!UpdateConfiguration(feedURL: "http://example.com/appcast.xml", publicEDKey: publicKey).isConfigured)
    }

    @Test func aKeyOfTheWrongLengthIsRefused() {
        let short = Data(repeating: 7, count: 16).base64EncodedString()
        #expect(!UpdateConfiguration(feedURL: feed, publicEDKey: short).isConfigured)
    }

    @MainActor @Test func anUnconfiguredControllerStaysOff() {
        let updates = UpdateController(configuration: UpdateConfiguration(feedURL: nil, publicEDKey: nil))
        updates.start()
        #expect(!updates.isAvailable)
        #expect(!updates.canCheckForUpdates)
    }
}
