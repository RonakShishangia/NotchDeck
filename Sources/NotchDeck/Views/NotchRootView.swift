import SwiftUI
import UniformTypeIdentifiers

private struct ShapeKey: Equatable {
    var expanded: Bool
    var peek: UUID?
    var activity: LiveActivity
    var notch: CGSize
    var standby: Bool
    var lyrics: Bool
}

struct NotchRootView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var apps: AppsController
    @EnvironmentObject var airdrop: AirDropService
    @EnvironmentObject var melt: MeltDriver
    @EnvironmentObject var look: LookStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var expanded: Bool { model.isExpanded }
    private var size: CGSize { expanded ? model.expandedSize : model.collapsedSize }
    private var topRadius: CGFloat { expanded ? 14 : 6 }
    private var bottomRadius: CGFloat { expanded ? 30 : (model.peek != nil ? 20 : model.isStandby ? 26 : 11) }

    private var shapeKey: ShapeKey {
        ShapeKey(
            expanded: expanded, peek: model.peek?.id, activity: model.liveActivity, notch: model.notchSize, standby: model.isStandby,
            lyrics: model.showsLyrics)
    }

    var body: some View {
        // While the notch melts open or closed, redraw every frame from the melt timeline;
        // the rest of the time, show the regular notch.
        TimelineView(.animation(minimumInterval: nil, paused: melt.run == nil)) { context in
            if let liquid = liquidState(at: context.date) {
                MeltLayer(state: liquid)
            } else {
                staticNotch
            }
        }
        .environment(\.showsTooltips, !model.hidesFromScreenSharing)
    }

    private func liquidState(at date: Date) -> LiquidState? {
        guard !reduceMotion else { return nil }
        if let run = melt.run {
            return LiquidState.make(run.timeline, progress: run.progress(at: date), collapsed: run.collapsed, expanded: model.expandedSize)
        }
        #if DEBUG
            if let frame = melt.debugFrame {
                return LiquidState.make(frame.timeline, progress: frame.progress, collapsed: frame.collapsed, expanded: model.expandedSize)
            }
        #endif
        return nil
    }

    private var staticNotch: some View {
        let shape = NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
        let isGlass = expanded || model.peek != nil

        return ZStack(alignment: .top) {
            // A soft light around the edges, in the colour of what's showing.
            if let glow = look.glow(for: model.liveActivity, isExpanded: expanded, isStandby: model.isStandby) {
                // Only along the edge, so it doesn't tint the glass or the text on it.
                shape.stroke(glow, lineWidth: expanded ? 12 : 10)
                    .frame(width: size.width, height: size.height)
                    .blur(radius: expanded ? 14 : 9)
                    .opacity(expanded ? 0.6 : 0.95)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }

            NotchSurface(shape: shape, isGlass: isGlass, size: size, bandHeight: model.notchSize.height)
                .frame(width: size.width, height: size.height)

            if expanded && look.atmosphere != .none && !reduceTransparency {
                AtmosphereView(atmosphere: look.atmosphere, size: size, bandHeight: model.notchSize.height)
                    .clipShape(shape)
                    .transition(.opacity)
            }

            if isGlass && showsGlassLight {
                GlassSheen(shape: AnyShape(shape), size: size, bandHeight: model.notchSize.height, followsPointer: expanded)
                    .alwaysLeftToRight()
                    .frame(width: size.width, height: size.height)
                    .transition(.opacity)
            }

            ZStack(alignment: .top) {
                if expanded {
                    ExpandedView()
                        .transition(
                            .asymmetric(
                                insertion: AnyTransition.liquidAppear(reduceMotion: reduceMotion)
                                    .animation((reduceMotion ? .easeOut(duration: 0.2) : Theme.spring).delay(0.06)),
                                removal: .opacity.animation(.easeOut(duration: 0.1))
                            )
                        )
                } else {
                    CollapsedView(notchSize: model.notchSize)
                        .transition(.opacity.animation(.easeOut(duration: 0.15)))
                }
            }
            // Colours are read once, so a new accent rebuilds what shows it.
            .id(look.accent.hex)
            .padding(.horizontal, topRadius)
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .fileDropTarget(isTargeted: $model.isDropTargeted, perform: handleDrop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : Theme.liquid, value: shapeKey)
        .environment(\.colorScheme, .dark)
    }

    /// The rim light and pointer light belong to the translucent styles only.
    private var showsGlassLight: Bool {
        !reduceTransparency && model.appearance != .solid
    }

    /// Drops that land outside the Shelf / AirDrop zones (for example on the header).
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let tab = model.tab
        FileDrop.loadURLs(from: providers) { urls in
            if tab == .apps, urls.allSatisfy({ $0.pathExtension == "app" }) {
                apps.pin(urls)
            } else if tab == .airdrop {
                airdrop.send(files: urls)
            } else {
                shelf.add(urls)
                model.tab = .shelf
            }
        }
        return true
    }
}

