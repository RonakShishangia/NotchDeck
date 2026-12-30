import AppKit
import SwiftUI

enum MeltPalette: String, CaseIterable, Identifiable {
    case molten, clear

    var id: String { rawValue }
    var title: String { self == .molten ? String(localized: "Molten glass") : String(localized: "Clear glass") }
}

/// Timing helpers for the melt timelines (ported 1:1 from the design canvas).
enum MeltMath {
    static func seg(_ t: Double, _ a: Double, _ b: Double) -> Double { min(1, max(0, (t - a) / (b - a))) }
    /// Exact at both ends (x = 0 gives a, x = 1 gives b), so a finished melt hands off to the static
    /// panel with no rounding difference.
    static func lerp(_ a: Double, _ b: Double, _ x: Double) -> Double { a * (1 - x) + b * x }
    static func easeOutCubic(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
    static func easeInOut(_ x: Double) -> Double { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }

    /// Damped spring step (0 → 1) for time in seconds: overshoots and wobbles like a viscous liquid.
    static func spring(_ ts: Double, _ zeta: Double, _ omega: Double) -> Double {
        guard ts > 0 else { return 0 }
        let damped = omega * (1 - zeta * zeta).squareRoot()
        return 1 - exp(-zeta * omega * ts) * (cos(damped * ts) + (zeta * omega / damped) * sin(damped * ts))
    }
}

struct LiquidDrip {
    var x: Double  // 0…1 across the bottom edge
    var length: Double
    var width: Double
}

struct LiquidDrop {
    var x: Double  // offset from the notch centre
    var y: Double
    var radius: Double
}

/// One frame of the liquid notch.
struct LiquidState {
    var width: Double
    var height: Double
    var ear: Double
    var radius: Double
    var taper: Double
    var waveAmplitude: Double
    var waveDirection: Double
    var waveTime: Double
    var drips: [LiquidDrip]
    var drops: [LiquidDrop]
    var heat: Double
    var content: Double
    /// 1 while the liquid moves, 0 at rest: scales the melt-only light so the handoff to the
    /// regular panel is seamless.
    var energy: Double

    static func make(_ timeline: MeltTimeline, progress: Double, collapsed: CGSize, expanded: CGSize) -> LiquidState {
        timeline == .opening
            ? opening(progress, collapsed: collapsed, expanded: expanded)
            : closing(progress, collapsed: collapsed, expanded: expanded)
    }

    /// Opening, 880 ms: a hot bead drips out (length grows with t², like it's falling), the sheet floods
    /// sideways on springs while its lower edge lags (viscosity), ripples run outward and die away, and
    /// the glass cools from incandescent to clear.
    static func opening(_ t: Double, collapsed: CGSize, expanded: CGSize) -> LiquidState {
        typealias M = MeltMath
        let wc = Double(collapsed.width), hc = Double(collapsed.height)
        let wo = Double(expanded.width), ho = Double(expanded.height)
        let ts = t * MeltTimeline.opening.duration
        let fall = M.seg(ts, 0, 0.2)
        let absorb = M.easeInOut(M.seg(ts, 0.18, 0.42))
        let finish = M.seg(t, 0.9, 1)
        let width = M.lerp(wc + (wo - wc) * M.spring(ts - 0.12, 0.52, 12), wo, finish)
        let bottomWidth = wc + (wo - wc) * M.spring(ts - 0.2, 0.68, 9)
        let height = M.lerp(hc + (ho - hc) * M.spring(ts - 0.1, 0.58, 11), ho, finish)
        let grow = M.easeOutCubic(M.seg(ts, 0.12, 0.6))
        return LiquidState(
            width: width,
            height: height,
            ear: M.lerp(6, 14, grow),
            radius: M.lerp(11, 30, grow),
            taper: max(0, (width - bottomWidth) / 2) * (1 - M.seg(t, 0.8, 1)),
            waveAmplitude: 13 * exp(-3.2 * max(0, ts - 0.14)) * M.seg(ts, 0.1, 0.22) * (1 - M.seg(t, 0.85, 1)),
            waveDirection: 1,
            waveTime: ts,
            drips: [LiquidDrip(x: 0.5, length: 40 * fall * fall * (1 - absorb), width: 20)],
            drops: [],
            heat: exp(-2.4 * ts) * (1 - M.seg(t, 0.75, 1)),
            content: M.easeOutCubic(M.seg(t, 0.62, 0.96)),
            energy: 1 - M.seg(t, 0.8, 1)
        )
    }

