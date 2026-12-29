import SwiftUI

struct ClipboardView: View {
    @EnvironmentObject var clipboard: ClipboardStore
    @EnvironmentObject var model: NotchModel
    @State private var copiedID: UUID?
    @State private var query = ""
    @State private var isSearching = false

    private var results: [ClipItem] {
        isSearching ? clipboard.items.filter { $0.matches(query) } : clipboard.items
    }

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        if !clipboard.isEnabled {
            // Pins are useful on their own, so they stay even with the history off.
            VStack(alignment: .leading, spacing: 8) {
                if !clipboard.pins.isEmpty { PinnedRow(copiedID: $copiedID) }
                enablePrompt
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if !clipboard.pins.isEmpty { PinnedRow(copiedID: $copiedID) }
                HStack(spacing: 6) {
                    if isSearching {
                        ClipSearchField(query: $query) { endSearch() }
                    } else {
                        SectionLabel(title: String(localized: "Clipboard history"))
                        Label("Passwords are never saved", systemImage: "lock.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.tertiary)
                            .labelStyle(.titleAndIcon)
                            .lineLimit(1)
                    }
                    Spacer()
                    if !isSearching && !clipboard.items.isEmpty {
                        PillButton(title: String(localized: "Search"), symbol: "magnifyingglass") {
                            isSearching = true
                            model.isEditingText = true
                        }
                    }
                    PillButton(
                        title: clipboard.isPaused ? String(localized: "Resume") : String(localized: "Pause"),
                        symbol: clipboard.isPaused ? "play.fill" : "pause.fill"
                    ) {
                        clipboard.isPaused.toggle()
                    }
                    PillButton(title: String(localized: "Clear"), symbol: "trash") { clipboard.clear() }
                }
                .frame(height: 22)

                if clipboard.items.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "doc.on.clipboard").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.secondary)
                        Text(emptyMessage)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.secondary)
                        if !clipboard.isPaused && !(clipboard.wasCleared && !clipboard.pins.isEmpty) {
                            // Screenshots are saved as files by default, so they never reach the clipboard.
                            Text("To copy a screenshot instead of saving it, press ⌃⇧⌘4.")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.tertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if results.isEmpty {
                    Text("Nothing in the last \(ClipboardStore.limit) copies matches.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    AdaptiveScroll(axis: .vertical) {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(results) { item in
                                HistoryCard(item: item, copiedID: $copiedID)
                            }
                        }
                    }
                }
            }
            // Esc, or closing the notch, ends the search.
            .onChange(of: model.isEditingText) { _, editing in if !editing { endSearch() } }
        }
    }

    private func endSearch() {
        isSearching = false
        query = ""
        if model.isEditingText { model.isEditingText = false }
    }

    private var emptyMessage: String {
        if clipboard.isPaused { return String(localized: "Paused — new copies aren't recorded.") }
        if clipboard.wasCleared && !clipboard.pins.isEmpty { return String(localized: "Cleared. Your pins are still here.") }
        return String(localized: "Copy text or an image and it shows up here.")
    }

    private var enablePrompt: some View {
        HStack(spacing: 16) {
            Image(systemName: "doc.on.clipboard.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 72, height: 72)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
            VStack(alignment: .leading, spacing: 6) {
                Text("Clipboard history").font(.system(size: 16, weight: .semibold))
                Text(
                    "Keeps the last 30 things you copy, including up to 10 images, in memory only. Items marked as passwords by your password manager are skipped. macOS may ask you to allow NotchDeck to paste from other apps."
                )
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button {
                        clipboard.isEnabled = true
                    } label: {
                        Text("Turn on clipboard history")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Theme.accent))
                    }
                    .buttonStyle(PressableStyle())
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }
}

/// Search in the clipboard history. Showing it gives the notch the keyboard, until it's closed.
private struct ClipSearchField: View {
    @Binding var query: String
    let onClose: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.tertiary)
            TextField("Search copies", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .focused($isFocused)
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
            }
            .buttonStyle(.plain)
            .notchTooltip(String(localized: "Close search (Esc)"))
            .accessibilityLabel("Close search")
        }
        .padding(.horizontal, 8)
        .frame(width: 240, height: 22)
        .background(Capsule().fill(Color.white.opacity(0.1)))
        .overlay(Capsule().strokeBorder(Theme.accent.opacity(isFocused ? 0.7 : 0), lineWidth: 1))
        .onAppear { isFocused = true }
    }
}

