import SwiftUI

/// The weather on Home.
struct WeatherWidget: View {
    @EnvironmentObject var weather: WeatherService

    var body: some View {
        Card(padding: 11) {
            VStack(alignment: .leading, spacing: 5) {
                SectionLabel(title: weather.place?.name ?? String(localized: "Weather")).lineLimit(1)
                if let report = weather.report {
                    HStack(spacing: 8) {
                        Image(systemName: report.symbol)
                            .font(.system(size: 21))
                            .symbolRenderingMode(.multicolor)
                            .frame(width: 30)
                        Text(WeatherService.format(report.temperature)).font(.rounded(24)).monospacedDigit()
                    }
                    Text("\(report.summary)  \(WeatherService.format(report.high)) / \(WeatherService.format(report.low))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                } else {
                    Text(
                        weather.problem
                            ?? (weather.place == nil
                                ? String(localized: "Choose a town in Settings › Live") : String(localized: "Getting the forecast"))
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(3)
                }
                Spacer(minLength: 0)
            }
        }
        .notchTooltip(String(localized: "Weather data from MET Norway"))
        .accessibilityElement(children: .combine)
    }
}

/// Prices on Home.
struct MarketsWidget: View {
    @EnvironmentObject var markets: MarketsService

    var body: some View {
        Card(padding: 11) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    SectionLabel(title: String(localized: "Markets"))
                    Spacer(minLength: 0)
                    if let updated = markets.updated {
                        Text(updated, format: .dateTime.hour().minute()).font(.system(size: 9.5)).foregroundStyle(Theme.tertiary)
                    }
                }
                if markets.quotes.isEmpty {
                    Text(
                        markets.problem
                            ?? (!markets.hasKey
                                ? String(localized: "Add your key in Settings › Live")
                                : markets.symbols.isEmpty
                                    ? String(localized: "Add symbols in Settings › Live") : String(localized: "Getting prices"))
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(3)
                }
                ForEach(markets.quotes) { quote in
                    HStack(spacing: 4) {
                        Text(quote.symbol).font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(quote.price, format: .number.precision(.fractionLength(2))).font(.system(size: 10.5)).monospacedDigit()
                        Text(Self.change(quote.change))
                            .font(.system(size: 10.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(quote.change < 0 ? Theme.failure : Theme.success)
                            .frame(width: 52, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
                Spacer(minLength: 0)
            }
        }
        .notchTooltip(String(localized: "Prices from Finnhub. They may be delayed."))
    }

    /// The sign as well as the colour, for anyone who can't tell red from green.
    static func change(_ percent: Double) -> String {
        percent.formatted(.number.precision(.fractionLength(2)).sign(strategy: .always())) + "%"
    }
}

/// Text that stays blurred until the pointer is on it.
struct PrivateText: View {
    let text: String
    let isBlurred: Bool
    @State private var isPointedAt = false

    private var isHidden: Bool { isBlurred && !isPointedAt }

    var body: some View {
        Text(text)
            .blur(radius: isHidden ? 5 : 0)
            .contentShape(Rectangle())
            .onHover { isPointedAt = $0 }
            .animation(.easeOut(duration: 0.15), value: isHidden)
            .accessibilityLabel(isBlurred ? String(localized: "Hidden message") : text)
    }
}

/// Answering a message, shown instead of the tab.
struct ReplyCard: View {
    @EnvironmentObject var messages: MessagesService
    @EnvironmentObject var model: NotchModel
    let message: IncomingMessage
    @State private var draft = ""

    private var canSend: Bool { !messages.isSending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "message.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Theme.success))
                    Text(messages.title(message)).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    IconButton(symbol: "xmark", size: 8.5, diameter: 22, help: String(localized: "Close without sending"), action: close)
                }
                AdaptiveScroll(axis: .vertical) {
                    PrivateText(text: message.text, isBlurred: messages.blursText)
                        .font(.system(size: 12.5))
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxHeight: .infinity)
                if let problem = messages.sendProblem {
                    Text(problem).font(.system(size: 10.5)).foregroundStyle(Theme.failure).lineLimit(2)
                }
                HStack(spacing: 8) {
                    DeskField(placeholder: String(localized: "Reply"), text: $draft, onSubmit: send)
                    Chip(title: messages.isSending ? String(localized: "Sending") : String(localized: "Send"), selected: true, action: send)
                        .disabled(!canSend)
                        .opacity(canSend ? 1 : 0.4)
                }
            }
        }
        .onAppear { model.isEditingText = true }
        // Esc leaves the text field, and with it the reply.
        .onChange(of: model.isEditingText) { _, editing in if !editing { messages.cancelReply() } }
    }

    private func send() {
        if canSend { messages.send(draft) }
    }

    private func close() {
        messages.cancelReply()
        model.isEditingText = false
    }
}

/// Settings › Live.
struct LiveSettings: View {
    @EnvironmentObject var weather: WeatherService
    @EnvironmentObject var markets: MarketsService
    @EnvironmentObject var lyrics: LyricsStore
    @EnvironmentObject var messages: MessagesService
    @State private var town = ""
    @State private var symbols = ""
    @State private var key = ""
    @State private var server = ""

    var body: some View {
        Form {
            weatherSection
            messagesSection
            lyricsSection
            marketsSection
        }
        .formStyle(.grouped)
        .onAppear {
            symbols = markets.symbols.joined(separator: ", ")
            server = lyrics.server
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in messages.start() }
    }

    private var weatherSection: some View {
        Section("Weather") {
            Toggle(isOn: $weather.isEnabled) {
                Text("Show the weather on Home")
                Text(
                    weather.isAvailable
                        ? "The town's position, rounded to about a kilometre, goes to MET Norway. It isn't your own location, which NotchDeck never asks for."
                        : "Weather isn't set up in this build.")
            }
            .disabled(!weather.isAvailable)
            if weather.isEnabled {
                HStack {
                    TextField(
                        "Town", text: $town, prompt: Text(weather.place?.name ?? String(localized: "For example, Bergen, Norway"))
                    ).onSubmit {
                        weather.find(town)
                    }
                    Button("Set") { weather.find(town) }.disabled(town.isEmpty || weather.isLooking)
                }
                note(
                    weather.problem ?? weather.place.map { String(localized: "Showing \($0.fullName). Weather data from MET Norway.") }
                        ?? String(localized: "Apple looks up the town's name when you press Set."))
            }
        }
    }

    private var messagesSection: some View {
        Section("Messages") {
            Toggle(isOn: $messages.isEnabled) {
                Text("Show new messages, and reply")
                Text(
                    "NotchDeck reads new messages from the Messages database on this Mac, which needs Full Disk Access: a permission that covers all your files. Messages aren't stored or sent anywhere. A macOS update could stop this working."
                )
            }
            if messages.isEnabled {
                if messages.access == .denied {
                    HStack(alignment: .firstTextBaseline) {
                        note(
                            String(
                                localized:
                                    "Turn on NotchDeck in Full Disk Access, then come back here. macOS may ask you to reopen NotchDeck."))
                        Spacer()
                        Button("Open Settings") { PrivacyPane.fullDiskAccess.open() }
                    }
                }
                Toggle(isOn: $messages.blursText) {
                    Text("Blur the text until I point at it")
                    Text("Names still show.")
                }
                Toggle("Play a chime", isOn: $messages.playsChime)
                Toggle(isOn: $messages.usesContacts) {
                    Text("Show names from Contacts")
                    Text("Otherwise you see the number or email address. macOS asks for Contacts access.")
                }
                note(
                    String(
                        localized:
                            "macOS still shows its own notification. To see only NotchDeck's, turn off Messages in System Settings › Notifications."
                    )
                )
            }
        }
    }

    private var lyricsSection: some View {
        Section("Lyrics") {
            Toggle(isOn: $lyrics.isEnabled) {
                Text("Show lyrics under the closed notch")
                Text("For Music and Spotify, line by line. NotchDeck comes with no lyrics, so choose where yours are.")
            }
            if lyrics.isEnabled {
                LabeledContent("Folder") {
                    HStack {
                        Text(lyrics.folder?.lastPathComponent ?? String(localized: "None")).foregroundStyle(.secondary).lineLimit(1)
                        if lyrics.folder != nil { Button("Remove") { lyrics.setFolder(nil) } }
                        Button("Choose…") { lyrics.chooseFolder() }
                    }
                }
                note(String(localized: "Timed .lrc files, named \u{201C}Artist - Title.lrc\u{201D}."))
                HStack {
                    TextField("Server", text: $server, prompt: Text("https://")).onSubmit { lyrics.setServer(server) }
                    Button("Set") { lyrics.setServer(server) }.disabled(server == lyrics.server)
                }
                note(
                    lyrics.problem
                        ?? String(
                            localized:
                                "Optional, for a server that works like LRCLIB. It gets each song's title, artist, album and length. Lyrics are usually copyrighted, so use one you have the right to use."
                        )
                )
            }
        }
    }

    private var marketsSection: some View {
        Section("Markets") {
            Toggle(isOn: $markets.isEnabled) {
                Text("Show prices on Home")
                Text(
                    "Up to four symbols from Finnhub, with your own free key. Updated each minute while the notch is open. For information only."
                )
            }
            if markets.isEnabled {
                HStack {
                    SecureField("Finnhub key", text: $key, prompt: Text(markets.hasKey ? "Saved in your keychain" : "Paste your key"))
                        .onSubmit(saveKey)
                    if markets.hasKey, key.isEmpty {
                        Button("Remove") { markets.setKey("") }
                    } else {
                        Button("Save", action: saveKey).disabled(key.isEmpty)
                    }
                }
                HStack {
                    TextField("Symbols", text: $symbols, prompt: Text("AAPL, MSFT")).onSubmit { markets.setSymbols(symbols) }
                    Button("Set") { markets.setSymbols(symbols) }
                }
                HStack(alignment: .firstTextBaseline) {
                    note(
                        markets.problem
                            ?? String(
                                localized: "Finnhub sees your key, your IP address and the symbols. Its free plan is for personal use."))
                    Spacer()
                    Link("Get a key", destination: URL(string: "https://finnhub.io/register")!).font(.caption)
                }
            }
        }
    }

    private func saveKey() {
        guard !key.isEmpty else { return }
        markets.setKey(key)
        key = ""
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
