import SwiftUI

/// Home, made of the tiles you chose.
struct WidgetHome: View {
    @EnvironmentObject var home: HomeStore
    @EnvironmentObject var model: NotchModel

    var body: some View {
        switch HomeLayout.make(home.widgets) {
        case .large(let beside):
            HStack(spacing: 10) {
                NowPlayingCard()
                if !beside.isEmpty {
                    VStack(spacing: 10) { ForEach(beside) { tile($0) } }
                        .frame(width: 184)
                }
            }
        case .grid(let rows) where rows.isEmpty:
            VStack(spacing: 8) {
                Text("Home is empty").font(.system(size: 14, weight: .semibold))
                PillButton(title: String(localized: "Choose tiles in Settings"), symbol: "gearshape") { model.openSettings?() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .grid(let rows):
            GeometryReader { box in
                let column = (box.size.width - 20) / 3
                let height = (box.size.height - 10 * CGFloat(rows.count - 1)) / CGFloat(rows.count)
                VStack(spacing: 10) {
                    ForEach(rows, id: \.self) { row in
                        HStack(spacing: 10) {
                            ForEach(row) { widget in
                                tile(widget).frame(width: widget == .playing ? column * 2 + 10 : row.contains(.playing) ? column : nil)
                            }
                        }
                        .frame(height: height)
                    }
                }
            }
        }
    }

    @ViewBuilder private func tile(_ widget: HomeWidget) -> some View {
        switch widget {
        case .playing: CompactPlayingCard()
        case .clock: ClockCard()
        case .status: StatusCard()
        case .system: SystemWidget()
        case .todo: TodoWidget()
        case .countdown: CountdownWidget()
        case .notes: NotesWidget()
        case .shelf: ShelfWidget()
        case .weather: WeatherWidget()
        case .markets: MarketsWidget()
        }
    }
}

/// A tile that opens a tab when you click its heading.
private struct WidgetCard<Content: View>: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var desk: DeskStore
    let title: String
    let tab: NotchTab
    var tool: DeskTool?
    @ViewBuilder var content: Content

    var body: some View {
        Card(padding: 11) {
            VStack(alignment: .leading, spacing: 5) {
                Button {
                    if let tool { desk.selected = tool }
                    model.tab = tab
                } label: {
                    HStack {
                        SectionLabel(title: title)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(title)")
                content
                Spacer(minLength: 0)
            }
        }
    }
}

private struct EmptyLine: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(2)
    }
}

private struct CompactPlayingCard: View {
    @EnvironmentObject var media: MediaController

    private var isPlaying: Bool { media.otherApp?.isPlaying ?? media.nowPlaying?.isPlaying ?? false }
    private var title: String {
        if let app = media.otherApp {
            return app.isPlaying ? String(localized: "Playing in \(app.name)") : String(localized: "Paused in \(app.name)")
        }
        return media.nowPlaying?.title ?? String(localized: "Nothing playing")
    }

    var body: some View {
        Card(padding: 11) {
            HStack(spacing: 11) {
                if media.otherApp != nil {
                    AppIconView(image: media.otherAppIcon, size: 52)
                } else {
                    ArtworkView(image: media.artwork, size: 52, corner: 10)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if media.otherApp == nil, let artist = media.nowPlaying?.artist, !artist.isEmpty {
                        Text(artist).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                // Another app gets a play button only when it's known to work, as on the full tile.
                HStack(spacing: 11) {
                    if media.otherApp == nil || media.otherAppCanPlayPause {
                        if media.otherApp == nil {
                            IconButton(symbol: "backward.fill", help: String(localized: "Previous track")) { media.send(.previous) }
                        }
                        IconButton(
                            symbol: isPlaying ? "pause.fill" : "play.fill", size: 13, diameter: 34, filled: true,
                            help: isPlaying ? String(localized: "Pause") : String(localized: "Play")
                        ) { media.send(.playPause) }
                        if media.otherApp == nil {
                            IconButton(symbol: "forward.fill", help: String(localized: "Next track")) { media.send(.next) }
                        }
                    }
                }
                .alwaysLeftToRight()
            }
            .frame(maxHeight: .infinity)
        }
    }
}

private struct SystemWidget: View {
    @EnvironmentObject var stats: SystemStats

    var body: some View {
        WidgetCard(title: String(localized: "System"), tab: .tools) {
            MeterRow(title: "CPU", value: String(localized: "\(Int((stats.cpu * 100).rounded()))%"), fraction: stats.cpu)
            MeterRow(
                title: String(localized: "Memory"), value: String(format: "%.0f / %.0f GB", stats.memoryUsedGB, stats.memoryTotalGB),
                fraction: stats.memoryFraction,
                tint: Theme.memory)
        }
    }
}

private struct TodoWidget: View {
    @EnvironmentObject var desk: DeskStore

    var body: some View {
        let open = desk.content.todos.filter { !$0.isDone }
        WidgetCard(title: String(localized: "To-do"), tab: .desk, tool: .todo) {
            if open.isEmpty { EmptyLine(text: String(localized: "Nothing left to do")) }
            ForEach(open.prefix(2)) { todo in
                Button {
                    guard let index = desk.content.todos.firstIndex(where: { $0.id == todo.id }) else { return }
                    desk.content.todos[index].isDone = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "circle").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondary)
                        Text(todo.text).font(.system(size: 11.5)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Marks it as done")
            }
            if open.count > 2 { EmptyLine(text: "\(open.count - 2) more") }
        }
    }
}

private struct CountdownWidget: View {
    @EnvironmentObject var desk: DeskStore

    var body: some View {
        WidgetCard(title: String(localized: "Countdown"), tab: .desk, tool: .countdown) {
            TimelineView(.everyMinute) { context in
                if let next = desk.content.countdowns.first(where: { $0.days(from: context.date) >= 0 }) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(DeskContent.Countdown.label(days: next.days(from: context.date)))
                            .font(.rounded(20)).foregroundStyle(Theme.accent).lineLimit(1).minimumScaleFactor(0.7)
                        Text(next.title).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                    }
                } else {
                    EmptyLine(text: String(localized: "No dates coming up"))
                }
            }
        }
    }
}

private struct NotesWidget: View {
    @EnvironmentObject var desk: DeskStore

    var body: some View {
        WidgetCard(title: String(localized: "Notes"), tab: .desk, tool: .notes) {
            if desk.content.notes.isEmpty {
                EmptyLine(text: String(localized: "No notes yet"))
            } else {
                Text(desk.content.notes).font(.system(size: 11)).lineLimit(3)
            }
        }
    }
}

private struct ShelfWidget: View {
    @EnvironmentObject var shelf: ShelfStore

    var body: some View {
        WidgetCard(title: String(localized: "Shelf"), tab: .shelf) {
            if shelf.items.isEmpty {
                EmptyLine(text: String(localized: "Drop files on the notch to keep them here"))
            } else {
                HStack(spacing: 6) {
                    ForEach(shelf.items.suffix(4), id: \.self) { url in
                        FileThumbnail(url: url, size: 34)
                            .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL) }
                            .onTapGesture(count: 2) { shelf.open(url) }
                            .accessibilityLabel(url.lastPathComponent)
                    }
                    if shelf.items.count > 4 { EmptyLine(text: "+\(shelf.items.count - 4)") }
                }
            }
        }
    }
}
