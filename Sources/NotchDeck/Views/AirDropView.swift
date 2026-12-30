import SwiftUI

struct AirDropView: View {
    @EnvironmentObject var airdrop: AirDropService
    @EnvironmentObject var shelf: ShelfStore
    @State private var isTargeted = false

    var body: some View {
        HStack(spacing: 12) {
            dropZone.frame(width: 290)

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(title: String(localized: "Quick send")).frame(height: 14)

                QuickSendRow(
                    symbol: "tray.full.fill",
                    title: String(localized: "Shelf items"),
                    subtitle: shelf.items.isEmpty ? String(localized: "Shelf is empty") : Plural.files(shelf.items.count),
                    buttonTitle: String(localized: "Send"),
                    isPrimary: true,
                    isEnabled: !shelf.items.isEmpty
                ) { airdrop.send(files: shelf.items) }

                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let kind = ClipboardKind.current
                    QuickSendRow(
                        symbol: kind.symbol,
                        title: kind.title,
                        subtitle: kind.subtitle,
                        buttonTitle: String(localized: "Send"),
                        isPrimary: true,
                        isEnabled: kind != .empty
                    ) { airdrop.sendClipboard() }
                }

                QuickSendRow(
                    symbol: "folder.fill",
                    title: String(localized: "Choose files…"),
                    subtitle: String(localized: "Pick anything from Finder"),
                    buttonTitle: String(localized: "Browse"),
                    isPrimary: false,
                    isEnabled: true
                ) { airdrop.chooseFiles() }

                Spacer(minLength: 0)

                HStack(spacing: 6) {
                    LastSendStatus(record: airdrop.lastRecord)
                    Spacer(minLength: 4)
                    PillButton(title: String(localized: "Receive: open AirDrop"), symbol: "arrow.down.to.line") {
                        airdrop.openAirDropWindow()
                    }
                }
                .frame(height: 24)
            }
        }
    }

    private var dropZone: some View {
        VStack(spacing: 8) {
            Image(systemName: "dot.radiowaves.up.forward")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(isTargeted ? Color.white : Theme.airdropLight)
                .frame(width: 64, height: 64)
                .background(Circle().fill(isTargeted ? Theme.airdrop : Theme.airdrop.opacity(0.2)))
            Text("Drop files to AirDrop").font(.system(size: 14, weight: .semibold))
            Text("Your Mac then asks which nearby device to send them to.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.airdrop.opacity(isTargeted ? 0.18 : 0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    Theme.airdrop.opacity(isTargeted ? 1 : 0.75),
                    style: isTargeted ? StrokeStyle(lineWidth: 2) : StrokeStyle(lineWidth: 1.5, dash: [6, 5])
                )
        )
        .animation(.easeOut(duration: 0.15), value: isTargeted)
        .fileDropTarget(isTargeted: $isTargeted) { providers in
            FileDrop.loadURLs(from: providers) { airdrop.send(files: $0) }
            return true
        }
        .accessibilityLabel("Drop files to send with AirDrop")
    }
}

struct QuickSendRow: View {
    let symbol: String
    let title: String
    let subtitle: String
    let buttonTitle: String
    let isPrimary: Bool
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.white.opacity(0.1)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 10)).foregroundStyle(Theme.tertiary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(action: action) {
                Text(buttonTitle)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(isPrimary ? Theme.airdrop : Color.white.opacity(0.1)))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1 : 0.4)
            .accessibilityLabel("\(buttonTitle) \(title)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(height: 42)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.rim(), lineWidth: 1))
    }
}

struct LastSendStatus: View {
    let record: AirDropRecord?

    var body: some View {
        HStack(spacing: 6) {
            if let record {
                icon(for: record.outcome)
                TimelineView(.everyMinute) { context in
                    Text("Last: \("\(record.summary) · \(label(for: record.outcome))\(age(record.date, now: context.date))")")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
            } else {
                Text("Nothing sent yet")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.tertiary)
            }
        }
    }

    @ViewBuilder private func icon(for outcome: AirDropRecord.Outcome) -> some View {
        switch outcome {
        case .sending:
            ProgressView().controlSize(.mini)
        case .sent:
            badge("checkmark", Theme.success)
        case .cancelled:
            badge("xmark", Color.white.opacity(0.35))
        case .failed:
            badge("exclamationmark", Color(red: 1, green: 0.271, blue: 0.227))
        }
    }

    private func badge(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 7, weight: .heavy))
            .foregroundStyle(.black)
            .frame(width: 14, height: 14)
            .background(Circle().fill(color))
    }

    private func label(for outcome: AirDropRecord.Outcome) -> String {
        switch outcome {
        case .sending: String(localized: "sending")
        case .sent: String(localized: "sent")
        case .cancelled: String(localized: "cancelled")
        case .failed: String(localized: "didn't send")
        }
    }

    private func age(_ date: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return " · " + formatter.localizedString(for: date, relativeTo: now)
    }
}

/// Shown in place of the current tab while files are dragged over the open notch.
struct DropChoiceView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var apps: AppsController
    @EnvironmentObject var airdrop: AirDropService

    var body: some View {
        HStack(spacing: 10) {
            if model.tab == .apps {
                DropChoiceCard(
                    symbol: "pin.fill", title: String(localized: "Pin to Apps"), subtitle: String(localized: "Drop apps to add launchers"),
                    tint: Theme.accent
                ) {
                    urls in
                    apps.pin(urls)
                }
            }
            DropChoiceCard(
                symbol: "tray.full.fill", title: String(localized: "Shelf"), subtitle: String(localized: "Keep the files here for later"),
                tint: Theme.accent
            ) {
                urls in
                shelf.add(urls)
                model.tab = .shelf
            }
            DropChoiceCard(
                symbol: "dot.radiowaves.up.forward", title: "AirDrop", subtitle: String(localized: "Send to a nearby iPhone, iPad or Mac"),
                tint: Theme.airdrop
            ) { urls in
                airdrop.send(files: urls)
            }
        }
    }
}

struct DropChoiceCard: View {
    let symbol: String
    let title: String
    let subtitle: String
    let tint: Color
    let onDrop: @MainActor ([URL]) -> Void

    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(isTargeted ? Color.white : tint)
                .frame(width: 52, height: 52)
                .background(Circle().fill(isTargeted ? tint : tint.opacity(0.14)))
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(isTargeted ? Color.white.opacity(0.8) : Theme.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(height: 30, alignment: .top)  // same block height in 2- and 3-zone layouts
        }
        .padding(.top, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(tint.opacity(isTargeted ? 0.18 : 0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    tint.opacity(isTargeted ? 1 : 0.6),
                    style: isTargeted ? StrokeStyle(lineWidth: 2) : StrokeStyle(lineWidth: 1.5, dash: [6, 5])
                )
        )
        .shadow(color: tint.opacity(isTargeted ? 0.35 : 0), radius: 8)
        .scaleEffect(isTargeted ? 1.015 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isTargeted)
        .fileDropTarget(isTargeted: $isTargeted) { providers in
            FileDrop.loadURLs(from: providers, completion: onDrop)
            return true
        }
        .accessibilityLabel("Drop files: \(title)")
    }
}