// MARK: - Copies on other displays

/// The closed notch on a display you're not using it on. It only shows; pointing at it brings the working notch over.
struct NotchCopyView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var look: LookStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let notchSize: CGSize

    var body: some View {
        // While the notch is open elsewhere, its pop-ups are in the panel there.
        let showsPeek = model.peek != nil && !model.isExpanded
        let size = model.collapsedSize(notch: notchSize, showsPeek: showsPeek)
        let shape = NotchShape(topRadius: 6, bottomRadius: showsPeek ? 20 : model.isStandby ? 26 : 11)
        ZStack(alignment: .top) {
            if let glow = look.glow(for: model.liveActivity, isExpanded: false, isStandby: model.isStandby) {
                shape.stroke(glow, lineWidth: 10).blur(radius: 9).opacity(0.95)
            }
            shape.fill(.black)
            CollapsedView(notchSize: notchSize, showsPeek: showsPeek)
                .id(look.accent.hex)
                .padding(.horizontal, 6)
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipShape(shape)
        }
        .frame(width: size.width, height: size.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : Theme.liquid, value: size)
        .environment(\.colorScheme, .dark)
        // VoiceOver reads the working notch, not each copy.
        .accessibilityHidden(true)
    }
}

// MARK: - Collapsed

struct CollapsedView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var media: MediaController
    @EnvironmentObject var timer: TimerController
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var downloads: DownloadMonitor
    @EnvironmentObject var lyrics: LyricsStore
    let notchSize: CGSize
    var showsPeek = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                leading
                    .padding(.leading, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: max(0, notchSize.width - 12))
                trailing
                    .padding(.trailing, 10)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: notchSize.height)

            if let peek = model.peek, showsPeek {
                PeekRow(peek: peek)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else if model.isStandby {
                StandbyView()
                    .transition(.opacity)
            } else if model.liveActivity == .media, model.showsLyrics {
                Text(lyrics.line ?? "♪")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(lyrics.line == nil ? Theme.tertiary : Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.2), value: lyrics.line)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder private var leading: some View {
        switch model.liveActivity {
        case .media:
            if media.otherApp != nil {
                // Another app: its icon only. No title beside the camera, where screen shares can see it.
                AppIconView(image: media.otherAppIcon, size: 22)
            } else {
                ArtworkView(image: media.artwork, size: 22, corner: 6)
            }
        case .timer:
            Image(systemName: timer.mode.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
        case .meeting:
            Image(systemName: "calendar")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.airdropLight)
                .accessibilityLabel("Meeting soon")
        case .download:
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("Downloading")
        case .agentWorking, .agentWaiting:
            Image(systemName: "terminal.fill")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.agent)
                .accessibilityLabel("Claude")
        case .none:
            EmptyView()
        }
    }

    @ViewBuilder private var trailing: some View {
        switch model.liveActivity {
        case .media:
            if let app = media.otherApp {
                EqualizerBars(isAnimating: app.isPlaying, color: .white, height: 14, barWidth: 2.5)
            } else {
                EqualizerBars(isAnimating: media.nowPlaying?.isPlaying ?? false, height: 14, barWidth: 2.5)
            }
        case .timer:
            Text(timer.remainingText)
                .font(.rounded(12.5))
                .monospacedDigit()
                .foregroundStyle(Theme.accent)
        case .meeting:
            if let meeting = calendar.plan.countdown {
                TimelineView(.periodic(from: meeting.start, by: 1)) { context in
                    Text(TimerController.format(meeting.start.timeIntervalSince(context.date)))
                        .font(.rounded(12.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.airdropLight)
                }
            }
        case .download:
            if let fraction = DownloadMonitor.overall(downloads.items) {
                Text("\(Int(fraction * 100))%")
                    .font(.rounded(12.5))
                    .monospacedDigit()
                    .foregroundStyle(Theme.accent)
            } else {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.accent)
            }
        case .agentWorking:
            // Still, not animated: an agent can work for a long time.
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.secondary)
                .accessibilityLabel("Working")
        case .agentWaiting:
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.agent)
                .accessibilityLabel("Needs you")
        case .none:
            EmptyView()
        }
    }
}

