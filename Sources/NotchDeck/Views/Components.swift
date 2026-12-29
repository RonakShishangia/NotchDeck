import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Tokens from the NotchDeck design canvas (native macOS look).
enum Theme {
    /// Chosen in Settings › Appearance. Only `LookStore` changes it, on the main thread, where every view reads it.
    nonisolated(unsafe) static var accent = Color(red: 1.0, green: 0.624, blue: 0.263)  // #FF9F43
    static let card = Color.white.opacity(0.09)
    static let cardStroke = Color.white.opacity(0.13)
    static let secondary = Color.white.opacity(0.62)
    static let tertiary = Color.white.opacity(0.5)
    static let control = Color.white.opacity(0.09)
    static let memory = Color(red: 0.392, green: 0.824, blue: 1.0)  // #64D2FF
    static let airdrop = Color(red: 0.039, green: 0.518, blue: 1.0)  // #0A84FF
    static let airdropLight = Color(red: 0.302, green: 0.639, blue: 1.0)  // #4DA3FF
    static let success = Color(red: 0.188, green: 0.820, blue: 0.345)  // #30D158
    static let agent = Color(red: 0.749, green: 0.620, blue: 1.0)  // #BF9EFF
    static let failure = Color(red: 1, green: 0.271, blue: 0.227)  // #FF453A
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.82)
    /// The notch morph: a softer, bouncier spring that overshoots a little, like a drop of liquid settling.
    static let liquid = Animation.spring(response: 0.5, dampingFraction: 0.7)
    /// Tab lens sliding between tabs.
    static let lens = Animation.spring(response: 0.38, dampingFraction: 0.66)

    /// Glass rim light: bright along the top edge, fading toward the bottom.
    static func rim(top: Double = 0.24, bottom: Double = 0.05) -> LinearGradient {
        LinearGradient(colors: [.white.opacity(top), .white.opacity(bottom)], startPoint: .top, endPoint: .bottom)
    }
}

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

private struct ShowsTooltipsKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// Off while the notch is hidden from screen sharing: macOS draws a tooltip in a window of its own, which would
    /// still be shared.
    var showsTooltips: Bool {
        get { self[ShowsTooltipsKey.self] }
        set { self[ShowsTooltipsKey.self] = newValue }
    }
}

private struct NotchTooltip: ViewModifier {
    @Environment(\.showsTooltips) private var showsTooltips
    let text: String

    func body(content: Content) -> some View {
        // An empty tooltip isn't shown. VoiceOver still gets the text, which `help` would otherwise give it.
        content
            .help(showsTooltips ? text : "")
            .accessibilityHint(showsTooltips ? "" : text)
    }
}

extension View {
    /// Use this in the notch instead of `help`, so the tooltip isn't shared while the notch is hidden.
    func notchTooltip(_ text: String) -> some View {
        modifier(NotchTooltip(text: text))
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.rim(), lineWidth: 1))
    }
}

struct SectionLabel: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 9.5, weight: .bold))
            .tracking(0.7)
            .foregroundStyle(Theme.tertiary)
    }
}

/// Liquid press: the control squashes like a drop while held and springs back with a wobble.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && !reduceMotion
        configuration.label
            .scaleEffect(x: pressed ? 1.08 : 1, y: pressed ? 0.88 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(
                reduceMotion
                    ? .easeOut(duration: 0.1)
                    : .spring(response: 0.32, dampingFraction: configuration.isPressed ? 0.6 : 0.42),
                value: configuration.isPressed
            )
    }
}

/// Round icon button: 28pt translucent by default, white-filled for the primary action.
struct IconButton: View {
    let symbol: String
    var size: CGFloat = 11
    var diameter: CGFloat = 28
    var filled = false
    var tint: Color = .white
    var help: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(filled ? Color.black : tint)
                .frame(width: diameter, height: diameter)
                .background {
                    if filled { Circle().fill(Color.white) } else { GlassCircle() }
                }
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .notchTooltip(help)
        .accessibilityLabel(help.isEmpty ? symbol : help)
    }
}

/// Small capsule button used in section headers ("Hide others", "Clear", …).
struct PillButton: View {
    let title: String
    var symbol: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 9, weight: .bold))
                }
                Text(title).font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(Color.white.opacity(0.85))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(Color.white.opacity(0.1))
                    .overlay(Capsule().strokeBorder(Theme.rim(top: 0.32, bottom: 0.04), lineWidth: 0.8))
            )
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}

struct Chip: View {
    let title: String
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: selected ? .bold : .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(selected ? Color.black : Color.white.opacity(0.85))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(selected ? Theme.accent : Color.white.opacity(0.08)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}

struct EqualizerBars: View {
    var isAnimating: Bool
    var color: Color = Theme.accent
    var height: CGFloat = 15
    var barWidth: CGFloat = 3

    /// How tall a bar is, from 0.3 to 1. In small steps, because Xcode 26 can't type-check it as one expression.
    static func level(_ index: Int, at time: TimeInterval) -> CGFloat {
        let number = Double(index)
        let speed: Double = 6.2 + number * 1.9
        let wave: Double = sin(time * speed + number * 1.4)
        return 0.3 + 0.7 * abs(wave)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: !isAnimating)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: barWidth, height: max(barWidth, height * (isAnimating ? Self.level(index, at: t) : 0.25)))
                }
            }
            .frame(height: height)
        }
        .accessibilityHidden(true)
    }
}

