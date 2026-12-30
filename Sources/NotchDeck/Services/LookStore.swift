import AppKit
import SwiftUI

/// A colour as three numbers from 0 to 1, for the sums that decide how colours look in the notch.
struct RGB: Equatable {
    var red: Double
    var green: Double
    var blue: Double

    init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init?(_ color: NSColor) {
        guard let color = color.usingColorSpace(.sRGB) else { return nil }
        self.init(color.redComponent, color.greenComponent, color.blueComponent)
    }

    /// "#FF9F43", with or without the #.
    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = Int(digits, radix: 16) else { return nil }
        self.init(Double(value >> 16 & 255) / 255, Double(value >> 8 & 255) / 255, Double(value & 255) / 255)
    }

    var hex: String {
        let parts = [red, green, blue].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
    }

    var color: Color { Color(red: red, green: green, blue: blue) }

    /// Relative luminance, as WCAG defines it.
    var luminance: Double {
        func linear(_ value: Double) -> Double { value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    func mixed(with other: RGB, _ amount: Double) -> RGB {
        RGB(red + (other.red - red) * amount, green + (other.green - green) * amount, blue + (other.blue - blue) * amount)
    }

    /// The same colour, lightened only as far as needed. The accent sits on black and carries black text, so a dark
    /// one would be unreadable: this keeps at least 7:1 against black.
    var readableOnBlack: RGB {
        var result = self
        var amount = 0.0
        while result.luminance < 0.3, amount < 1 {
            amount += 0.05
            result = mixed(with: RGB(1, 1, 1), amount)
        }
        return result
    }
}

enum AccentStyle: String, CaseIterable, Identifiable {
    case amber, coral, pink, violet, sky, mint, mac, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .amber: String(localized: "Amber")
        case .coral: String(localized: "Coral")
        case .pink: String(localized: "Pink")
        case .violet: String(localized: "Violet")
        case .sky: String(localized: "Sky")
        case .mint: String(localized: "Mint")
        case .mac: String(localized: "Match my Mac")
        case .custom: String(localized: "Custom")
        }
    }

    /// Nil where the colour comes from somewhere else.
    var preset: RGB? {
        switch self {
        case .amber: RGB(1.0, 0.624, 0.263)  // #FF9F43
        case .coral: RGB(1.0, 0.5, 0.45)
        case .pink: RGB(1.0, 0.55, 0.77)
        case .violet: RGB(0.75, 0.62, 1.0)
        case .sky: RGB(0.4, 0.78, 1.0)
        case .mint: RGB(0.4, 0.9, 0.7)
        case .mac, .custom: nil
        }
    }

    func resolve(custom: RGB, mac: RGB?) -> RGB {
        let amber = RGB(1.0, 0.624, 0.263)
        return switch self {
        case .mac: (mac ?? amber).readableOnBlack
        case .custom: custom.readableOnBlack
        default: preset ?? amber
        }
    }
}

/// A quiet scene behind the open notch.
enum Atmosphere: String, CaseIterable, Identifiable {
    case none, aurora, rain, snow, fireflies

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: String(localized: "Off")
        case .aurora: String(localized: "Aurora")
        case .rain: String(localized: "Rain")
        case .snow: String(localized: "Snow")
        case .fireflies: String(localized: "Fireflies")
        }
    }
}

/// Everything in Settings › Appearance beyond the glass itself. All of it is off, or as it always was, until changed.
@MainActor
final class LookStore: ObservableObject {
    @Published var accentStyle: AccentStyle { didSet { save(accentStyle.rawValue, "accentStyle"); refreshAccent() } }
    @Published var customAccent: RGB { didSet { save(customAccent.hex, "customAccent"); refreshAccent() } }
    /// What `Theme.accent` is now. Views that show it are rebuilt when this changes.
    @Published private(set) var accent: RGB
    @Published var glows: Bool { didSet { save(glows, "colourGlow") } }
    @Published var atmosphere: Atmosphere { didSet { save(atmosphere.rawValue, "atmosphere") } }
    @Published var partyMode: Bool { didSet { save(partyMode, "partyMode") } }
    /// The colour of the current album art, for the glow and Party Mode.
    @Published var artworkColor: RGB?

    private let defaults: UserDefaults
    private var observer: NSObjectProtocol?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let style = AccentStyle(rawValue: defaults.string(forKey: "accentStyle") ?? "") ?? .amber
        let custom = RGB(hex: defaults.string(forKey: "customAccent") ?? "") ?? RGB(0.55, 0.85, 1)
        accentStyle = style
        customAccent = custom
        accent = style.resolve(custom: custom, mac: RGB(.controlAccentColor))
        glows = defaults.bool(forKey: "colourGlow")
        atmosphere = Atmosphere(rawValue: defaults.string(forKey: "atmosphere") ?? "") ?? .none
        partyMode = defaults.bool(forKey: "partyMode")
        Theme.accent = accent.color
        observer = NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) {
            [weak self] _ in MainActor.assumeIsolated { self?.refreshAccent() }
        }
    }

    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }

    private func refreshAccent() {
        let new = accentStyle.resolve(custom: customAccent, mac: RGB(.controlAccentColor))
        guard new != accent else { return }
        Theme.accent = new.color
        accent = new
    }

    /// The colour behind the notch, or nil for none.
    func glow(for activity: LiveActivity, isExpanded: Bool, isStandby: Bool) -> Color? {
        guard glows else { return nil }
        switch activity {
        case .media: return (artworkColor ?? accent).vivid.color
        case .timer, .download: return accent.color
        case .meeting: return Theme.airdropLight
        case .agentWorking, .agentWaiting: return Theme.agent
        case .none: return isExpanded || isStandby ? accent.color : nil
        }
    }
}

extension RGB {
    var hue: (hue: Double, saturation: Double, brightness: Double) {
        let high = max(red, green, blue)
        let range = high - min(red, green, blue)
        guard range > 0 else { return (0, 0, high) }
        let sixth =
            high == red ? (green - blue) / range : high == green ? (blue - red) / range + 2 : (red - green) / range + 4
        let hue = sixth / 6
        return (hue < 0 ? hue + 1 : hue, range / high, high)
    }

    /// An average of a picture is always muddy; this gives its colour back. Greys stay grey.
    var vivid: RGB {
        let (hue, saturation, brightness) = hue
        guard saturation > 0.08 else { return RGB(0.85, 0.87, 0.92) }
        return RGB(NSColor(hue: hue, saturation: max(saturation, 0.6), brightness: max(brightness, 0.9), alpha: 1).usingColorSpace(.sRGB)!)
            ?? self
    }

    /// The average colour of a picture, or nil if it can't be drawn.
    static func average(of image: NSImage) -> RGB? {
        guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        func mean(_ channel: Int) -> Double {
            Double(stride(from: channel, to: pixels.count, by: 4).reduce(0) { $0 + Int(pixels[$1]) }) / Double(side * side * 255)
        }
        return RGB(mean(0), mean(1), mean(2))
    }
}