/// "Pinned" and one row of chips, newest pin first, scrolling sideways when there are more than fit.
private struct PinnedRow: View {
    @EnvironmentObject var clipboard: ClipboardStore
    @Binding var copiedID: UUID?

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                SectionLabel(title: String(localized: "Pinned"))
                Text("\(clipboard.pins.count) of \(ClipboardStore.pinLimit)")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.tertiary)
                    .monospacedDigit()
            }
            .fixedSize()
            AdaptiveScroll(axis: .horizontal) {
                HStack(spacing: 6) {
                    ForEach(clipboard.pins) { pin in
                        PinChip(pin: pin, copied: copiedID == pin.id) {
                            clipboard.copyPin(pin)
                            copiedID = pin.id
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                                if copiedID == pin.id { copiedID = nil }
                            }
                        }
                        .contextMenu {
                            Button("Copy") { clipboard.copyPin(pin) }
                            Button("Unpin") { clipboard.unpin(pin) }
                        }
                    }
                }
            }
        }
        .frame(height: 30)
    }
}

private struct PinChip: View {
    let pin: ClipItem
    let copied: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: copied ? "checkmark" : "pin.fill")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Theme.accent)
                if case .image(let image) = pin.content {
                    Image(decorative: image.thumbnail, scale: 2)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 26, height: 18)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    Text("Image").font(.system(size: 11)).lineLimit(1)
                } else {
                    Text(pin.preview).font(.system(size: 11)).lineLimit(1)
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .frame(maxWidth: 170, minHeight: 28, maxHeight: 28)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent.opacity(copied ? 0.22 : 0.12)))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.accent.opacity(copied ? 0.9 : 0.4), lineWidth: 1)
            )
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(PressableStyle())
        .notchTooltip(copied ? String(localized: "Copied") : String(localized: "Click to copy"))
    }
}

/// A history card with a pin button that appears on hover, and stays filled while the clip is pinned.
private struct HistoryCard: View {
    @EnvironmentObject var clipboard: ClipboardStore
    let item: ClipItem
    @Binding var copiedID: UUID?
    @State private var isHovering = false

    private var isPinned: Bool { clipboard.isPinned(item) }

    var body: some View {
        ClipCard(item: item, copied: copiedID == item.id) {
            clipboard.copy(item)
            copiedID = clipboard.items.first?.id
            let id = copiedID
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                if copiedID == id { copiedID = nil }
            }
        }
        .overlay(alignment: .topTrailing) {
            if isHovering || isPinned { pinButton.padding(6) }
        }
        .onHover { isHovering = $0 }
        .contextMenu {
            Button("Copy") { clipboard.copy(item) }
            if isPinned {
                Button("Unpin") { clipboard.unpin(item) }
            } else {
                Button(clipboard.isPinnedFull ? "Pin (Pinned is full)" : "Pin") { clipboard.pin(item) }
                    .disabled(!clipboard.canPin(item))
            }
            Divider()
            Button("Remove") { clipboard.remove(item) }
        }
    }

    private var pinButton: some View {
        Button {
            if isPinned { clipboard.unpin(item) } else { clipboard.pin(item) }
        } label: {
            Image(systemName: isPinned ? "pin.fill" : "pin")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(isPinned ? Color.black : Color.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(isPinned ? Theme.accent : Color.white.opacity(0.16)))
        }
        .buttonStyle(PressableStyle())
        .disabled(!isPinned && !clipboard.canPin(item))
        .opacity(!isPinned && !clipboard.canPin(item) ? 0.4 : 1)
        .notchTooltip(helpText)
        .accessibilityLabel(isPinned ? "Unpin" : "Pin")
    }

    private var helpText: String {
        if isPinned { return String(localized: "Unpin") }
        if clipboard.isPinnedFull { return String(localized: "Pinned is full (\(ClipboardStore.pinLimit)). Unpin one to pin this.") }
        if !clipboard.canPin(item) { return String(localized: "This image is too large to pin.") }
        return String(localized: "Pin")
    }
}

struct ClipCard: View {
    let item: ClipItem
    let copied: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if case .image(let image) = item.content {
                    Image(decorative: image.thumbnail, scale: 2)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 46, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Theme.cardStroke, lineWidth: 1)
                        )
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.preview)
                        .font(.system(size: 11.5))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack {
                        TimelineView(.everyMinute) { context in
                            Text(Self.age(of: item.date, now: context.date))
                                .font(.system(size: 9.5))
                                .foregroundStyle(Theme.tertiary)
                        }
                        Spacer()
                        if copied {
                            Label("Copied", systemImage: "checkmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(Theme.accent)
                                .labelStyle(.titleAndIcon)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(copied ? Theme.accent.opacity(0.1) : Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(copied ? Theme.accent : Theme.cardStroke, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .notchTooltip(String(localized: "Click to copy"))
    }

    static func age(of date: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return String(localized: "just now") }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: now)
    }
}
