import Foundation

/// Which tabs show in the open notch, and in what order. Home always comes first and can't be hidden.
struct TabLayout: Equatable {
    private(set) var order: [NotchTab]
    private(set) var hidden: Set<NotchTab>
    /// Tabs whose features are all off. They keep their place in the order but aren't offered anywhere.
    var unavailable: Set<NotchTab> = []

    static let standard = TabLayout(order: NotchTab.allCases, hidden: [])

    /// Repairs whatever was saved: unknown and repeated tabs are dropped, and tabs added by an update go at the end.
    init(order: [NotchTab], hidden: Set<NotchTab>) {
        var seen: Set<NotchTab> = [.home]
        var result: [NotchTab] = [.home]
        for tab in order + NotchTab.allCases where seen.insert(tab).inserted { result.append(tab) }
        self.order = result
        self.hidden = hidden.subtracting([.home])
    }

    init(savedOrder: [String], savedHidden: [String]) {
        self.init(
            order: savedOrder.compactMap(NotchTab.init(rawValue:)),
            hidden: Set(savedHidden.compactMap(NotchTab.init(rawValue:))))
    }

    var available: [NotchTab] { order.filter { !unavailable.contains($0) } }
    var visible: [NotchTab] { available.filter { !hidden.contains($0) } }

    /// The header's tabs. A hidden tab opened by a drop or a link shows until you leave it, so it's clear where you are.
    func shown(selected: NotchTab) -> [NotchTab] {
        available.filter { !hidden.contains($0) || $0 == selected }
    }

    /// The tab for ⌘1, ⌘2 and so on, counting the tabs on screen.
    func tab(forShortcut number: Int, selected: NotchTab) -> NotchTab? {
        let tabs = shown(selected: selected)
        return tabs.indices.contains(number - 1) ? tabs[number - 1] : nil
    }

    mutating func setVisible(_ visible: Bool, _ tab: NotchTab) {
        guard tab != .home else { return }
        if visible { hidden.remove(tab) } else { hidden.insert(tab) }
    }

    func canMove(_ tab: NotchTab, by offset: Int) -> Bool {
        guard tab != .home, let index = available.firstIndex(of: tab) else { return false }
        return (1..<available.count).contains(index + offset)
    }

    mutating func move(_ tab: NotchTab, by offset: Int) {
        guard offset != 0, canMove(tab, by: offset), let index = available.firstIndex(of: tab) else { return }
        let neighbour = available[index + offset]
        order.removeAll { $0 == tab }
        guard let place = order.firstIndex(of: neighbour) else { return }
        order.insert(tab, at: offset > 0 ? place + 1 : place)
    }

    /// Every tab back in its first order, without bringing back tabs whose features are off.
    mutating func reset() {
        order = Self.standard.order
        hidden = []
    }

    var isStandard: Bool { order == Self.standard.order && hidden.isEmpty }
}
