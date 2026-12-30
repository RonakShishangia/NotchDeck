import SwiftUI

struct HomeView: View {
    var body: some View { WidgetHome() }
}

struct NowPlayingCard: View {
    @EnvironmentObject var media: MediaController

    var body: some View {
        Card {
            if let app = media.otherApp {
                OtherAppContent(app: app)
            } else {
                MusicContent()
            }
        }
    }
}

/// Music and Spotify in full detail, or "Nothing playing".
private struct MusicContent: View {
    @EnvironmentObject var media: MediaController
    @EnvironmentObject var look: LookStore
    @EnvironmentObject var model: NotchModel

    private var isPlaying: Bool { media.nowPlaying?.isPlaying ?? false }

    private var subtitle: String {
        if let denied = media.deniedSource {
            return String(localized: "Allow control of \(denied.displayName) in Privacy & Security › Automation")
        }
        guard let track = media.nowPlaying else {
            return media.showsOtherApps && media.otherAppsAvailable
                ? String(localized: "Play music or a video and it shows up here") : String(localized: "Play something in Music or Spotify")
        }
        return [track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " — ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    media.openPlayer()
                } label: {
                    ArtworkView(image: media.artwork, size: 62, corner: 12)
                }
                .buttonStyle(PressableStyle())
                .notchTooltip(String(localized: "Open player"))

                VStack(alignment: .leading, spacing: 3) {
                    Text(media.nowPlaying?.title ?? String(localized: "Nothing playing"))
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(2)
                    if let source = media.nowPlaying?.source {
                        HStack(spacing: 5) {
                            if let icon = source.icon {
                                Image(nsImage: icon).resizable().frame(width: 12, height: 12)
                            }
                            Text(source.displayName)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Theme.tertiary)
                        }
                    }
                }
                Spacer(minLength: 0)
                if media.nowPlaying != nil {
                    EqualizerBars(isAnimating: isPlaying)
                }
            }

            if let track = media.nowPlaying, track.duration > 0 {
                PlaybackProgress(track: track) { media.seek(to: $0) }
            } else {
                Text("No player open? The buttons below send media keys to whatever is playing, like a browser.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
                    .frame(height: 14)
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                IconButton(symbol: "backward.fill", help: String(localized: "Previous track")) { media.send(.previous) }
                IconButton(
                    symbol: isPlaying ? "pause.fill" : "play.fill", size: 13, diameter: 34, filled: true,
                    help: isPlaying ? String(localized: "Pause") : String(localized: "Play")
                ) {
                    media.send(.playPause)
                }
                IconButton(symbol: "forward.fill", help: String(localized: "Next track")) { media.send(.next) }
                if look.partyMode && media.nowPlaying != nil {
                    IconButton(symbol: "party.popper.fill", help: String(localized: "Party Mode")) { model.openPartyMode?() }
                }
                Spacer(minLength: 10)
                VolumeControl()
            }
            .alwaysLeftToRight()
        }
    }
}

/// Another app making sound. NotchDeck knows only which app it is, so the tile says just that, and offers only
/// controls that are known to reach it.
private struct OtherAppContent: View {
    @EnvironmentObject var media: MediaController
    let app: AudioApp

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    media.openOtherApp()
                } label: {
                    OtherAppArtwork(live: media.liveVideo, icon: media.otherAppIcon)
                }
                .buttonStyle(PressableStyle())
                .notchTooltip(String(localized: "Open \(app.name)"))

                VStack(alignment: .leading, spacing: 3) {
                    Text(app.isPlaying ? "Playing in \(app.name)" : "Paused in \(app.name)")
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    Text(app.isPlaying ? "Sound is playing" : "Not playing right now")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            if let icon = media.otherAppIcon {
                                Image(nsImage: icon).resizable().frame(width: 12, height: 12)
                            }
                            Text(app.name)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Theme.tertiary)
                                .lineLimit(1)
                        }
                        if let music = media.backToMusic {
                            BackToMusicButton(source: music) { media.showMusicInstead() }
                        }
                    }
                    LiveVideoPermissionHint(live: media.liveVideo)
                }
                Spacer(minLength: 0)
                EqualizerBars(isAnimating: app.isPlaying, color: .white)
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                if media.otherAppCanPlayPause {
                    IconButton(
                        symbol: app.isPlaying ? "pause.fill" : "play.fill", size: 13, diameter: 34, filled: true,
                        help: app.isPlaying ? String(localized: "Pause \(app.name)") : String(localized: "Play \(app.name)")
                    ) {
                        media.send(.playPause)
                    }
                }
                PillButton(title: String(localized: "Open \(app.name)"), symbol: "arrow.up.forward.app") { media.openOtherApp() }
                Spacer(minLength: 10)
                VolumeControl()
            }
        }
    }
}

/// The app's window live, cropped to its video, when Live video is on and capturing; otherwise the app's icon.
private struct OtherAppArtwork: View {
    @ObservedObject var live: LiveVideo
    let icon: NSImage?
    @Environment(\.isSnapshotRendering) private var isSnapshot

    var body: some View {
        if live.state == .live {
            Group {
                if isSnapshot {
                    // ImageRenderer can't draw the capture layer; a stand-in frame keeps the layout honest.
                    LinearGradient(
                        colors: [Color(red: 0.12, green: 0.15, blue: 0.3), Color(red: 0.55, green: 0.3, blue: 0.45)],
                        startPoint: .top, endPoint: .bottom)
                } else {
                    LiveVideoView(live: live)
                }
            }
            .frame(width: 196, height: 110)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            .accessibilityLabel("Live video")
        } else {
            AppIconView(image: icon, size: 62)
        }
    }
}

