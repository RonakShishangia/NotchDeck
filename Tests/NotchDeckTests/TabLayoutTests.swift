import AppKit
import Testing

@testable import NotchDeck

@Suite("Tab layout")
struct TabLayoutTests {
    @Test func everyTabShowsByDefault() {
        #expect(TabLayout(savedOrder: [], savedHidden: []) == .standard)
        #expect(TabLayout.standard.visible == NotchTab.allCases)
    }

    @Test func homeStaysFirstAndVisible() {
        var layout = TabLayout(savedOrder: ["tools", "home"], savedHidden: ["home"])
        #expect(layout.visible.first == .home)
        #expect(layout.order[1] == .tools)
        layout.setVisible(false, .home)
        layout.move(.tools, by: -1)
        #expect(layout.visible.prefix(2) == [.home, .tools])
    }

    @Test func damagedSettingsAreRepaired() {
        let layout = TabLayout(savedOrder: ["tools", "nonsense", "tools"], savedHidden: ["nonsense", "apps"])
        #expect(layout.order.count == NotchTab.allCases.count)
        #expect(Set(layout.order) == Set(NotchTab.allCases))
        #expect(layout.hidden == [.apps])
    }

    @Test func movingStaysInBounds() {
        var layout = TabLayout.standard
        layout.move(.desk, by: 1)
        #expect(layout == .standard)
        layout.move(.desk, by: -1)
        #expect(layout.order.suffix(2) == [.desk, .tools])
    }

    @Test func shortcutsCountTheTabsOnScreen() {
        var layout = TabLayout.standard
        layout.unavailable = [.desk]
        layout.setVisible(false, .apps)
        #expect(layout.tab(forShortcut: 1, selected: .home) == .home)
        #expect(layout.tab(forShortcut: 2, selected: .home) == .camera)
        #expect(layout.tab(forShortcut: 7, selected: .home) == nil)
        #expect(layout.tab(forShortcut: 0, selected: .home) == nil)
        #expect(layout.tab(forShortcut: 2, selected: .apps) == .apps, "a hidden tab that's open is on screen")
    }

    @Test func keysMapToCommands() {
        #expect(PanelCommand(characters: "3", keyCode: 20, modifiers: .command) == .tab(3))
        #expect(PanelCommand(characters: "3", keyCode: 20, modifiers: [.command, .numericPad, .capsLock]) == .tab(3))
        #expect(PanelCommand(characters: "3", keyCode: 20, modifiers: []) == nil)
        #expect(PanelCommand(characters: "3", keyCode: 20, modifiers: [.command, .shift]) == nil)
        #expect(PanelCommand(characters: "8", keyCode: 28, modifiers: .command) == .tab(8))
        #expect(PanelCommand(characters: "\u{1B}", keyCode: 53, modifiers: []) == .close)
    }
}
