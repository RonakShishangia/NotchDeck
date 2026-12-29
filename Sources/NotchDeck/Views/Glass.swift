import AppKit
import SwiftUI

/// How the open notch is drawn. The collapsed notch is always solid black so it matches the hardware.
enum NotchAppearance: String, CaseIterable, Identifiable {
    case liquidGlass, clearGlass, frosted, solid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .liquidGlass: String(localized: "Liquid Glass")
        case .clearGlass: String(localized: "Clear Glass")
        case .frosted: String(localized: "Frosted")
        case .solid: "Solid"
        }
    }

    /// Dark tint over the material so white text keeps its contrast.
    var tint: Double {
        switch self {
        case .liquidGlass: 0.30
        case .clearGlass: 0.20
        case .frosted: 0.36
        case .solid: 0
        }
    }
}

/// Pointer position over the open panel, in panel coordinates (top-left origin). Kept apart from
/// `NotchModel` so only the light layer re-renders as the mouse moves.
@MainActor
final class PointerTracker: ObservableObject {
    @Published private(set) var location: CGPoint?

    func update(_ point: CGPoint?) {
        guard let point else {
            if location != nil { location = nil }
            return
        }
        if let current = location, abs(current.x - point.x) < 1, abs(current.y - point.y) < 1 { return }
        location = point
    }
}

// MARK: - Surface

/// The notch's body: solid black when collapsed; when open, a glass (or frosted) material with a
/// dark tint and a black band over the camera housing that fades into the glass.
struct NotchSurface: View {
    @EnvironmentObject var model: NotchModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isSnapshotRendering) private var isSnapshot

    let shape: NotchShape
    let isGlass: Bool
    let size: CGSize
    let bandHeight: CGFloat

    private var style: NotchAppearance { reduceTransparency ? .solid : model.appearance }
    private var showsMaterial: Bool { isGlass && style != .solid }
    private var bandStop: CGFloat { min(1, bandHeight / max(size.height, 1)) }
    private var fadeStop: CGFloat { min(1, (bandHeight + 46) / max(size.height, 1)) }

    var body: some View {
        ZStack {
            shape.fill(Color.black)
                .opacity(showsMaterial ? 0 : 1)
                .shadow(color: .black.opacity(isGlass && !showsMaterial ? 0.55 : 0), radius: 16, y: 8)

            if style != .solid {
                ZStack {
                    material
                    shape.fill(Color.black.opacity(style.tint))
                    shape.fill(
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0),
                                .init(color: .black, location: bandStop),
                                .init(color: .black.opacity(0), location: fadeStop),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                .opacity(showsMaterial ? 1 : 0)
            }
        }
    }

    @ViewBuilder private var material: some View {
        if isSnapshot {
            // ImageRenderer can't draw system materials; approximate them for `--snapshot`.
            shape.fill(Color(red: 0.06, green: 0.07, blue: 0.12).opacity(0.5))
        } else if style == .frosted {
            frosted
        } else {
            liquid
        }
    }

    @ViewBuilder private var liquid: some View {
        if #available(macOS 26, *) {
            Color.clear.glassEffect(style == .clearGlass ? .clear : .regular, in: shape)
        } else {
            frosted
        }
    }

    private var frosted: some View {
        BehindWindowBlur(topRadius: shape.topRadius, bottomRadius: shape.bottomRadius)
    }
}

/// A behind-window blur clipped to the notch outline (used for Frosted and before macOS 26).
struct BehindWindowBlur: NSViewRepresentable {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    func makeNSView(context: Context) -> MaskedEffectView {
        let view = MaskedEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: MaskedEffectView, context: Context) {
        let top = topRadius
        let bottom = bottomRadius
        view.shapePath = { NotchShape(topRadius: top, bottomRadius: bottom).path(in: $0).cgPath }
    }
}

final class MaskedEffectView: NSVisualEffectView {
    var shapePath: ((CGRect) -> CGPath)? {
        didSet { needsLayout = true }
    }

    override func layout() {
        super.layout()
        guard let shapePath, bounds.width > 0, bounds.height > 0 else {
            maskImage = nil
            return
        }
        let path = shapePath(CGRect(origin: .zero, size: bounds.size))
        maskImage = NSImage(size: bounds.size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(path)
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()
            return true
        }
    }
}

// MARK: - Light

/// Rim light along the glass edge, plus a light pool and a brighter rim that follow the pointer.
struct GlassSheen: View {
    @EnvironmentObject var pointer: PointerTracker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let shape: AnyShape
    let size: CGSize
    let bandHeight: CGFloat
    let followsPointer: Bool
    /// Added to the tracked pointer when this layer is larger than the panel (the melt canvas).
    var pointerOffset: CGPoint = .zero

    private var restingPoint: CGPoint { CGPoint(x: size.width * 0.68, y: size.height * 0.62) }

    var body: some View {
        let tracked = pointer.location.map { CGPoint(x: $0.x + pointerOffset.x, y: $0.y + pointerOffset.y) }
        let point = followsPointer && !reduceMotion ? (tracked ?? restingPoint) : restingPoint
        let center = UnitPoint(x: point.x / max(size.width, 1), y: point.y / max(size.height, 1))

        ZStack {
            shape.stroke(
                LinearGradient(
                    colors: [.white.opacity(0), .white.opacity(0.34), .white.opacity(0.14)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1
            )
            shape.stroke(
                RadialGradient(colors: [.white.opacity(0.8), .white.opacity(0)], center: center, startRadius: 0, endRadius: 170),
                lineWidth: 1.4
            )
            shape.fill(
                RadialGradient(colors: [.white.opacity(0.14), .white.opacity(0)], center: center, startRadius: 0, endRadius: 240)
            )
            .blendMode(.plusLighter)
        }
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: min(1, (bandHeight + 2) / max(size.height, 1))),
                    .init(color: .black, location: min(1, (bandHeight + 40) / max(size.height, 1))),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .animation(reduceMotion ? nil : .interactiveSpring(response: 0.3, dampingFraction: 0.86), value: point)
        .allowsHitTesting(false)
    }
}

// MARK: - Glass pieces

/// The glass lens that marks the selected tab; it slides between tabs with a springy overshoot.
struct GlassLens: View {
    var cornerRadius: CGFloat = 9

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.white.opacity(0.17))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.rim(top: 0.5, bottom: 0.08), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
    }
}

/// Round glass button background: translucent fill with a light top edge.
struct GlassCircle: View {
    var fill: Color = Color.white.opacity(0.13)

    var body: some View {
        Circle()
            .fill(fill)
            .overlay(Circle().strokeBorder(Theme.rim(top: 0.42, bottom: 0.05), lineWidth: 0.8))
    }
}

// MARK: - Motion

private struct BlurModifier: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        content.blur(radius: radius)
    }
}

extension AnyTransition {
    /// Content condensing out of the glass: fades and sharpens from a slight blur while settling in scale.
    static func liquidAppear(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .modifier(active: BlurModifier(radius: 8), identity: BlurModifier(radius: 0))
            .combined(with: .opacity)
            .combined(with: .scale(scale: 0.94, anchor: .top))
    }
}