/// Shown under the title when Live video is on but Screen Recording isn't allowed yet.
private struct LiveVideoPermissionHint: View {
    @ObservedObject var live: LiveVideo

    var body: some View {
        if live.state == .needsPermission {
            Button {
                PrivacyPane.screenRecording.open()
            } label: {
                Text("Allow Screen Recording to see the video")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .notchTooltip(String(localized: "Opens Privacy & Security › Screen & System Audio Recording"))
        }
    }
}

/// Hosts the live video layer. Frames are set on the layer directly, never through SwiftUI.
private struct LiveVideoView: NSViewRepresentable {
    let live: LiveVideo

    func makeNSView(context: Context) -> LiveVideoHostView { LiveVideoHostView(videoLayer: live.layer) }
    func updateNSView(_ view: LiveVideoHostView, context: Context) {}
    static func dismantleNSView(_ view: LiveVideoHostView, coordinator: ()) { view.detach() }
}

final class LiveVideoHostView: NSView {
    private let videoLayer: CALayer

    init(videoLayer: CALayer) {
        self.videoLayer = videoLayer
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(videoLayer)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        videoLayer.frame = bounds
        CATransaction.commit()
    }

    func detach() {
        if videoLayer.superlayer === layer { videoLayer.removeFromSuperlayer() }
    }
}

/// "‹ Spotify": puts the music back in the tile without starting it.
private struct BackToMusicButton: View {
    let source: MediaSource
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: "chevron.backward").font(.system(size: 8, weight: .bold))
                Text(source.displayName).font(.system(size: 10, weight: .semibold))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.white.opacity(0.14)))
        }
        .buttonStyle(PressableStyle())
        .notchTooltip(String(localized: "Show \(source.displayName) instead"))
    }
}

struct PlaybackProgress: View {
    let track: NowPlaying
    let onSeek: (Double) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let position = track.position(at: context.date)
            let fraction = track.duration > 0 ? position / track.duration : 0
            HStack(spacing: 8) {
                Text(Self.format(position)).frame(width: 34, alignment: .leading)
                ThinSlider(value: fraction, onCommit: { onSeek($0 * track.duration) })
                Text("-" + Self.format(max(0, track.duration - position))).frame(width: 38, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(Theme.secondary)
        }
        .alwaysLeftToRight()
    }

    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let whole = Int(seconds)
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

struct VolumeControl: View {
    @EnvironmentObject var media: MediaController

    private var symbol: String {
        if media.isMuted || media.volume == 0 { return "speaker.slash.fill" }
        if media.volume < 0.34 { return "speaker.wave.1.fill" }
        if media.volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                media.toggleMute()
            } label: {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 18)
            }
            .buttonStyle(.plain)
            .notchTooltip(media.isMuted ? String(localized: "Unmute") : String(localized: "Mute"))

            ThinSlider(
                value: media.isMuted ? 0 : media.volume,
                onChange: { media.setVolume($0) },
                onEditingChanged: { media.isAdjustingVolume = $0 }
            )
            .frame(width: 92)
        }
        .alwaysLeftToRight()
    }
}

/// The time and date, and the next event if you've turned on the calendar.
struct ClockCard: View {
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var model: NotchModel

    var body: some View {
        Card {
            TimelineView(.everyMinute) { context in
                Group {
                    if let event = calendar.plan.next {
                        withEvent(event, now: context.date)
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            time(context.date, size: 30)
                            date(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func time(_ date: Date, size: CGFloat) -> some View {
        Text(date, format: .dateTime.hour().minute())
            .font(.rounded(size))
            .monospacedDigit()
    }

    private func date(_ date: Date, format: Date.FormatStyle) -> some View {
        Text(date, format: format)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    private func withEvent(_ event: UpcomingEvent, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                time(now, size: 19).fixedSize()
                Spacer(minLength: 4)
                date(now, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
            }
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(calendar.displayTitle(event))
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                    Text(event.timing(now: now))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if let link = event.link {
                    Chip(title: String(localized: "Join"), selected: event.start - MeetingPlan.headsUp <= now) { model.joinMeeting?(link) }
                        .fixedSize()
                        .notchTooltip(String(localized: "Join on \(link.host ?? "the web")"))
                }
            }
        }
    }
}

struct StatusCard: View {
    @EnvironmentObject var stats: SystemStats
    @EnvironmentObject var timer: TimerController
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var agents: AgentController

    /// An agent takes the timer's row while it needs you, or while it works and no timer is running.
    private var agent: AgentBoard.Session? {
        guard let session = agents.board.featured, session.phase == .waiting || !timer.isRunning else { return nil }
        return session
    }

    var body: some View {
        Card(padding: 11) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    if let battery = stats.battery {
                        Image(systemName: battery.symbol)
                            .font(.system(size: 13))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(battery.isCharging ? Color.green : Color.white)
                        Text("\(battery.percent)%")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                        Spacer(minLength: 0)
                        Text(battery.isCharging ? "Charging" : (battery.isPluggedIn ? "Plugged in" : "On battery"))
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.tertiary)
                    } else {
                        Image(systemName: "powerplug.fill").font(.system(size: 12))
                        Text("Power adapter").font(.system(size: 12, weight: .semibold))
                        Spacer(minLength: 0)
                    }
                }

                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                if let agent {
                    AgentRow(session: agent)
                } else {
                    timerButton
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var timerButton: some View {
        Button {
            if timer.isRunning { model.tab = .tools } else { timer.start(minutes: 5) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: timer.isRunning ? timer.mode.symbol : "timer")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text(timer.isRunning ? "\(timer.mode.title) · \(timer.remainingText)" : "Start 5 min timer")
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
