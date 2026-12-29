import AppKit
import SwiftUI

/// Party Mode: the music, filling the screen. Esc, a click or switching apps closes it.
@MainActor
final class PartyStage {
    private final class Panel: NSPanel {
        var onClose: (() -> Void)?
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { onClose?() }
        override func keyDown(with event: NSEvent) { event.keyCode == 53 ? onClose?() : super.keyDown(with: event) }
        override func resignKey() {
            super.resignKey()
            onClose?()
        }
    }

    private var panel: Panel?
    var isShowing: Bool { panel != nil }

    func show<Content: View>(_ content: Content, hiddenFromCapture: Bool) {
        guard panel == nil, let screen = NSScreen.notchHost else { return }
        // Not activating, so the app you were in is still in front when this closes.
        let panel = Panel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        // Over the notch too, so nothing is in the way of the show.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .black
        panel.sharingType = hiddenFromCapture ? .none : .readOnly
        let host = NSHostingView(rootView: content.onTapGesture { [weak self] in self?.close() }.followsReadingDirection())
        host.safeAreaRegions = []
        panel.contentView = host
        panel.setFrame(screen.frame, display: true)
        panel.onClose = { [weak self] in self?.close() }
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        guard let panel else { return }
        self.panel = nil
        panel.onClose = nil
        panel.orderOut(nil)
        panel.contentView = nil
    }
}

struct PartyView: View {
    @EnvironmentObject var media: MediaController
    @EnvironmentObject var look: LookStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isPlaying: Bool { media.nowPlaying?.isPlaying ?? false }

    /// The artwork's colour and its neighbours on the colour wheel.
    static func palette(from color: RGB) -> [Color] {
        let hue = color.vivid.hue
        return [0, 0.06, -0.08, 0.13, -0.15].map { shift in
            let turned = hue.hue + shift
            return Color(hue: turned - turned.rounded(.down), saturation: max(0.35, hue.saturation), brightness: 0.95)
        }
    }

    /// Where each light has drifted to. In small steps, because Xcode 26 can't type-check it as one expression.
    static func lightCentre(_ index: Int, at time: TimeInterval, in size: CGSize) -> CGPoint {
        let number = Double(index)
        let phase: Double = number * 1.7
        let across: Double = sin(time * (0.21 + number * 0.035) + phase)
        let down: Double = cos(time * (0.17 + number * 0.03) + phase * 1.3)
        return CGPoint(x: size.width * (0.5 + 0.42 * across), y: size.height * (0.5 + 0.4 * down))
    }

    var body: some View {
        let colors = Self.palette(from: look.artworkColor ?? look.accent)
        ZStack {
            Color.black
            // Slow drifting light. Nothing flashes, so it's safe for people sensitive to flicker.
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !isPlaying || reduceMotion)) { context in
                Canvas { canvas, size in
                    let time = context.date.timeIntervalSinceReferenceDate
                    let radius = max(size.width, size.height) * 0.42
                    for (index, color) in colors.enumerated() {
                        let center = Self.lightCentre(index, at: time, in: size)
                        canvas.fill(
                            Path(CGRect(origin: .zero, size: size)),
                            with: .radialGradient(
                                Gradient(colors: [color.opacity(0.8), color.opacity(0)]), center: center, startRadius: 0, endRadius: radius
                            ))
                    }
                }
            }
            VStack(spacing: 30) {
                ArtworkView(image: media.artwork, size: 300, corner: 26)
                    .shadow(color: .black.opacity(0.45), radius: 40, y: 18)
                VStack(spacing: 10) {
                    Text(media.nowPlaying?.title ?? String(localized: "Nothing playing"))
                        .font(.system(size: 52, weight: .bold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.5)
                    Text(media.nowPlaying?.artist ?? String(localized: "Play something in Music or Spotify"))
                        .font(.system(size: 25, weight: .medium))
                        .opacity(0.85)
                        .lineLimit(1)
                }
                .shadow(color: .black.opacity(0.5), radius: 12)
                EqualizerBars(isAnimating: isPlaying && !reduceMotion, color: .white, height: 34, barWidth: 7)
            }
            .padding(.horizontal, 90)
        }
        .overlay(alignment: .bottom) {
            Text("Press Esc or click to close")
                .font(.system(size: 13, weight: .medium))
                .opacity(0.7)
                .padding(.bottom, 30)
        }
        .foregroundStyle(.white)
        .ignoresSafeArea()
        .contentShape(Rectangle())
    }
}
