import AppKit
import SwiftUI

/// Which way the app reads, taken from the language it is shown in.
///
/// macOS mirrors windows and menus only when the whole Mac uses a right-to-left language. Someone who picks Arabic for
/// NotchDeck alone would otherwise get Arabic text in a left-to-right layout.
enum ReadingDirection {
    static var current: LayoutDirection { of(language: Bundle.main.preferredLocalizations.first ?? "en") }

    static func of(language: String) -> LayoutDirection {
        Locale.Language(identifier: language).characterDirection == .rightToLeft ? .rightToLeft : .leftToRight
    }
}

extension View {
    /// For the root view of every window.
    func followsReadingDirection() -> some View { environment(\.layoutDirection, ReadingDirection.current) }
}

extension NSMenu {
    func followReadingDirection() {
        userInterfaceLayoutDirection = ReadingDirection.current == .rightToLeft ? .rightToLeft : .leftToRight
    }
}