    /// Closing, 820 ms: content dissolves, the glass heats and sags, drips speed up and neck, drops pinch
    /// off, fall a little, then surface tension sucks them back (accelerating) and they splash into the
    /// body as it contracts into the notch.
    static func closing(_ t: Double, collapsed: CGSize, expanded: CGSize) -> LiquidState {
        typealias M = MeltMath
        let wc = Double(collapsed.width), hc = Double(collapsed.height)
        let wo = Double(expanded.width), ho = Double(expanded.height)
        let ts = t * MeltTimeline.closing.duration
        let finish = M.seg(t, 0.92, 1)
        let gravity = M.seg(ts, 0.06, 0.36)
        let pull = M.spring(ts - 0.3, 0.7, 11)
        let width = M.lerp(wo - (wo - wc) * pull, wc, finish)
        let bottomWidth = wo - (wo - wc) * M.spring(ts - 0.22, 0.7, 12)
        let sagging = ho - (ho - hc) * M.spring(ts - 0.26, 0.66, 11) + 12 * sin(.pi * M.seg(ts, 0.02, 0.32))
        let height = M.lerp(sagging, hc, finish) + 3 * sin(.pi * M.seg(t, 0.9, 1))
        let ear = M.lerp(14, 6, min(1, pull))
        let taper = max(0, (width - max(bottomWidth, wc)) / 2) * (1 - M.seg(t, 0.85, 1))
        let bodyWidth = width - 2 * ear - 2 * taper
        let pinch = M.seg(ts, 0.33, 0.38)
        let stub = 1 - M.easeInOut(M.seg(ts, 0.36, 0.56))
        let spots: [(x: Double, max: Double, r: Double)] = [(0.3, 30, 6.5), (0.52, 48, 9), (0.73, 26, 5.5)]
        let dropT = M.seg(ts, 0.36, 0.7)

        var drops: [LiquidDrop] = []
        if ts > 0.35 && dropT < 1 {
            drops = spots.map { spot in
                let suck = M.seg(dropT, 0.25, 1)
                return LiquidDrop(
                    x: (spot.x - 0.5) * bodyWidth,
                    y: height + spot.max + 8 + 12 * M.seg(dropT, 0, 0.25) - (spot.max + 22) * suck * suck,
                    radius: spot.r * M.seg(ts, 0.34, 0.39) * (1 - M.seg(dropT, 0.85, 1))
                )
            }
        }
        let splash = ts > 0.58 ? 7 * exp(-10 * (ts - 0.58)) : 0

        return LiquidState(
            width: width,
            height: height,
            ear: ear,
            radius: M.lerp(30, 11, M.easeInOut(M.seg(ts, 0.3, 0.7))),
            taper: taper,
            waveAmplitude: 6 * sin(.pi * M.seg(ts, 0.05, 0.7)) + splash,
            waveDirection: -1,
            waveTime: ts,
            drips: spots.map { LiquidDrip(x: $0.x, length: $0.max * gravity * gravity * stub, width: 16 - 7 * pinch) },
            drops: drops,
            heat: 0.9 * sin(.pi * M.seg(ts, 0.04, 0.8)),
            content: 1 - M.easeOutCubic(M.seg(ts, 0, 0.14)),
            energy: M.seg(t, 0, 0.15)
        )
    }
}

// MARK: - Outline

/// The liquid's outline in window coordinates (centred on the notch, top at the screen edge): concave
/// ears, sides that taper as the lower edge lags, a bottom edge with travelling ripples and gravity
/// drips, plus detached drops wound the same way as the body so they merge when they touch.
struct LiquidShape: Shape {
    var state: LiquidState

    func path(in rect: CGRect) -> Path {
        let s = state
        let centre = Double(rect.midX)
        let x0 = centre - s.width / 2
        let x1 = centre + s.width / 2
        let ear = max(0, min(s.ear, s.width / 4, s.height / 2))
        let left = x0 + ear
        let right = x1 - ear
        let bottomLeft = left + s.taper
        let bottomRight = right - s.taper
        guard bottomRight > bottomLeft else { return Path() }
        let radius = max(0, min(s.radius, (bottomRight - bottomLeft) / 2, s.height - ear))
        let k = 2 * Double.pi / 150

        func bottomY(_ x: Double) -> Double {
            let u = min(1, max(0, (x - bottomLeft) / max(1, bottomRight - bottomLeft)))
            var y = s.height + s.waveAmplitude * sin(.pi * u) * sin(k * abs(x - centre) - s.waveDirection * 20 * s.waveTime)
            for drip in s.drips {
                let dx = (x - (bottomLeft + drip.x * (bottomRight - bottomLeft))) / drip.width
                y += drip.length * exp(-dx * dx)
            }
            return y
        }

        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: Double(rect.minY) + y) }

