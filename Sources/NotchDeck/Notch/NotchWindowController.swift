import AppKit
import Combine
import SwiftUI

/// Owns the notch panel, keeps it glued to the camera housing, and decides when
/// the notch opens and closes (hover, drag-and-drop, hot key, clicks outside).
@MainActor
final class NotchWindowController {
    private let model: NotchModel
    private let pointer: PointerTracker
    private let panel: NotchPanel
    private let windowSize = CGSize(width: 800, height: 320)

    private var monitors: [Any] = []
    private var safetyTimer: Timer?
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var openedManually = false
    private var cancellables = Set<AnyCancellable>()
    private var screenObserver: NSObjectProtocol?

    private var hostID: CGDirectDisplayID?
    private var copies: [CGDirectDisplayID: (panel: NotchPanel, notch: DisplayNotch)] = [:]
    private let copyView: (CGSize) -> AnyView
    private var shake = ShakeDetector()
    /// Called with the pointer's place when a dragged file is shaken.
    var onShake: ((NSPoint) -> Void)?

    private var notchCenterX: CGFloat = 0
    private var screenTop: CGFloat = 0

    /// Drag-pasteboard change count at the last mouse-down. A different count while the button is
    /// still held means a drag session started after that press.
    private var dragBaseline = NSPasteboard(name: .drag).changeCount
    /// Drags that start inside the notch (a Shelf tile being dragged out) don't show the drop zones.
    private var dragStartedInsideNotch = false

    init<Content: View>(model: NotchModel, pointer: PointerTracker, rootView: Content, copyView: @escaping (CGSize) -> AnyView) {
        self.copyView = copyView
        self.model = model
        self.pointer = pointer
        self.panel = NotchPanel(size: windowSize)

        let host = NotchHostingView(rootView: AnyView(rootView.followsReadingDirection()))
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.frame = NSRect(origin: .zero, size: windowSize)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host

        positionWindow()
        // Before the panel first appears, so a hidden notch never flashes up in a recording.
        panel.isHiddenFromCapture = model.hidesFromScreenSharing
        panel.orderFrontRegardless()
        bind()
        installMonitors()
    }

    // MARK: - Open / close

    /// `takesKeys` gives the notch the keyboard, so ⌘1–⌘8 and Esc work. Only for deliberate keyboard use: hovering
    /// or opening a link must never take typing away from another app.
    func expand(tab: NotchTab? = nil, manual: Bool, takesKeys: Bool = false) {
        openWork?.cancel()
        openWork = nil
        closeWork?.cancel()
        closeWork = nil
        // A link can name a tab whose features are off.
        let tab = tab.flatMap { model.tabLayout.unavailable.contains($0) ? nil : $0 }
        if let tab { model.tab = tab }
        openedManually = manual
        model.prepareToOpen()
        if !model.isExpanded {
            // A hidden tab opened by a drop or a link isn't where the next hover should land.
            if tab == nil, model.tabLayout.hidden.contains(model.tab) { model.tab = .home }
            model.isExpanded = true
        }
        if takesKeys { takeKeyboard() }
    }

    func collapse() {
        openWork?.cancel()
        openWork = nil
        closeWork?.cancel()
        closeWork = nil
        openedManually = false
        model.isDropTargeted = false
        model.isEditingText = false
        returnKeyboard()
        if model.isExpanded { model.isExpanded = false }
    }

    private func takeKeyboard() {
        panel.acceptsKeys = true
        panel.makeKey()
    }

