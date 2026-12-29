import Foundation

/// A tile on Home, when you choose your own.
enum HomeWidget: String, CaseIterable, Identifiable {
    case playing, clock, status, system, todo, countdown, notes, shelf, weather, markets

    var id: String { rawValue }

    var title: String {
        switch self {
        case .playing: String(localized: "Now playing")
        case .clock: String(localized: "Clock and next event")
        case .status: String(localized: "Battery and timer")
        case .system: String(localized: "System")
        case .todo: String(localized: "To-do")
        case .countdown: String(localized: "Countdown")
        case .notes: String(localized: "Notes")
        case .shelf: String(localized: "Shelf")
        case .weather: String(localized: "Weather")
        case .markets: String(localized: "Markets")
        }
    }

    var symbol: String {
        switch self {
        case .playing: "music.note"
        case .clock: "clock"
        case .status: "battery.75percent"
        case .system: "gauge.with.dots.needle.33percent"
        case .todo: "checklist"
        case .countdown: "calendar"
        case .notes: "note.text"
        case .shelf: "tray.full"
        case .weather: "cloud.sun"
        case .markets: "chart.line.uptrend.xyaxis"
        }
    }

    /// The Desk tool this shows, which has to be on first.
    var tool: DeskTool? {
        switch self {
        case .todo: .todo
        case .countdown: .countdown
        case .notes: .notes
        default: nil
        }
    }
}

/// Works out where Home's tiles go. There's room for three columns and two rows.
enum HomeLayout: Equatable {
    /// Now playing at full size, with up to two tiles beside it.
    case large(beside: [HomeWidget])
    /// Rows of tiles. Now playing, if it's there, is a small one, two columns wide.
    case grid([[HomeWidget]])

    static let standard: [HomeWidget] = [.playing, .clock, .status]
    private static let columns = 3

    /// How many tiles fit. The rest wait until there's room.
    static func limit(withPlaying: Bool) -> Int { withPlaying ? 5 : 6 }

    static func make(_ widgets: [HomeWidget]) -> HomeLayout {
        var seen: Set<HomeWidget> = []
        let widgets = widgets.filter { seen.insert($0).inserted }
        let others = Array(
            widgets.filter { $0 != .playing }.prefix(limit(withPlaying: widgets.contains(.playing)) - (widgets.contains(.playing) ? 1 : 0)))
        if widgets.contains(.playing) {
            guard others.count > 2 else { return .large(beside: others) }
            return .grid([[.playing, others[0]], Array(others.dropFirst())])
        }
        guard others.count > columns else { return .grid(others.isEmpty ? [] : [others]) }
        // Four go two and two, rather than three and a wide one.
        let first = others.count == 4 ? 2 : columns
        return .grid([Array(others.prefix(first)), Array(others.dropFirst(first))])
    }
}

@MainActor
final class HomeStore: ObservableObject {
    /// Off shows the Home everyone starts with.
    @Published var isCustom: Bool { didSet { defaults.set(isCustom, forKey: "customHome") } }
    /// Every tile in order; `shown` says which are on.
    @Published private(set) var order: [HomeWidget] { didSet { defaults.set(order.map(\.rawValue), forKey: "homeOrder") } }
    @Published private(set) var shown: Set<HomeWidget> { didSet { defaults.set(shown.map(\.rawValue).sorted(), forKey: "homeWidgets") } }

    /// Tiles whose feature is off, so there's nothing to show in them.
    @Published var unavailable: Set<HomeWidget> = []

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isCustom = defaults.bool(forKey: "customHome")
        var seen: Set<HomeWidget> = []
        let saved = (defaults.stringArray(forKey: "homeOrder") ?? []).compactMap(HomeWidget.init(rawValue:))
        order = (saved + HomeWidget.allCases).filter { seen.insert($0).inserted }
        shown = Set(defaults.stringArray(forKey: "homeWidgets")?.compactMap(HomeWidget.init(rawValue:)) ?? HomeLayout.standard)
    }

    /// The tiles to draw.
    var widgets: [HomeWidget] {
        guard isCustom else { return HomeLayout.standard }
        return order.filter { shown.contains($0) && !unavailable.contains($0) }
    }

    var isFull: Bool {
        let widgets = widgets
        return widgets.count >= HomeLayout.limit(withPlaying: widgets.contains(.playing))
    }

    func set(_ widget: HomeWidget, shown isShown: Bool) {
        if isShown { shown.insert(widget) } else { shown.remove(widget) }
    }

    /// Puts a tile on Home when its feature is turned on, if there's room.
    func add(_ widget: HomeWidget) {
        guard !widgets.contains(widget), !isFull else { return }
        isCustom = true
        shown.insert(widget)
    }

    static func unavailable(tools: Set<DeskTool>, weather: Bool, markets: Bool) -> Set<HomeWidget> {
        var result = Set(HomeWidget.allCases.filter { widget in widget.tool.map { !tools.contains($0) } ?? false })
        if !weather { result.insert(.weather) }
        if !markets { result.insert(.markets) }
        return result
    }

    func canMove(_ widget: HomeWidget, by offset: Int) -> Bool {
        order.firstIndex(of: widget).map { order.indices.contains($0 + offset) } ?? false
    }

    func move(_ widget: HomeWidget, by offset: Int) {
        guard canMove(widget, by: offset), let index = order.firstIndex(of: widget) else { return }
        order.swapAt(index, index + offset)
    }
}
