import SwiftUI

/// The scene behind the open notch. It only draws while the notch is open, and stands still with Reduce Motion or
/// in Low Power Mode.
struct AtmosphereView: View {
    let atmosphere: Atmosphere
    let size: CGSize
    let bandHeight: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isStill: Bool { reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: isStill)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                switch atmosphere {
                case .none: break
                case .aurora: Self.aurora(&canvas, size, time)
                case .rain: Self.rain(&canvas, size, time)
                case .snow: Self.snow(&canvas, size, time)
                case .fireflies: Self.fireflies(&canvas, size, time)
                }
            }
        }
        // The strip beside the camera stays black.
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: bandHeight / size.height),
                    .init(color: .black, location: min(1, (bandHeight + 60) / size.height)),
                ], startPoint: .top, endPoint: .bottom)
        )
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A fixed number from 0 to 1 for each particle, so a frame depends only on the time.
    static func random(_ index: Int, _ salt: Int) -> Double {
        let value = sin(Double(index) * 12.9898 + Double(salt) * 78.233) * 43_758.5453
        return value - value.rounded(.down)
    }

    private static func wrapped(_ value: Double) -> Double { value - value.rounded(.down) }

    private static func rain(_ canvas: inout GraphicsContext, _ size: CGSize, _ time: Double) {
        for index in 0..<70 {
            let near = random(index, 1)
            let x = random(index, 2) * size.width
            let y = wrapped(random(index, 3) + time * (0.7 + near * 0.7)) * (size.height + 40) - 20
            var drop = Path()
            drop.move(to: CGPoint(x: x, y: y))
            drop.addLine(to: CGPoint(x: x - 1.5, y: y + 8 + near * 9))
            canvas.stroke(drop, with: .color(Color(red: 0.7, green: 0.85, blue: 1).opacity(0.12 + near * 0.2)), lineWidth: 1)
        }
    }

    private static func snow(_ canvas: inout GraphicsContext, _ size: CGSize, _ time: Double) {
        for index in 0..<60 {
            let near = random(index, 1)
            let sway = sin(time * (0.4 + near * 0.5) + Double(index)) * 9
            let x = random(index, 2) * size.width + sway
            let y = wrapped(random(index, 3) + time * (0.03 + near * 0.05)) * (size.height + 10) - 5
            let radius = 0.8 + near * 1.7
            canvas.fill(
                Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                with: .color(.white.opacity(0.2 + near * 0.3)))
        }
    }

    private static func fireflies(_ canvas: inout GraphicsContext, _ size: CGSize, _ time: Double) {
        for index in 0..<22 {
            let pace = 0.12 + random(index, 1) * 0.16
            let x = (0.5 + 0.48 * sin(time * pace + random(index, 2) * 6.28) * cos(time * pace * 0.6 + Double(index))) * size.width
            let y = (0.6 + 0.36 * sin(time * pace * 1.3 + random(index, 3) * 6.28)) * size.height
            let light = pow(max(0, sin(time * 0.7 + random(index, 4) * 6.28)), 2)
            guard light > 0.02 else { continue }
            let radius = 9.0
            canvas.fill(
                Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.5).opacity(0.65 * light), .clear]),
                    center: CGPoint(x: x, y: y), startRadius: 0, endRadius: radius))
        }
    }

    private static func aurora(_ canvas: inout GraphicsContext, _ size: CGSize, _ time: Double) {
        let colors = [
            Color(red: 0.25, green: 0.95, blue: 0.65), Color(red: 0.3, green: 0.6, blue: 1), Color(red: 0.7, green: 0.4, blue: 1),
        ]
        canvas.addFilter(.blur(radius: 26))
        for (index, color) in colors.enumerated() {
            let phase = Double(index) * 2.1
            var ribbon = Path()
            let steps = 24
            func edge(_ step: Int, _ offset: Double) -> CGPoint {
                let along = Double(step) / Double(steps)
                let wave = sin(along * 5 + time * 0.25 + phase) * 0.12 + sin(along * 9 - time * 0.17 + phase) * 0.05
                return CGPoint(x: along * size.width, y: (0.42 + Double(index) * 0.13 + wave + offset) * size.height)
            }
            ribbon.move(to: edge(0, 0))
            for step in 1...steps { ribbon.addLine(to: edge(step, 0)) }
            for step in stride(from: steps, through: 0, by: -1) { ribbon.addLine(to: edge(step, 0.2)) }
            ribbon.closeSubpath()
            canvas.fill(ribbon, with: .color(color.opacity(0.34)))
        }
    }
}
