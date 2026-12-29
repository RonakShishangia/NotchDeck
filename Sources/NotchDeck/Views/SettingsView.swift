import AppKit
import SwiftUI

/// The Settings window (status menu › Settings…, ⋯ › Settings…, or ⌘, while it's open).
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            TabSettings()
                .tabItem { Label("Tabs", systemImage: "square.grid.3x1.below.line.grid.1x2") }
            ExtraSettings()
                .tabItem { Label("Extras", systemImage: "puzzlepiece") }
            LiveSettings()
                .tabItem { Label("Live", systemImage: "cloud.sun") }
            AlertSettings()
                .tabItem { Label("Alerts", systemImage: "bell") }
            AgentSettings()
                .tabItem { Label("Agents", systemImage: "terminal") }
            MediaSettings()
                .tabItem { Label("Media", systemImage: "play.rectangle") }
            AppearanceSettings()
                .tabItem { Label("Appearance", systemImage: "paintpalette") }
            PermissionSettings()
                .tabItem { Label("Permissions", systemImage: "hand.raised") }
            AboutSettings()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 640, height: 480)
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var clipboard: ClipboardStore
    @EnvironmentObject var updates: UpdateController

    var body: some View {
        Form {
            Section {
                Toggle("Open when the pointer hovers the notch", isOn: $model.openOnHover)
                Toggle("Show music, timers and pop-ups in the closed notch", isOn: $model.showLiveActivity)
                Toggle("Launch NotchDeck at login", isOn: $model.launchAtLogin)
            }
            Section {
                Toggle(isOn: $model.showsOnEveryDisplay) {
                    Text("Show the notch on every display")
                    Text(
                        "Point at the notch on any display to open it there. Off keeps it to one: the display with a camera notch, or your main one."
                    )
                }
            }
            Section {
                Toggle("Hide the notch from screen sharing", isOn: $model.hidesFromScreenSharing)
                Text(
                    "You still see the notch, but macOS is asked to leave it out of screen sharing, recordings and screenshots. Whether it does depends on your macOS version and the app you share with, so check with a test call first. Menus and this window can still be seen, and the notch's tooltips are turned off."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Keep clipboard history", isOn: $clipboard.isEnabled)
                Text(
                    "The last 30 things you copy, including up to 10 images, kept in memory only. Items password managers mark as concealed are skipped."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                Toggle("Remember pinned clips", isOn: $clipboard.remembersPins)
                Text(
                    clipboard.remembersPins
                        ? "Saves only your pins on this Mac, so they're still there after NotchDeck quits. The history is never saved."
                        : "Pins stay in memory until NotchDeck quits. Nothing from the clipboard is saved."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Toggle the notch") {
                    Text(model.hotKeyAvailable ? "⌃⌥N" : "⌃⌥N is in use by another app")
                        .foregroundStyle(model.hotKeyAvailable ? .primary : .secondary)
                }
                LabeledContent("Switch tabs", value: "⌘1 – ⌘\(model.tabLayout.visible.count)")
                LabeledContent("Close the notch", value: "Esc")
                Text("⌘ number and Esc work after you open the notch with ⌃⌥N or from the menu bar. Hovering never takes the keyboard.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Check for updates automatically", isOn: $updates.automaticallyChecksForUpdates)
                    .disabled(!updates.isAvailable)
                HStack(alignment: .firstTextBaseline) {
                    Text(updateFootnote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Check Now") { updates.checkForUpdates() }
                        .disabled(!(updates.canCheckForUpdates || updates.hasPendingUpdate))
                }
            }
        }
        .formStyle(.grouped)
    }

    private var updateFootnote: String {
        guard updates.isAvailable else { return String(localized: "Updates aren't set up in this build.") }
        let host = updates.feedHost ?? String(localized: "the update server")
        return updates.automaticallyChecksForUpdates
            ? String(
                localized:
                    "Once a day, NotchDeck asks \(host) whether there's a newer version. Updates are verified before they're installed.")
            : String(localized: "NotchDeck only contacts \(host) when you click Check Now.")
    }
}

private struct TabSettings: View {
    @EnvironmentObject var model: NotchModel

    var body: some View {
        Form {
            Section {
                ForEach(model.tabLayout.available) { tab in
                    HStack(spacing: 10) {
                        Toggle(isOn: visible(tab)) {
                            Label(tab.title, systemImage: tab.symbol)
                        }
                        .toggleStyle(.checkbox)
                        .disabled(tab == .home)
                        Spacer()
                        moveButton(tab, by: -1, symbol: "chevron.up", label: String(localized: "Move \(tab.title) earlier"))
                        moveButton(tab, by: 1, symbol: "chevron.down", label: String(localized: "Move \(tab.title) later"))
                    }
                }
            } footer: {
                HStack(alignment: .firstTextBaseline) {
                    Text("Home is always first. A hidden tab still opens from the menu bar, from links, and when you drop files.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset") { model.tabLayout.reset() }
                        .disabled(model.tabLayout.isStandard)
                }
            }
            HomeTilesSection()
        }
        .formStyle(.grouped)
    }

    private func visible(_ tab: NotchTab) -> Binding<Bool> {
        Binding(
            get: { !model.tabLayout.hidden.contains(tab) },
            set: { model.tabLayout.setVisible($0, tab) })
    }

    private func moveButton(_ tab: NotchTab, by offset: Int, symbol: String, label: String) -> some View {
        Button {
            model.tabLayout.move(tab, by: offset)
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(.borderless)
        .disabled(!model.tabLayout.canMove(tab, by: offset))
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Which tiles Home shows, and in what order.
private struct HomeTilesSection: View {
    @EnvironmentObject var home: HomeStore

    var body: some View {
        Section {
            Toggle("Choose Home's tiles", isOn: $home.isCustom)
            if home.isCustom {
                ForEach(home.order) { widget in
                    let isAvailable = !home.unavailable.contains(widget)
                    HStack(spacing: 10) {
                        Toggle(isOn: Binding(get: { isAvailable && home.shown.contains(widget) }, set: { home.set(widget, shown: $0) })) {
                            Label(widget.title, systemImage: widget.symbol)
                            if !isAvailable { Text(widget.tool == nil ? "Turn it on in Live first" : "Turn it on in Extras first") }
                        }
                        .toggleStyle(.checkbox)
                        .disabled(!isAvailable || (!home.shown.contains(widget) && home.isFull))
                        Spacer()
                        move(widget, by: -1, symbol: "chevron.up", label: String(localized: "Move \(widget.title) earlier"))
                        move(widget, by: 1, symbol: "chevron.down", label: String(localized: "Move \(widget.title) later"))
                    }
                }
            }
        } header: {
            Text("Home")
        } footer: {
            if home.isCustom {
                Text("Six tiles fit, or Now playing and four others.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func move(_ widget: HomeWidget, by offset: Int, symbol: String, label: String) -> some View {
        Button {
            home.move(widget, by: offset)
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(.borderless)
        .disabled(!home.canMove(widget, by: offset))
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct ExtraSettings: View {
    @EnvironmentObject var desk: DeskStore
    @EnvironmentObject var downloads: DownloadMonitor
    @EnvironmentObject var pockets: PocketController
    @EnvironmentObject var shelf: ShelfStore

    var body: some View {
        Form {
            Section {
                ForEach(DeskTool.allCases) { tool in
                    Toggle(isOn: isOn(tool)) {
                        Label(tool.title, systemImage: tool.symbol)
                        Text(detail(tool))
                    }
                }
            } header: {
                Text("Desk")
            } footer: {
                Text(
                    "Turning any of these on adds a Desk tab to the notch. What you write is saved only on this Mac, and it's kept if you turn a tool off."
                )
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Section("Teleprompter") {
                Toggle(isOn: $desk.followsVoice) {
                    Text("Follow my voice")
                    Text(
                        "The script moves as you speak it. Your voice is recognised on this Mac and never recorded or sent. macOS asks for the microphone and speech recognition."
                    )
                }
                .disabled(!desk.enabled.contains(.teleprompter))
            }
            Section("Files") {
                Toggle(isOn: $downloads.isEnabled) {
                    Text("Show downloads in the notch")
                    Text(
                        "Follows downloads to your Downloads folder in Safari, Chrome and other browsers that report their progress to macOS."
                    )
                }
                Toggle(isOn: $pockets.isEnabled) {
                    Text("Shake a file to open a pocket")
                    Text("Shake a file from side to side while dragging it, and a small floating window opens to hold it for now.")
                }
                Toggle(isOn: $shelf.downloadsLinks) {
                    Text("Download copied links")
                    Text(
                        "Adds Paste link to the Shelf. It downloads the https link you copied to your Downloads folder, only when you click it. The website sees the request, as it would from a browser."
                    )
                }
            }
        }
        .formStyle(.grouped)
    }

    private func isOn(_ tool: DeskTool) -> Binding<Bool> {
        Binding(
            get: { desk.enabled.contains(tool) },
            set: { if $0 { desk.enabled.insert(tool) } else { desk.enabled.remove(tool) } })
    }

    private func detail(_ tool: DeskTool) -> String {
        switch tool {
        case .notes: String(localized: "A page for quick notes.")
        case .todo: String(localized: "A short list you tick off.")
        case .countdown: String(localized: "Days left until dates you choose.")
        case .teleprompter: String(localized: "Scrolls your script right below the camera, so you look at it while you read.")
        case .shell:
            String(
                localized:
                    "Runs a command you type and shows its output, with a Stop button. Commands run as you, with the same access NotchDeck has."
            )
        case .typewriter: String(localized: "A sheet of paper with the sound of keys. You can turn the sound off.")
        }
    }
}

private struct AlertSettings: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var power: PowerMonitor
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var bluetooth: BluetoothMonitor
    @EnvironmentObject var levels: LevelMonitor
    @State private var bluetoothAccess = Permissions.bluetooth
    @State private var canReadBrightness = LevelMonitor.canReadBrightness

    var body: some View {
        Form {
            if !model.showLiveActivity {
                Section {
                    Text(
                        "Pop-ups are off. Turn on \u{201C}Show music, timers and pop-ups in the closed notch\u{201D} in General to see these."
                    )
                    .foregroundStyle(.secondary)
                }
            }
            Section("Battery") {
                Toggle("Pop up when you plug in or the battery drops to \(PowerAlerts.lowPercent)%", isOn: $power.isEnabled)
            }
            Section {
                Toggle("Show the volume as it changes", isOn: $levels.showsVolume)
                Toggle("Show the brightness as it changes", isOn: $levels.showsBrightness)
                    .disabled(!canReadBrightness)
            } header: {
                Text("Volume and brightness")
            } footer: {
                Text(
                    canReadBrightness
                        ? "macOS still shows its own display as well. Apps can't turn that off."
                        : "Brightness works on a MacBook's own display. macOS still shows its own volume display as well."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Bluetooth") {
                Toggle("Pop up when a device connects or disconnects", isOn: $bluetooth.isEnabled)
                Text(
                    "Shows the names of paired devices, such as headphones. macOS asks for Bluetooth access. NotchDeck never scans for devices."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                if bluetooth.isEnabled && bluetoothAccess == .denied {
                    HStack(alignment: .firstTextBaseline) {
                        Text("NotchDeck isn't allowed to use Bluetooth.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Settings") { PrivacyPane.bluetooth.open() }
                    }
                }
            }
            Section("Meetings") {
                Toggle("Show upcoming meetings", isOn: $calendar.isEnabled)
                Text(
                    "Five minutes before a meeting, a pop-up and a countdown appear in the notch. Home shows your next event, with Join for video calls. macOS calls this full access to your calendars, but NotchDeck only reads events. It never changes, saves or sends them."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                Toggle("Hide event titles", isOn: $calendar.hidesTitles)
                    .disabled(!calendar.isEnabled)
                if calendar.isEnabled && calendar.access == .denied {
                    HStack(alignment: .firstTextBaseline) {
                        Text("NotchDeck isn't allowed to read your calendars.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Settings") { PrivacyPane.calendars.open() }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            if calendar.isEnabled { calendar.refresh() }
            bluetoothAccess = Permissions.bluetooth
        }
    }
}

private struct MediaSettings: View {
    @EnvironmentObject var media: MediaController

    var body: some View {
        Form {
            Section("Now playing") {
                Toggle("Show what's playing in other apps", isOn: $media.showsOtherApps)
                    .disabled(!media.otherAppsAvailable)
                Text(footnote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LiveVideoSettings(live: media.liveVideo, isAvailable: media.showsOtherApps && media.otherAppsAvailable)
        }
        .formStyle(.grouped)
    }

    private var footnote: String {
        guard media.otherAppsAvailable else { return String(localized: "This version of macOS doesn't report which app is playing sound.") }
        return media.showsOtherApps
            ? String(
                localized:
                    "When a browser or another app plays sound, the Home tile shows which app it is. NotchDeck sees the app and nothing else: no titles, no web addresses. Calls and meetings are never shown."
            )
            : String(localized: "The Home tile shows Music and Spotify only.")
    }
}

private struct LiveVideoSettings: View {
    @ObservedObject var live: LiveVideo
    let isAvailable: Bool
    @State private var hasPermission = LiveVideo.hasPermission

    var body: some View {
        Section("Live video") {
            Toggle("Show the video live in the notch", isOn: $live.isEnabled)
                .disabled(!isAvailable)
            Text(
                "While the notch is open on Home, the tile shows the playing app's window live, cropped to the part that's moving. Nothing is recorded, saved or sent, and it stops when the notch closes or you switch tabs. Needs Screen Recording. Protected video, such as Netflix, shows black."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            if live.isEnabled && !hasPermission {
                HStack(alignment: .firstTextBaseline) {
                    Text("Screen Recording isn't allowed yet. After you allow it, macOS may ask you to quit and reopen NotchDeck.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Settings") { PrivacyPane.screenRecording.open() }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            hasPermission = LiveVideo.hasPermission
            live.refresh()
        }
        .onChange(of: live.isEnabled) { _, _ in hasPermission = LiveVideo.hasPermission }
    }
}

private struct AppearanceSettings: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var look: LookStore
    @EnvironmentObject var standby: StandbyMonitor

    var body: some View {
        Form {
            Section {
                Picker("Open notch", selection: $model.appearance) {
                    ForEach(NotchAppearance.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                Picker("Melt colour", selection: $model.meltPalette) {
                    ForEach(MeltPalette.allCases) { palette in
                        Text(palette.title).tag(palette)
                    }
                }
            } footer: {
                Text(
                    "The closed notch always stays solid black so it matches the camera housing. With Reduce Transparency on, the open notch is solid; with Reduce Motion on, the melt is replaced by a fade."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Section("Colour") {
                Picker("Accent", selection: $look.accentStyle) {
                    ForEach(AccentStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                if look.accentStyle == .custom {
                    ColorPicker("Custom colour", selection: customAccent, supportsOpacity: false)
                }
                Toggle(isOn: $look.glows) {
                    Text("Colour glow")
                    Text("A soft light around the notch, in the colour of the album art or whatever is showing.")
                }
            }
            Section("Atmosphere") {
                Picker(selection: $look.atmosphere) {
                    ForEach(Atmosphere.allCases) { scene in
                        Text(scene.title).tag(scene)
                    }
                } label: {
                    Text("Scene behind the open notch")
                    Text("It stands still with Reduce Motion or in Low Power Mode.")
                }
                Toggle(isOn: $look.partyMode) {
                    Text("Party Mode")
                    Text("Adds a button to Home that fills the screen with the music that's playing. Esc closes it.")
                }
            }
            Section("Standby") {
                Toggle(isOn: $standby.isEnabled) {
                    Text("Show a clock when you're away")
                    Text(
                        "The notch shows the time, date and battery until you're back. It never covers a full-screen app, and your display still sleeps as usual."
                    )
                }
                Picker("After", selection: $standby.minutes) {
                    ForEach(StandbyMonitor.delays, id: \.self) { Text($0 == 1 ? "1 minute" : "\($0) minutes").tag($0) }
                }
                .disabled(!standby.isEnabled)
            }
        }
        .formStyle(.grouped)
    }
}

extension AppearanceSettings {
    fileprivate var customAccent: Binding<Color> {
        Binding(get: { look.customAccent.color }, set: { look.customAccent = RGB(NSColor($0)) ?? look.customAccent })
    }
}

private struct PermissionSettings: View {
    @EnvironmentObject var messages: MessagesService
    @State private var camera = Permissions.camera
    @State private var accessibility = Permissions.accessibility
    @State private var music = Permissions.automation(bundleID: MediaSource.music.bundleID)
    @State private var spotify = Permissions.automation(bundleID: MediaSource.spotify.bundleID)
    @State private var systemEvents = Permissions.automation(bundleID: "com.apple.systemevents")
    @State private var screenRecording = Permissions.screenRecording
    @State private var calendars = Permissions.calendars
    @State private var bluetooth = Permissions.bluetooth
    @State private var microphone = Permissions.microphone
    @State private var speech = Permissions.speech
    @State private var contacts = Permissions.contacts

    var body: some View {
        Form {
            Section {
                PermissionRow(title: String(localized: "Camera"), detail: String(localized: "Mirror tab"), state: camera, pane: .camera)
                PermissionRow(
                    title: String(localized: "Screen Recording"),
                    detail: String(localized: "Live video in the Home tile, if you turn it on"), state: screenRecording,
                    pane: .screenRecording)
                PermissionRow(
                    title: String(localized: "Calendars"), detail: String(localized: "Upcoming meetings, if you turn them on"),
                    state: calendars, pane: .calendars)
                PermissionRow(
                    title: String(localized: "Bluetooth"), detail: String(localized: "Device pop-ups, if you turn them on"),
                    state: bluetooth, pane: .bluetooth)
                PermissionRow(
                    title: String(localized: "Microphone"),
                    detail: String(localized: "Teleprompter that follows your voice, if you turn it on"), state: microphone,
                    pane: .microphone)
                PermissionRow(
                    title: String(localized: "Speech Recognition"), detail: String(localized: "Same teleprompter, only on this Mac"),
                    state: speech, pane: .speechRecognition)
                PermissionRow(
                    title: String(localized: "Contacts"), detail: String(localized: "Names on messages, if you turn them on"),
                    state: contacts, pane: .contacts)
                PermissionRow(
                    title: String(localized: "Full Disk Access"), detail: String(localized: "New messages, if you turn them on"),
                    state: messages.permission,
                    pane: .fullDiskAccess)
                PermissionRow(
                    title: String(localized: "Automation · Music"), detail: String(localized: "Now playing and controls"), state: music,
                    pane: .automation)
                PermissionRow(
                    title: String(localized: "Automation · Spotify"), detail: String(localized: "Now playing and controls"), state: spotify,
                    pane: .automation)
                PermissionRow(
                    title: String(localized: "Automation · System Events"), detail: String(localized: "Dark Mode toggle"),
                    state: systemEvents, pane: .automation)
                PermissionRow(
                    title: String(localized: "Accessibility"), detail: String(localized: "Media keys for other players, like a browser"),
                    state: accessibility,
                    pane: .accessibility)
            } footer: {
                Text(
                    "macOS asks for each one the first time a feature needs it, and may ask before NotchDeck saves to your Desktop, Documents or Downloads folder. What NotchDeck sees stays on your Mac, except what you choose to send."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in refresh() }
    }

    private func refresh() {
        camera = Permissions.camera
        accessibility = Permissions.accessibility
        music = Permissions.automation(bundleID: MediaSource.music.bundleID)
        spotify = Permissions.automation(bundleID: MediaSource.spotify.bundleID)
        systemEvents = Permissions.automation(bundleID: "com.apple.systemevents")
        screenRecording = Permissions.screenRecording
        calendars = Permissions.calendars
        bluetooth = Permissions.bluetooth
        microphone = Permissions.microphone
        speech = Permissions.speech
        contacts = Permissions.contacts
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let state: PermissionState
    let pane: PrivacyPane

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Label(state.label, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .foregroundStyle(tint)
                .font(.callout)
            Button("Open…") { pane.open() }
                .help("Open Privacy & Security in System Settings")
        }
    }

    private var symbol: String {
        switch state {
        case .granted: "checkmark.circle.fill"
        case .denied: "xmark.circle.fill"
        case .notDetermined: "questionmark.circle"
        case .appNotRunning: "minus.circle"
        }
    }

    private var tint: Color {
        switch state {
        case .granted: .green
        case .denied: .red
        case .notDetermined, .appNotRunning: .secondary
        }
    }
}

private struct AboutSettings: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)
            Text("NotchDeck").font(.title2.weight(.semibold))
            Text("Version \(AppInfo.version) (\(AppInfo.build))")
                .foregroundStyle(.secondary)
            Text("Your MacBook notch, made liquid.")
                .padding(.top, 4)
            Text(AppInfo.copyright)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum AppInfo {
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev" }
    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0" }
    static var copyright: String { Bundle.main.infoDictionary?["NSHumanReadableCopyright"] as? String ?? "" }
}

/// Hosts `SettingsView` in a regular window. NotchDeck has no Dock icon, so showing it activates the app.
@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let makeContent: () -> AnyView

    init(makeContent: @escaping () -> AnyView) {
        self.makeContent = makeContent
    }

    func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: makeContent().followsReadingDirection()))
            window.title = String(localized: "NotchDeck Settings")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