        var path = Path()
        path.move(to: point(x0, 0))
        path.addQuadCurve(to: point(left, ear), control: point(left, 0))
        path.addLine(to: point(bottomLeft, s.height - radius))
        path.addQuadCurve(to: point(bottomLeft + radius, bottomY(bottomLeft + radius)), control: point(bottomLeft, s.height))
        let samples = 64
        for i in 1...samples {
            let x = bottomLeft + radius + (bottomRight - bottomLeft - 2 * radius) * Double(i) / Double(samples)
            path.addLine(to: point(x, bottomY(x)))
        }
        path.addQuadCurve(to: point(bottomRight, s.height - radius), control: point(bottomRight, s.height))
        path.addLine(to: point(right, ear))
        path.addQuadCurve(to: point(x1, 0), control: point(right, 0))
        path.closeSubpath()

        // Drops: polygons traced in the same direction as the body (negative angle in y-down space).
        for drop in s.drops where drop.radius >= 0.4 {
            let cx = centre + drop.x
            let steps = 20
            for i in 0...steps {
                let angle = -2 * Double.pi * Double(i) / Double(steps)
                let p = point(cx + drop.radius * cos(angle), drop.y + drop.radius * sin(angle))
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
        }
        return path
    }
}

/// Small specular glints on the upper-left of each drop.
struct DropGlintsShape: Shape {
    var state: LiquidState

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for drop in state.drops where drop.radius >= 1 {
            let r = drop.radius * 0.3
            let x = Double(rect.midX) + drop.x - drop.radius * 0.35
            let y = Double(rect.minY) + drop.y - drop.radius * 0.38
            path.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
        return path
    }
}

// MARK: - Layers

