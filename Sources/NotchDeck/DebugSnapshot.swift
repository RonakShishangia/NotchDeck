#if DEBUG
    import AgentWire
    import AppKit
    import SwiftUI

    /// `NotchDeck --snapshot <dir>` (debug builds only) renders every notch state to PNG files
    /// over a mock menu bar, so layouts can be compared with the design canvas without screen access.
    @MainActor
    enum DebugSnapshot {
        static func runIfRequested(_ delegate: AppDelegate) -> Bool {
            let args = CommandLine.arguments
            guard let flag = args.firstIndex(of: "--snapshot"), args.count > flag + 1 else { return false }
            let directory = URL(fileURLWithPath: args[flag + 1], isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            let model = delegate.model
            let look = delegate.look
            func resetLook() {
                look.accentStyle = .amber
                look.glows = false
                look.atmosphere = .none
                look.partyMode = false
            }
            resetLook()
            defer { resetLook() }
            model.notchSize = CGSize(width: 191, height: 32)  // 179pt MacBook Air notch + ears
            delegate.media.debugShowSample()
            delegate.clipboard.isEnabled = true
            var clips: [ClipItem.Content] = [
                "git commit -m \"Add drag-out support to Shelf\"",
                "developer.apple.com/documentation/appkit/nspanel",
                "Design review moved to 3:30, same room",
                "#FF9F43",
                "swift build -c release && ./build.sh",
                "Order 48213-A ships Friday",
            ].map { .text($0) }
            if let screenshot = sampleScreenshot() { clips.insert(.image(screenshot), at: 1) }
            delegate.clipboard.debugShowSample(
                clips, pins: [.text("14 Harbour Road, Flat 3B"), .text("git push origin HEAD"), .text("#FF9F43")])
            delegate.shelf.debugShowSample([
                URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"),
                URL(fileURLWithPath: "/Library/Desktop Pictures"),
                URL(fileURLWithPath: "/etc/hosts"),
            ])

            func render(
                _ name: String, expanded: Bool, tab: NotchTab = .home, activity: LiveActivity = .none, peek: Peek? = nil, size: CGSize
            ) {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    model.isExpanded = expanded
                    model.tab = tab
                    model.liveActivity = activity
                    model.debugShowPeek(peek)
                }
                let view = ZStack(alignment: .top) {
                    SnapshotWallpaper()
                    Color(red: 0.04, green: 0.055, blue: 0.13).opacity(0.3).frame(height: 32)
                    NotchRootView()
                        .environmentObject(model)
                        .environmentObject(delegate.media)
                        .environmentObject(delegate.apps)
                        .environmentObject(delegate.camera)
                        .environmentObject(delegate.shelf)
                        .environmentObject(delegate.clipboard)
                        .environmentObject(delegate.timer)
                        .environmentObject(delegate.stats)
                        .environmentObject(delegate.actions)
                        .environmentObject(delegate.airdrop)
                        .environmentObject(delegate.pointer)
                        .environmentObject(delegate.melt)
                        .environmentObject(delegate.calendar)
                        .environmentObject(delegate.agents)
                        .environmentObject(delegate.desk)
                        .environmentObject(delegate.look)
                        .environmentObject(delegate.home)
                        .environmentObject(delegate.downloads)
                        .environmentObject(delegate.shell)
                        .environmentObject(delegate.voice)
                        .environmentObject(delegate.weather)
                        .environmentObject(delegate.markets)
                        .environmentObject(delegate.lyrics)
                        .environmentObject(delegate.messages)
                }
                .frame(width: size.width, height: size.height)
                .environment(\.colorScheme, .dark)
                .environment(\.isSnapshotRendering, true)
                .followsReadingDirection()

                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                guard let image = renderer.nsImage,
                    let tiff = image.tiffRepresentation,
                    let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
                else {
                    print("✗ \(name)")
                    return
                }
                let url = directory.appendingPathComponent("\(name).png")
                try? png.write(to: url)
                print("✓ \(url.path)")
            }

            let expandedSize = CGSize(width: 880, height: 300)
            let collapsedSize = CGSize(width: 640, height: 110)
            render("1-idle", expanded: false, size: collapsedSize)
            render("2-live-music", expanded: false, activity: .media, size: collapsedSize)
            delegate.timer.start(minutes: 25)
            render("3-live-timer", expanded: false, activity: .timer, size: collapsedSize)
            delegate.timer.reset()
            render(
                "4-peek", expanded: false, activity: .media,
                peek: Peek(symbol: "music.note", title: "Low Tide", subtitle: "Saltwater Radio"), size: collapsedSize)
            model.tabLayout.unavailable = [.desk]
            for (index, tab) in NotchTab.allCases.filter({ $0 != .desk }).enumerated() {
                if tab == .tools { delegate.timer.start(minutes: 5) }
                render("\(index + 5)-\(tab.rawValue)", expanded: true, tab: tab, size: expandedSize)
            }
            model.isFileDragActive = true
            render("12-drag-choice", expanded: true, tab: .home, size: expandedSize)
            render("13-drag-choice-apps", expanded: true, tab: .apps, size: expandedSize)
            model.isFileDragActive = false
            render(
                "14-airdrop-peek", expanded: false,
                peek: Peek(
                    symbol: "checkmark", title: String(localized: "Sent with AirDrop"), subtitle: Plural.files(3), tint: Theme.airdrop,
                    glyph: .white),
                size: collapsedSize)

            delegate.timer.startBreak()
            render("19-live-break", expanded: false, activity: .timer, size: collapsedSize)
            delegate.timer.startFocus()
            render("20-tools-focus", expanded: true, tab: .tools, size: expandedSize)
            delegate.timer.reset()
            render("18-banner", expanded: true, peek: TimerMode.focus.finishedPeek, size: expandedSize)
            let charging = BatteryInfo(level: 0.62, isCharging: true, isPluggedIn: true)
            render("21-charging-peek", expanded: false, peek: PowerAlerts.Alert.pluggedIn(charging).peek, size: collapsedSize)

            let soon = UpcomingEvent(
                id: "sample", title: "Design review", start: Date() + 270, end: Date() + 2_070,
                link: URL(string: "https://meet.google.com/abc-defg-hij"), isMeeting: true)
            delegate.calendar.debugShowSample([soon])
            render("22-live-meeting", expanded: false, activity: .meeting, size: collapsedSize)
            render("23-meeting-peek", expanded: false, activity: .meeting, peek: soon.peek(title: soon.title), size: collapsedSize)
            render("24-home-meeting", expanded: true, tab: .home, size: expandedSize)
            delegate.calendar.debugShowSample([])

            let working = AgentMessage(event: .working, session: "a", project: "harbour-site")
            delegate.agents.debugShow([working])
            render("25-live-agent-working", expanded: false, activity: .agentWorking, size: collapsedSize)
            render("26-home-agent", expanded: true, tab: .home, size: expandedSize)
            delegate.agents.debugShow([
                AgentMessage(
                    event: .permission, session: "a", project: "harbour-site",
                    request: .init(
                        tool: "Bash", folder: "/Users/sam/Code/harbour-site",
                        input: #"{"command":"npm run build && rsync -a dist/ staging:/srv/www/","description":"Build and copy to staging"}"#
                    ))
            ])
            render(
                "27-agent-needs-you", expanded: false, activity: .agentWaiting,
                peek: Peek(
                    symbol: "hand.raised.fill", title: String(localized: "Claude needs you"), subtitle: "harbour-site", tint: Theme.agent),
                size: collapsedSize)
            render("28-agent-approval", expanded: true, tab: .home, size: expandedSize)
            delegate.agents.debugShow([])

            model.tabLayout.unavailable = []
            for tool in DeskTool.allCases {
                delegate.desk.debugShowSample(tool)
                render("29-desk-\(tool.rawValue)", expanded: true, tab: .desk, size: expandedSize)
            }
            model.tabLayout.unavailable = [.desk]

            look.artworkColor = RGB(0.62, 0.35, 0.4)
            look.glows = true
            render("30-glow-music", expanded: false, activity: .media, size: collapsedSize)
            look.accentStyle = .sky
            look.partyMode = true
            // Twice, so the change of accent isn't caught halfway.
            render("31-home-sky-glow", expanded: true, tab: .home, size: expandedSize)
            render("31-home-sky-glow", expanded: true, tab: .home, size: expandedSize)
            look.glows = false
            for scene in Atmosphere.allCases where scene != .none {
                look.atmosphere = scene
                render("32-atmosphere-\(scene.rawValue)", expanded: true, tab: .tools, size: expandedSize)
            }
            resetLook()
            render(
                "33-volume", expanded: false, activity: .media, peek: LevelMonitor.volumePeek(level: 0.6, muted: false), size: collapsedSize
            )
            model.isStandby = true
            render("34-standby", expanded: false, size: CGSize(width: 640, height: 150))
            model.isStandby = false
            let party = ImageRenderer(
                content: PartyView().environmentObject(delegate.media).environmentObject(look).frame(width: 1470, height: 956))
            if let tiff = party.nsImage?.tiffRepresentation,
                let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            {
                try? png.write(to: directory.appendingPathComponent("35-party.png"))
            }

            renderBigger(delegate, directory: directory) { name, expanded, tab, activity in
                render(name, expanded: expanded, tab: tab, activity: activity, size: expanded ? expandedSize : collapsedSize)
            }

            for isPrivate in [false, true] {
                render(
                    isPrivate ? "52-message-blurred" : "51-message", expanded: false,
                    peek: Peek(
                        symbol: "message.fill", title: "Maya Torres", subtitle: "Running ten minutes late, save me a seat?",
                        tint: Theme.success,
                        glyph: .white, isPrivate: isPrivate), size: collapsedSize)
            }

            // Melt keyframes, at the same moments as the design canvas filmstrip.
            delegate.timer.reset()
            let meltSize = CGSize(width: 880, height: 330)
            let collapsedNotch = model.notchSize
            let opening: [Double] = [140, 300, 520, 880]
            let closing: [Double] = [200, 330, 470, 700]
            for ms in opening {
                delegate.melt.debugFrame = (.opening, ms / 880, collapsedNotch)
                render("m-open-\(Int(ms))ms", expanded: true, tab: .home, size: meltSize)
            }
            for ms in closing {
                delegate.melt.debugFrame = (.closing, ms / 820, collapsedNotch)
                render("m-close-\(Int(ms))ms", expanded: false, tab: .home, size: meltSize)
            }
            delegate.melt.debugFrame = nil

            // Another app playing sound, with Music paused behind it.
            delegate.media.debugShowOtherApp(name: "Safari", bundleID: "com.apple.Safari", appPath: "/Applications/Safari.app")
            render("15-home-other-app", expanded: true, tab: .home, size: expandedSize)
            render("16-live-other-app", expanded: false, activity: .media, size: collapsedSize)
            delegate.media.debugShowLiveVideo()
            render("17-home-live-video", expanded: true, tab: .home, size: expandedSize)
            return true
        }

        /// Chosen Home tiles, downloads, the shell, voice follow, a copy on another display and a file pocket.
        private static func renderBigger(
            _ delegate: AppDelegate, directory: URL, render: (String, Bool, NotchTab, LiveActivity) -> Void
        ) {
            let home = delegate.home
            let desk = delegate.desk
            let tools = desk.enabled
            desk.enabled = Set(DeskTool.allCases)
            home.isCustom = true
            func show(_ widgets: [HomeWidget]) { for widget in HomeWidget.allCases { home.set(widget, shown: widgets.contains(widget)) } }
            show([.playing, .clock, .system, .todo, .countdown])
            render("36-home-tiles", true, .home, .none)
            show([.clock, .status, .system, .todo, .notes, .shelf])
            render("37-home-six", true, .home, .none)
            show([.clock, .system, .todo, .shelf])
            render("38-home-four", true, .home, .none)
            show([])
            render("39-home-empty", true, .home, .none)
            show(HomeLayout.standard)
            home.isCustom = false

            desk.selected = .shell
            delegate.shell.debugShowSample()
            render("40-shell", true, .desk, .none)
            delegate.shell.clear()
            desk.selected = .teleprompter
            desk.followsVoice = true
            render("41-voice-follow", true, .desk, .none)
            desk.followsVoice = false
            desk.enabled = tools

            // Live: weather, markets, lyrics and messages, all with made-up content.
            let live = home.unavailable
            home.unavailable = []
            home.isCustom = true
            show([.playing, .clock, .weather, .markets, .todo])
            delegate.weather.debugShowSample(WeatherReport(temperature: 7.4, high: 9.1, low: 2.6, code: "lightrainshowers_day"))
            delegate.markets.debugShowSample([
                Quote(symbol: "AAPL", price: 231.4, change: 1.24), Quote(symbol: "MSFT", price: 418.92, change: -0.61),
                Quote(symbol: "BRK.B", price: 9462.1, change: 0.08), Quote(symbol: "OANDA:EUR_USD", price: 1.08, change: -12.5),
            ])
            render("47-weather-markets", true, .home, .none)
            delegate.weather.debugShowSample(nil)
            delegate.markets.debugShowSample([])
            render("48-weather-markets-empty", true, .home, .none)
            show(HomeLayout.standard)
            home.isCustom = false
            home.unavailable = live

            delegate.lyrics.debugShowSample("The tide goes out, the boats lean in to rest")
            delegate.model.showsLyrics = true
            render("49-lyrics", false, .home, .media)
            delegate.lyrics.debugShowSample(nil)
            delegate.model.showsLyrics = false

            let message = IncomingMessage(
                id: 1, sender: "Maya Torres", chat: "sample", groupName: nil,
                text: "Running ten minutes late, can you save me a seat near the front?",
                date: Date())
            delegate.messages.debugShowReply(message)
            render("50-reply", true, .home, .none)
            delegate.messages.debugShowReply(nil)
            delegate.model.isEditingText = false

            delegate.downloads.debugShowSample([.init(id: UUID(), name: "Harbour.zip", fraction: 0.42)])
            render("42-download", false, .home, .download)
            delegate.downloads.debugShowSample([.init(id: UUID(), name: "Harbour.zip", fraction: nil)])
            render("43-download-unknown", false, .home, .download)
            delegate.downloads.debugShowSample([])

            delegate.model.liveActivity = .media
            let copy = NotchCopyView(notchSize: CGSize(width: 202, height: 24))
                .environmentObject(delegate.model).environmentObject(delegate.media).environmentObject(delegate.timer)
                .environmentObject(delegate.calendar).environmentObject(delegate.look).environmentObject(delegate.downloads)
                .environmentObject(delegate.lyrics)
            save(copy.frame(width: 640, height: 110).background(SnapshotWallpaper()), "44-other-display", directory)
            delegate.model.liveActivity = .none

            let pocket = Pocket()
            save(PocketView(pocket: pocket, onClose: {}, onShelf: {}, onAirDrop: {}), "45-pocket-empty", directory)
            pocket.add([URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), URL(fileURLWithPath: "/etc/hosts")])
            save(PocketView(pocket: pocket, onClose: {}, onShelf: {}, onAirDrop: {}), "46-pocket", directory)
        }

        private static func save(_ view: some View, _ name: String, _ directory: URL) {
            let renderer = ImageRenderer(
                content: view.environment(\.isSnapshotRendering, true).followsReadingDirection())
            renderer.scale = 2
            guard let tiff = renderer.nsImage?.tiffRepresentation,
                let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            else { return print("✗ \(name)") }
            try? png.write(to: directory.appendingPathComponent("\(name).png"))
        }

        /// A made-up screenshot for the Clipboard tab: the snapshot wallpaper at a MacBook Air's resolution.
        private static func sampleScreenshot() -> ClipImage? {
            let renderer = ImageRenderer(content: SnapshotWallpaper().frame(width: 756, height: 491))
            renderer.scale = 2
            guard let image = renderer.cgImage, let png = ClipImage.pngData(from: image) else { return nil }
            return ClipImage(data: png)
        }
    }

    /// Dusk landscape matching the design canvas, so translucency is visible in snapshot renders.
    private struct SnapshotWallpaper: View {
        var body: some View {
            GeometryReader { geometry in
                let width = geometry.size.width
                let height = geometry.size.height
                ZStack(alignment: .topLeading) {
                    LinearGradient(
                        stops: [
                            .init(color: Color(red: 0.086, green: 0.133, blue: 0.361), location: 0),
                            .init(color: Color(red: 0.29, green: 0.231, blue: 0.561), location: 0.38),
                            .init(color: Color(red: 0.788, green: 0.376, blue: 0.478), location: 0.7),
                            .init(color: Color(red: 0.949, green: 0.604, blue: 0.384), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    Circle()
                        .fill(Color(red: 1, green: 0.843, blue: 0.588))
                        .frame(width: height * 0.36, height: height * 0.36)
                        .shadow(color: Color(red: 1, green: 0.89, blue: 0.66).opacity(0.8), radius: 40)
                        .position(x: width * 0.66, y: height * 0.36)
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: height * 0.8))
                        for step in 0...8 {
                            let x = width * CGFloat(step) / 8
                            path.addLine(to: CGPoint(x: x, y: height * (step.isMultiple(of: 2) ? 0.72 : 0.82)))
                        }
                        path.addLine(to: CGPoint(x: width, y: height))
                        path.addLine(to: CGPoint(x: 0, y: height))
                        path.closeSubpath()
                    }
                    .fill(Color(red: 0.357, green: 0.227, blue: 0.471))
                }
            }
        }
    }
#endif