    /// Hands the keyboard back to the app that had it. A panel that stays on screen keeps the keyboard even when it
    /// no longer accepts keys, so it's taken off screen and put straight back, within one display update.
    private func returnKeyboard() {
        guard panel.acceptsKeys else { return }
        panel.acceptsKeys = false
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    private func perform(_ command: PanelCommand) -> Bool {
        guard model.isExpanded else { return false }
        switch command {
        case .tab(let number):
            guard let tab = model.tabLayout.tab(forShortcut: number, selected: model.tab) else { return false }
            model.isEditingText = false
            model.tab = tab
        case .close:
            // The first Esc leaves a text field, the second closes the notch.
            if model.isEditingText {
                model.isEditingText = false
            } else {
                model.isPinned = false
                collapse()
            }
        }
        return true
    }

    func toggle() {
        if model.isExpanded {
            model.isPinned = false
            collapse()
        } else {
            // The keyboard opens the notch on the display you're pointing at.
            if model.showsOnEveryDisplay, let id = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })?.displayID {
                hostID = id
                positionWindow()
            }
            expand(manual: true, takesKeys: true)
        }
    }

    // MARK: - Layout

    /// The display the working notch is on. With a notch on every display it moves to the one you point at; the
    /// others show a copy of the closed notch.
    private var hostScreen: NSScreen? {
        guard model.showsOnEveryDisplay, let hostID else { return NSScreen.notchHost }
        return NSScreen.screens.first { $0.displayID == hostID } ?? NSScreen.notchHost
    }

    func positionWindow() {
        guard let screen = hostScreen else { return }
        let notch = DisplayNotch(screen)
        notchCenterX = notch.centerX
        screenTop = notch.top
        model.hasPhysicalNotch = notch.hasHousing
        model.notchSize = notch.size
        panel.setFrame(notch.windowFrame(size: windowSize), display: true)
        updateCopies(host: screen)
    }

    private func updateCopies(host: NSScreen) {
        let others = model.showsOnEveryDisplay ? NSScreen.screens.filter { $0 != host && $0.displayID != nil } : []
        let wanted = Dictionary(others.map { ($0.displayID!, DisplayNotch($0)) }) { first, _ in first }
        for (id, copy) in copies where wanted[id] != copy.notch {
            copy.panel.orderOut(nil)
            copy.panel.contentView = nil
            copies[id] = nil
        }
        for (id, notch) in wanted where copies[id] == nil {
            let panel = NotchPanel(size: windowSize)
            let view = NotchHostingView(rootView: AnyView(copyView(notch.size).followsReadingDirection()))
            view.sizingOptions = []
            view.safeAreaRegions = []
            panel.contentView = view
            panel.setFrame(notch.windowFrame(size: windowSize), display: true)
            panel.isHiddenFromCapture = model.hidesFromScreenSharing
            panel.orderFrontRegardless()
            copies[id] = (panel, notch)
        }
    }

    /// Brings the working notch to the display whose copy is under the pointer.
    private func moveHost(to location: NSPoint) {
        guard model.showsOnEveryDisplay, !model.isExpanded else { return }
        for (id, copy) in copies
        where copy.notch.hoverZone(closed: model.collapsedSize(notch: copy.notch.size, showsPeek: true)).contains(location) {
            hostID = id
            positionWindow()
            return
        }
    }

    // MARK: - Mouse tracking

    private func bind() {
        panel.onCommand = { [weak self] command in
            MainActor.assumeIsolated { self?.perform(command) ?? false }
        }
        model.$isEditingText
            .removeDuplicates()
            .sink { [weak self] editing in
                MainActor.assumeIsolated { if editing { self?.takeKeyboard() } }
            }
            .store(in: &cancellables)
        model.$hidesFromScreenSharing
            .removeDuplicates()
            .sink { [weak self] hidden in
                MainActor.assumeIsolated {
                    self?.panel.isHiddenFromCapture = hidden
                    self?.copies.values.forEach { $0.panel.isHiddenFromCapture = hidden }
                }
            }
            .store(in: &cancellables)
        model.$showsOnEveryDisplay
            .removeDuplicates()
            .dropFirst()
            // `$` fires before the value changes.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.positionWindow() } }
            .store(in: &cancellables)
        model.$isExpanded
            .sink { [weak self] expanded in
                MainActor.assumeIsolated { self?.panel.ignoresMouseEvents = !expanded }
            }
            .store(in: &cancellables)

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.positionWindow() }
        }
    }

    private func installMonitors() {
        let moveMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]

        if let monitor = NSEvent.addGlobalMonitorForEvents(
            matching: moveMask,
            handler: { [weak self] _ in
                MainActor.assumeIsolated { self?.evaluateMouse() }
            })
        {
            monitors.append(monitor)
        }

        if let monitor = NSEvent.addLocalMonitorForEvents(
            matching: moveMask,
            handler: { [weak self] event in
                MainActor.assumeIsolated { self?.evaluateMouse() }
                return event
            })
        {
            monitors.append(monitor)
        }

        if let monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown],
            handler: { [weak self] event in
                MainActor.assumeIsolated {
                    if event.type == .leftMouseDown {
                        self?.resetDragBaseline(insideNotch: false)
                        self?.startDragWatch()
                    }
                    self?.handleGlobalClick()
                }
            })
        {
            monitors.append(monitor)
        }

        if let monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown],
            handler: { [weak self] event in
                MainActor.assumeIsolated {
                    // A file dragged out of a pocket or another NotchDeck window can still go to the notch.
                    self?.resetDragBaseline(insideNotch: event.window === self?.panel)
                    self?.startDragWatch()
                }
                return event
            })
        {
            monitors.append(monitor)
        }
    }

    /// Drag sessions from Finder don't always deliver events to monitors, so while a mouse button is
    /// held, poll the pointer as a fallback. The timer stops itself on release; when no button is down
    /// the event monitors alone drive the notch, so it costs nothing at idle.
    private func startDragWatch() {
        guard safetyTimer == nil else { return }
        // Often enough to see a shake; it runs only while the button is down.
        let timer = Timer(timeInterval: onShake == nil ? 0.12 : 0.03, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.evaluateMouse()
                if NSEvent.pressedMouseButtons == 0 {
                    self.safetyTimer?.invalidate()
                    self.safetyTimer = nil
                }
            }
        }
        timer.tolerance = onShake == nil ? 0.03 : 0.005
        RunLoop.main.add(timer, forMode: .common)
        safetyTimer = timer
    }

    private var hoverZone: NSRect {
        let size = model.collapsedSize
        return NSRect(
            x: notchCenterX - size.width / 2 - 2,
            y: screenTop - size.height - 3,
            width: size.width + 4,
            height: size.height + 6
        )
    }

    private var expandedZone: NSRect {
        let size = model.expandedSize
        return NSRect(
            x: notchCenterX - size.width / 2 - 14,
            y: screenTop - size.height - 16,
            width: size.width + 28,
            height: size.height + 20
        )
    }

    private func resetDragBaseline(insideNotch: Bool) {
        dragBaseline = NSPasteboard(name: .drag).changeCount
        dragStartedInsideNotch = insideNotch
    }

    /// True while files dragged from another app are being held (button down, fresh drag session).
    private func detectFileDrag() -> Bool {
        guard NSEvent.pressedMouseButtons & 0x1 != 0, !dragStartedInsideNotch else { return false }
        let dragPasteboard = NSPasteboard(name: .drag)
        guard dragPasteboard.changeCount != dragBaseline else { return false }
        return dragPasteboard.types?.contains(.fileURL) ?? false
    }

    private func evaluateMouse() {
        model.pointerMoved?()
        let location = NSEvent.mouseLocation
        let isDragging = detectFileDrag()
        if model.isFileDragActive != isDragging { model.isFileDragActive = isDragging }
        moveHost(to: location)

        if !isDragging {
            shake.reset()
        } else if !model.isExpanded, shake.update(x: location.x, at: ProcessInfo.processInfo.systemUptime) {
            onShake?(location)
        }

        // Feed the glass light: pointer position in panel coordinates (top-left origin).
        if model.isExpanded {
            let panelLeft = notchCenterX - model.expandedSize.width / 2
            pointer.update(CGPoint(x: location.x - panelLeft, y: screenTop - location.y))
        } else {
            pointer.update(nil)
        }

        if model.isExpanded {
            if expandedZone.contains(location) {
                closeWork?.cancel()
                closeWork = nil
                // Once the pointer arrives, a manually opened notch behaves like a hovered one.
                openedManually = false
            } else if !model.isPinned && !openedManually && !model.isEditingText {
                scheduleClose()
            }
        } else if hoverZone.contains(location) && (model.openOnHover || isDragging) {
            scheduleOpen(forDrag: isDragging)
        } else {
            openWork?.cancel()
            openWork = nil
        }
    }

    private func scheduleOpen(forDrag: Bool) {
        guard openWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.openWork = nil
                guard self.hoverZone.contains(NSEvent.mouseLocation) else { return }
                // A file drag keeps the current tab: the Shelf / AirDrop drop zones cover it.
                self.expand(manual: false)
            }
        }
        openWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (forDrag ? 0.05 : 0.14), execute: work)
    }

    private func scheduleClose() {
        guard closeWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.closeWork = nil
                guard self.model.isExpanded,
                    !self.model.isPinned,
                    !self.openedManually,
                    !self.model.isEditingText,
                    !self.expandedZone.contains(NSEvent.mouseLocation)
                else { return }
                self.collapse()
            }
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func handleGlobalClick() {
        let location = NSEvent.mouseLocation
        if model.isExpanded {
            if !model.isPinned && !expandedZone.contains(location) { collapse() }
        } else if !model.openOnHover && hoverZone.contains(location) {
            expand(manual: true)
        }
    }
}
