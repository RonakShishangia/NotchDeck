import AppKit
import SwiftUI

/// Small floating windows that hold files while you find where they go. Shaking a dragged file opens one.
/// Like the Shelf they keep references, never copies, and they're gone when closed.
@MainActor
final class PocketController: ObservableObject {
    static let limit = 5

    @Published var isEnabled: Bool = UserDefaults.standard.bool(forKey: "filePockets") {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "filePockets")
            if !isEnabled { closeAll() }
        }
    }

    var onShelf: (([URL]) -> Void)?
    var onAirDrop: (([URL]) -> Void)?
    var isHiddenFromCapture = false {
        didSet { panels.values.forEach { $0.sharingType = isHiddenFromCapture ? .none : .readOnly } }
    }

    private(set) var panels: [UUID: NSPanel] = [:]
    private static let size = CGSize(width: 212, height: 158)

    /// Opens a pocket just below the pointer, so the file being dragged can be dropped straight in.
    func open(at point: NSPoint) {
        guard isEnabled, panels.count < Self.limit else { return }
        let id = UUID()
        let pocket = Pocket()
        let panel = NSPanel(
            contentRect: Self.frame(near: point), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.sharingType = isHiddenFromCapture ? .none : .readOnly
        panel.contentView = NSHostingView(
            rootView: PocketView(
                pocket: pocket, onClose: { [weak self] in self?.close(id) },
                onShelf: { [weak self] in
                    self?.onShelf?(pocket.items)
                    self?.close(id)
                },
                onAirDrop: { [weak self] in self?.onAirDrop?(pocket.items) }
            ).followsReadingDirection())
        panels[id] = panel
        panel.orderFrontRegardless()
    }

    static func frame(near point: NSPoint) -> NSRect {
        var frame = NSRect(x: point.x - size.width / 2, y: point.y - size.height - 24, width: size.width, height: size.height)
        // Kept on the display the pointer is on.
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame {
            frame.origin.x = min(max(frame.minX, screen.minX + 8), screen.maxX - size.width - 8)
            frame.origin.y = min(max(frame.minY, screen.minY + 8), screen.maxY - size.height - 8)
        }
        return frame
    }

    func close(_ id: UUID) {
        guard let panel = panels.removeValue(forKey: id) else { return }
        panel.orderOut(nil)
        panel.contentView = nil
    }

    func closeAll() { panels.keys.forEach(close) }
}

@MainActor
final class Pocket: ObservableObject {
    @Published private(set) var items: [URL] = []

    func add(_ urls: [URL]) {
        for url in urls.map(\.standardizedFileURL) where url.isFileURL && !items.contains(url) { items.append(url) }
    }

    func remove(_ url: URL) { items.removeAll { $0 == url } }
}

struct PocketView: View {
    @ObservedObject var pocket: Pocket
    let onClose: () -> Void
    let onShelf: () -> Void
    let onAirDrop: () -> Void
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                IconButton(symbol: "xmark", size: 8, diameter: 20, help: String(localized: "Close pocket"), action: onClose)
                Spacer(minLength: 0)
                Text(pocket.items.isEmpty ? String(localized: "Pocket") : Plural.items(pocket.items.count))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                Spacer(minLength: 0)
                Color.clear.frame(width: 20, height: 20)
            }
            if pocket.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.accent)
                    Text("Drop it here for now").font(.system(size: 11.5, weight: .medium))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                AdaptiveScroll(axis: .horizontal) {
                    HStack(spacing: 6) {
                        ForEach(pocket.items, id: \.self) { url in
                            VStack(spacing: 4) {
                                FileThumbnail(url: url, size: 44)
                                Text(url.lastPathComponent).font(.system(size: 9.5)).lineLimit(1).truncationMode(.middle)
                            }
                            .frame(width: 62, height: 66)
                            .contentShape(Rectangle())
                            .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL) }
                            .contextMenu {
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                                Button("Remove from pocket") { pocket.remove(url) }
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                HStack(spacing: 6) {
                    PillButton(title: String(localized: "To Shelf"), symbol: "tray.full.fill", action: onShelf)
                    PillButton(title: "AirDrop", symbol: "dot.radiowaves.up.forward", action: onAirDrop)
                }
            }
        }
        .padding(10)
        .frame(width: 212, height: 158)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(white: 0.1)))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(isTargeted ? Theme.accent : Color.white.opacity(0.16), lineWidth: isTargeted ? 2 : 1)
        )
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .fileDropTarget(isTargeted: $isTargeted) { providers in
            FileDrop.loadURLs(from: providers) { pocket.add($0) }
            return true
        }
    }
}