/// The clock that shows while the Mac is left alone: the time, the date and the battery.
struct StandbyView: View {
    @EnvironmentObject var model: NotchModel

    var body: some View {
        TimelineView(.everyMinute) { context in
            let battery = SystemStats.readBattery()
            HStack(alignment: .center) {
                Text(context.date, format: .dateTime.hour().minute())
                    .font(.rounded(46, .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(context.date, format: .dateTime.weekday(.wide))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    Text(context.date, format: .dateTime.day().month(.wide))
                        .font(.system(size: 12, weight: .medium))
                    if let battery {
                        Label("\(battery.percent)%", systemImage: battery.symbol)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.bottom, 6)
    }
}

struct PeekRow: View {
    let peek: Peek
    var isBanner = false

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: peek.symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(peek.glyph)
                .frame(width: 22, height: 22)
                .background(Circle().fill(peek.tint))
            VStack(alignment: .leading, spacing: 0) {
                Text(peek.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if let level = peek.level {
                    Capsule().fill(Color.white.opacity(0.2))
                        .overlay(alignment: .leading) { Capsule().fill(Color.white).frame(width: 150 * min(max(level, 0), 1)) }
                        .clipShape(Capsule())
                        .frame(width: 150, height: 5)
                        .padding(.top, 4)
                        .accessibilityLabel("\(Int((level * 100).rounded()))%")
                } else if let subtitle = peek.subtitle {
                    PrivateText(text: subtitle, isBlurred: peek.isPrivate).font(.system(size: 10.5)).foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, isBanner ? 0 : 20)
        .padding(.bottom, isBanner ? 0 : 2)
    }
}

/// An important pop-up while the notch is open: the same row on a solid capsule, with its action and a close button.
struct PeekBanner: View {
    @EnvironmentObject var model: NotchModel
    let peek: Peek

    var body: some View {
        HStack(spacing: 10) {
            PeekRow(peek: peek, isBanner: true)
            if let action = peek.action {
                Chip(title: action.title, selected: true) {
                    model.performPeekAction?(action)
                    model.dismissPeek()
                }
            }
            IconButton(symbol: "xmark", size: 8.5, diameter: 22, help: String(localized: "Dismiss")) { model.dismissPeek() }
        }
        .padding(.leading, 8)
        .padding(.trailing, 8)
        .frame(height: 40)
        .frame(maxWidth: 420)
        .fixedSize(horizontal: true, vertical: false)
        .background(
            Capsule()
                .fill(Color(white: 0.11))
                .overlay(Capsule().strokeBorder(Theme.rim(top: 0.34, bottom: 0.08), lineWidth: 1))
                .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
        )
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Expanded

struct ExpandedView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var agents: AgentController
    @EnvironmentObject var messages: MessagesService

    var body: some View {
        VStack(spacing: 8) {
            HeaderBar()
            ZStack(alignment: .top) {
                if model.isFileDragActive {
                    DropChoiceView()
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else if let request = agents.pending.first {
                    ApprovalCard(request: request, count: agents.pending.count)
                        .id(request.id)
                        .transition(.opacity)
                } else if let message = messages.replying {
                    ReplyCard(message: message)
                        .id(message.id)
                        .transition(.opacity)
                } else {
                    tabContent
                        .id(model.tab)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(.easeOut(duration: 0.16), value: model.isFileDragActive)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
        .overlay(alignment: .bottom) {
            if let peek = model.peek, !model.isFileDragActive, agents.pending.isEmpty, messages.replying == nil {
                PeekBanner(peek: peek)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder private var tabContent: some View {
        switch model.tab {
        case .home: HomeView()
        case .apps: AppsView()
        case .camera: CameraView()
        case .shelf: ShelfView()
        case .airdrop: AirDropView()
        case .clipboard: ClipboardView()
        case .tools: ToolsView()
        case .desk: DeskView()
        }
    }
}

struct HeaderBar: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var stats: SystemStats
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var lensNamespace

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 3) {
                ForEach(Array(model.tabLayout.shown(selected: model.tab).enumerated()), id: \.element) { index, tab in
                    TabButton(tab: tab, number: index + 1, selected: model.tab == tab, lensNamespace: lensNamespace) {
                        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : Theme.lens) { model.tab = tab }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear.frame(width: model.notchSize.width)

            HStack(spacing: 8) {
                if let battery = stats.battery {
                    HStack(spacing: 5) {
                        Text("\(battery.percent)%")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.secondary)
                        Image(systemName: battery.symbol)
                            .font(.system(size: 13))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(battery.isCharging ? Color.green : (battery.level < 0.2 ? Color.red : Color.white))
                    }
                }
                Button {
                    model.isPinned.toggle()
                } label: {
                    Image(systemName: model.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(model.isPinned ? Color.black : Theme.secondary)
                        .frame(width: 24, height: 24)
                        .background {
                            if model.isPinned { Circle().fill(Theme.accent) } else { GlassCircle() }
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(PressableStyle())
                .notchTooltip(model.isPinned ? String(localized: "Unpin") : String(localized: "Keep open"))
                SettingsMenu()
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: model.notchSize.height)
    }
}

struct TabButton: View {
    @EnvironmentObject var model: NotchModel
    let tab: NotchTab
    let number: Int
    let selected: Bool
    let lensNamespace: Namespace.ID
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: tab.symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(selected ? Color.white : Theme.tertiary)
                // Narrows a little when eight tabs share the space beside the camera.
                .frame(minWidth: 18, maxWidth: 26, minHeight: 24, maxHeight: 24)
                .background {
                    if selected {
                        GlassLens().matchedGeometryEffect(id: "tabLens", in: lensNamespace)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .notchTooltip("\(tab.title) (⌘\(number))")
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        // Spring-loaded: hovering a tab while dragging files switches to it.
        .fileDropTarget(
            isTargeted: Binding(
                get: { false },
                set: { targeted in if targeted && !selected { model.tab = tab } }
            )
        ) { _ in false }
    }
}

struct SettingsMenu: View {
    @EnvironmentObject var model: NotchModel

    var body: some View {
        Menu {
            Picker("Appearance", selection: $model.appearance) {
                ForEach(NotchAppearance.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            Picker("Melt colour", selection: $model.meltPalette) {
                ForEach(MeltPalette.allCases) { palette in
                    Text(palette.title).tag(palette)
                }
            }
            Divider()
            Toggle("Open on hover", isOn: $model.openOnHover)
            Toggle("Live activities in the notch", isOn: $model.showLiveActivity)
            Toggle("Hide from screen sharing", isOn: $model.hidesFromScreenSharing)
            Toggle("Launch at login", isOn: $model.launchAtLogin)
            Divider()
            Text("Toggle notch: ⌃⌥N")
            Divider()
            Button("Settings…") { model.openSettings?() }
            Button("Quit NotchDeck") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.secondary)
                .frame(width: 24, height: 24)
                .background(GlassCircle())
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .notchTooltip(String(localized: "Settings"))
    }
}
