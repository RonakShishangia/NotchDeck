// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "NotchDeck",
    platforms: [.macOS(.v14)],
    dependencies: [
        // In-app updates. The only third-party dependency; build.sh embeds and signs Sparkle.framework.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1")
    ],
    targets: [
        // Shared by the app and its Claude Code hook. Foundation only, so the hook starts fast.
        .target(name: "AgentWire", path: "Sources/AgentWire"),
        // Bundled next to the app's executable as notchdeck-hook.
        .executableTarget(name: "notchdeck-hook", dependencies: ["AgentWire"], path: "Sources/NotchDeckHook"),
        .executableTarget(
            name: "NotchDeck",
            dependencies: ["AgentWire", .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/NotchDeck",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("EventKit"),
                .linkedFramework("Speech"),
                .linkedFramework("Contacts"),
                .linkedFramework("CoreLocation"),
                .linkedLibrary("sqlite3"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("IOKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("QuickLookThumbnailing"),
                // Find Sparkle.framework in NotchDeck.app/Contents/Frameworks, and next to the binary in .build.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@loader_path"]),
            ]
        ),
        .testTarget(
            name: "NotchDeckTests",
            dependencies: ["NotchDeck", "AgentWire"],
            path: "Tests/NotchDeckTests"
        ),
    ]
)