/// Album art, or a flat placeholder in the accent color.
struct ArtworkView: View {
    let image: NSImage?
    var size: CGFloat
    var corner: CGFloat = 12

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle().fill(Theme.accent.opacity(0.85))
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.75))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

struct AppIconView: View {
    let image: NSImage?
    var size: CGFloat = 36

    var body: some View {
        Image(nsImage: image ?? NSWorkspace.shared.icon(for: .applicationBundle))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

extension View {
    /// Keeps a view left to right in right-to-left languages too: playback controls, commands, code, and drawing that follows the pointer.
    func alwaysLeftToRight() -> some View { environment(\.layoutDirection, .leftToRight) }
}

/// A thin capsule slider. `onChange` fires while dragging, `onCommit` once on release.
struct ThinSlider: View {
    let value: Double
    var fill: Color = .white
    var onChange: ((Double) -> Void)?
    var onCommit: ((Double) -> Void)?
    var onEditingChanged: ((Bool) -> Void)?

    @State private var dragValue: Double?

    init(
        value: Double,
        fill: Color = .white,
        onChange: ((Double) -> Void)? = nil,
        onCommit: ((Double) -> Void)? = nil,
        onEditingChanged: ((Bool) -> Void)? = nil
    ) {
        self.value = value
        self.fill = fill
        self.onChange = onChange
        self.onCommit = onCommit
        self.onEditingChanged = onEditingChanged
    }

    var body: some View {
        GeometryReader { geometry in
            let shown = min(max(dragValue ?? value, 0), 1)
            let barHeight: CGFloat = dragValue == nil ? 4 : 6
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16))
                Capsule().fill(fill).frame(width: max(barHeight, geometry.size.width * shown))
            }
            .frame(height: barHeight)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if dragValue == nil { onEditingChanged?(true) }
                        let next = min(max(gesture.location.x / max(geometry.size.width, 1), 0), 1)
                        dragValue = next
                        onChange?(next)
                    }
                    .onEnded { gesture in
                        let final = min(max(gesture.location.x / max(geometry.size.width, 1), 0), 1)
                        onChange?(final)
                        onCommit?(final)
                        dragValue = nil
                        onEditingChanged?(false)
                    }
            )
            .animation(.easeOut(duration: 0.12), value: dragValue == nil)
        }
        .frame(height: 14)
    }
}

struct MeterRow: View {
    let title: String
    let value: String
    let fraction: Double
    var tint: Color = Theme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.secondary)
                Spacer(minLength: 4)
                Text(value).font(.system(size: 11, weight: .semibold)).monospacedDigit()
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(tint).frame(width: max(4, geometry.size.width * min(max(fraction, 0), 1)))
                }
            }
            .frame(height: 4)
        }
    }
}

/// Holds URLs gathered from several async item-provider callbacks (main thread only).
final class URLCollector {
    var urls: [URL] = []
}

enum FileDrop {
    /// Resolves dropped item providers to file URLs and hands them back on the main actor.
    static func loadURLs(from providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        let collector = URLCollector()
        let group = DispatchGroup()
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                DispatchQueue.main.async {
                    if let url { collector.urls.append(url) }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated {
                if !collector.urls.isEmpty { completion(collector.urls) }
            }
        }
    }
}

// MARK: - Snapshot-safe wrappers
// ImageRenderer can't draw AppKit-backed pieces (scroll views, drop targets). In `--snapshot`
// renders these fall back to plain layout; in the running app they behave normally.

private struct SnapshotRenderingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isSnapshotRendering: Bool {
        get { self[SnapshotRenderingKey.self] }
        set { self[SnapshotRenderingKey.self] = newValue }
    }
}

struct FileDropTarget: ViewModifier {
    @Environment(\.isSnapshotRendering) private var isSnapshot
    let isTargeted: Binding<Bool>?
    let perform: ([NSItemProvider]) -> Bool

    func body(content: Content) -> some View {
        if isSnapshot {
            content
        } else {
            content.onDrop(of: [UTType.fileURL], isTargeted: isTargeted, perform: perform)
        }
    }
}

extension View {
    func fileDropTarget(isTargeted: Binding<Bool>?, perform: @escaping ([NSItemProvider]) -> Bool) -> some View {
        modifier(FileDropTarget(isTargeted: isTargeted, perform: perform))
    }
}

struct AdaptiveScroll<Content: View>: View {
    @Environment(\.isSnapshotRendering) private var isSnapshot
    let axis: Axis.Set
    @ViewBuilder var content: Content

    var body: some View {
        if isSnapshot {
            // An overlay never changes the size of what it sits on, so overflow is clipped, not propagated.
            Color.clear
                .overlay(alignment: .topLeading) { content.fixedSize(horizontal: axis.contains(.horizontal), vertical: false) }
                .clipped()
        } else {
            ScrollView(axis, showsIndicators: false) { content }
        }
    }
}
