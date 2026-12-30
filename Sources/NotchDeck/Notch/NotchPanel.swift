import AppKit
import SwiftUI

/// A borderless, transparent panel that floats above the menu bar on every Space,
/// including full-screen apps. Hovering never takes typing focus: the panel can only become key while
/// `acceptsKeys` is on, which is when it's opened from the keyboard or a text field in it is clicked.
final class NotchPanel: NSPanel {
    init(size: CGSize) {
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        isFloatingPanel = true
        // Must come after `isFloatingPanel`, which resets the level to `.floating` (below the menu bar).
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
        animationBehavior = .none
    }

    /// Set by the window controller while the notch is meant to have the keyboard.
    var acceptsKeys = false
    var onCommand: ((PanelCommand) -> Bool)?

    /// Leaves the panel out of screen sharing, recordings and screenshots. It stays visible on this Mac.
    var isHiddenFromCapture: Bool {
        get { sharingType == .none }
        set { sharingType = newValue ? .none : .readOnly }
    }

    override var canBecomeKey: Bool { acceptsKeys }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let command = PanelCommand(event), onCommand?(command) == true { return }
        super.sendEvent(event)
    }

    /// NotchDeck has no menu bar of its own while another app is active, so the usual editing shortcuts are sent
    /// to the focused text field here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let command = PanelCommand(event), onCommand?(command) == true { return true }
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
            let action = Self.editingActions[event.charactersIgnoringModifiers ?? ""],
            NSApp.sendAction(action, to: nil, from: self)
        {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private static let editingActions: [String: Selector] = [
        "x": #selector(NSText.cut(_:)), "c": #selector(NSText.copy(_:)), "v": #selector(NSText.paste(_:)),
        "a": #selector(NSText.selectAll(_:)), "z": Selector(("undo:")),
    ]

    // Allow the window to sit over the menu bar / notch area.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// A key the open notch understands while it has the keyboard: ⌘1–⌘8 for tabs, Esc to close.
enum PanelCommand: Equatable {
    case tab(Int), close

    init?(characters: String?, keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        let held = modifiers.intersection([.command, .shift, .option, .control])
        if keyCode == 53, held.isEmpty {
            self = .close
        } else if held == .command, let characters, let number = Int(characters), (1...NotchTab.allCases.count).contains(number) {
            self = .tab(number)
        } else {
            return nil
        }
    }

    init?(_ event: NSEvent) {
        self.init(characters: event.charactersIgnoringModifiers, keyCode: event.keyCode, modifiers: event.modifierFlags)
    }
}

/// Hosting view that reacts to the very first click even though the panel usually isn't key.
final class NotchHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