/// The whole notch while it melts open or closed: the liquid glass body, its light, and the panel
/// content condensing in or dissolving.
struct MeltLayer: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var pointer: PointerTracker
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isSnapshotRendering) private var isSnapshot

    let state: LiquidState

    var body: some View {
        GeometryReader { geometry in
            let canvas = geometry.size
            let shape = LiquidShape(state: state)
            let style: NotchAppearance = reduceTransparency ? .solid : model.appearance
            let panelLeft = (canvas.width - model.expandedSize.width) / 2

            ZStack(alignment: .top) {
                MeltSurface(
                    state: state,
                    canvas: canvas,
                    band: model.notchSize.height,
                    style: style,
                    molten: model.meltPalette == .molten,
                    isSnapshot: isSnapshot,
                    pointerX: pointer.location.map { ($0.x / model.expandedSize.width) * 2 - 1 } ?? 0
                )
                .alwaysLeftToRight()

                if style != .solid {
                    GlassSheen(
                        shape: AnyShape(shape),
                        size: canvas,
                        bandHeight: model.notchSize.height,
                        followsPointer: true,
                        pointerOffset: CGPoint(x: panelLeft, y: 0)
                    )
                    .opacity(1 - state.energy)
                    .alwaysLeftToRight()
                }

                ExpandedView()
                    .padding(.horizontal, 14)
                    .frame(width: model.expandedSize.width, height: model.expandedSize.height, alignment: .top)
                    .opacity(state.content)
                    .blur(radius: (1 - state.content) * 8)
                    .frame(width: canvas.width, height: canvas.height, alignment: .top)
                    .clipShape(shape)
                    .allowsHitTesting(state.content > 0.9)
            }
            .frame(width: canvas.width, height: canvas.height, alignment: .top)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}

struct MeltSurface: View {
    let state: LiquidState
    let canvas: CGSize
    let band: CGFloat
    let style: NotchAppearance
    let molten: Bool
    let isSnapshot: Bool
    let pointerX: CGFloat

    private var shape: LiquidShape { LiquidShape(state: state) }
    private var height: CGFloat { CGFloat(state.height) }
    private var depth: Double { min(1, max(0, (state.height - Double(band)) / 50)) }
    private var heat: Double { molten ? max(0, state.heat) : 0 }

    private func unitY(_ y: CGFloat) -> UnitPoint {
        UnitPoint(x: 0.5, y: y / max(canvas.height, 1))
    }

    var body: some View {
        let energy = state.energy
        let centre = canvas.width / 2
        let width = CGFloat(state.width)
        let specX = centre - width * 0.5 + width * 0.22 + pointerX * 28
        let specY = max(band + 14, height * 0.36)
        let specRx = max(10, width * 0.15)

        ZStack(alignment: .topLeading) {
            if style != .solid {
                // Light the glass throws onto the desktop below it.
                shape.fill(heat > 0.2 ? Color(red: 1, green: 0.71, blue: 0.4) : Color(red: 0.83, green: 0.96, blue: 0.93))
                    .offset(y: 18)
                    .blur(radius: 14)
                    .opacity((0.1 + 0.2 * depth) * energy)
            }

            material

            // Black over the camera housing, fading into the tinted glass.
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: band / max(canvas.height, 1)),
                        .init(
                            color: .black.opacity(style == .solid ? 1 : style.tint * (0.55 + 0.45 * state.content)),
                            location: min(1, (band + 44) / max(canvas.height, 1))),
                        .init(color: .black.opacity(style == .solid ? 1 : style.tint * (0.55 + 0.45 * state.content)), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    // Incandescent edge of hot glass.
                    shape.stroke(
                        LinearGradient(
                            stops: [
                                .init(color: Color(red: 0.886, green: 0.325, blue: 0.102).opacity(0), location: 0),
                                .init(color: Color(red: 0.949, green: 0.416, blue: 0.122).opacity(0.55), location: 0.45),
                                .init(color: Color(red: 1, green: 0.667, blue: 0.239).opacity(0.9), location: 0.78),
                                .init(color: Color(red: 1, green: 0.945, blue: 0.769), location: 1),
                            ],
                            startPoint: unitY(band),
                            endPoint: unitY(height + 50)
                        ),
                        lineWidth: 28
                    )
                    .blur(radius: 7)
                    .opacity(heat)

                    // The faint aqua of thick glass at its edges.
                    shape.stroke(Color(red: 0.663, green: 0.91, blue: 0.863), lineWidth: 13)
                        .blur(radius: 4)
                        .opacity((molten ? 0.22 + 0.4 * (1 - heat) : 0.6) * energy)

                    // Caustic: light focused along the thick lower edge.
                    shape.stroke(
                        LinearGradient(
                            colors: [.white.opacity(0), .white.opacity(0.75)], startPoint: unitY(height * 0.55),
                            endPoint: unitY(height + 40)),
                        lineWidth: 4
                    )
                    .blur(radius: 0.9)
                    .opacity((0.35 + 0.45 * depth) * energy)

                    // Specular streak and its sharp glint.
                    Ellipse()
                        .fill(Color.white)
                        .frame(width: specRx * 2, height: (5 + height * 0.02) * 2)
                        .rotationEffect(.degrees(-4))
                        .blur(radius: 4)
                        .opacity(0.5 * depth * energy)
                        .position(x: specX, y: specY)
                    Ellipse()
                        .fill(Color.white)
                        .frame(width: specRx * 0.48, height: 4.4)
                        .rotationEffect(.degrees(-4))
                        .opacity(0.85 * depth * energy)
                        .position(x: specX - specRx * 0.55, y: specY - 1)

                    DropGlintsShape(state: state).fill(Color.white).opacity(0.9)
                }
                .clipShape(shape)

                shape.stroke(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0), location: 0),
                            .init(color: .white.opacity(0), location: band / max(canvas.height, 1)),
                            .init(color: .white.opacity(0.9), location: min(1, (band + 32) / max(canvas.height, 1))),
                            .init(color: .white.opacity(0.45), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.3
                )
                .opacity(0.85 * depth * energy)
            }
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .clear, location: (band + 1) / max(canvas.height, 1)),
                        .init(color: .black, location: min(1, (band + 28) / max(canvas.height, 1))),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var material: some View {
        switch style {
        case .solid:
            shape.fill(Color.black)
        case .frosted:
            frosted
        case .liquidGlass, .clearGlass:
            if isSnapshot {
                shape.fill(Color(red: 0.06, green: 0.07, blue: 0.12).opacity(0.5))
            } else {
                liquid
            }
        }
    }

    @ViewBuilder private var liquid: some View {
        if #available(macOS 26, *) {
            Color.clear.glassEffect(style == .clearGlass ? .clear : .regular, in: shape)
        } else {
            frosted
        }
    }

    @ViewBuilder private var frosted: some View {
        if isSnapshot {
            shape.fill(Color(red: 0.06, green: 0.07, blue: 0.12).opacity(0.6))
        } else {
            LiquidBlur(path: shape.path(in: CGRect(origin: .zero, size: canvas)).cgPath)
        }
    }
}

/// Behind-window blur masked to the liquid outline (Frosted style, and before macOS 26).
struct LiquidBlur: NSViewRepresentable {
    let path: CGPath

    func makeNSView(context: Context) -> MaskedEffectView {
        let view = MaskedEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: MaskedEffectView, context: Context) {
        let path = self.path
        view.shapePath = { _ in path }
    }
}
