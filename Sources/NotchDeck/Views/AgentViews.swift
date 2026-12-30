import SwiftUI

/// A coding agent's permission request, shown instead of the tab while it waits. The whole request has to be on
/// screen, or scrolled through, before Allow works.
struct ApprovalCard: View {
    @EnvironmentObject var agents: AgentController
    let request: AgentController.Pending
    let count: Int
    @State private var hasReachedEnd = false
    @State private var isSettled = false

    /// Allow can't be hit by a click that was meant for whatever was there a moment ago.
    private static let settling: TimeInterval = 0.7

    private var canAllow: Bool { hasReachedEnd && isSettled }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Theme.agent))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Claude wants to: \(request.text.title)")
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                        Text(request.project)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if count > 1 {
                        Text("1 of \(count)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.secondary)
                    }
                }
                details
                HStack(spacing: 8) {
                    PillButton(title: String(localized: "Answer in terminal")) { agents.answer(request, .none) }
                    Spacer()
                    if !hasReachedEnd {
                        Text("Scroll to the end to allow")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.secondary)
                    }
                    PillButton(title: String(localized: "Deny"), symbol: "xmark") { agents.answer(request, .deny) }
                    Chip(title: String(localized: "Allow once"), selected: true) {
                        if canAllow { agents.answer(request, .allow) }
                    }
                    .disabled(!canAllow)
                    .opacity(canAllow ? 1 : 0.4)
                }
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(Self.settling))
            isSettled = true
        }
    }

    private var details: some View {
        GeometryReader { viewport in
            AdaptiveScroll(axis: .vertical) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(request.text.lines.enumerated()), id: \.offset) { _, line in
                        Text(line.isEmpty ? " " : line)
                            .font(.system(size: 11, design: .monospaced))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(8)
                .alwaysLeftToRight()
                .background {
                    // Where the end of the text is, measured rather than assumed, so Allow can't unlock early.
                    GeometryReader { content in
                        Color.clear.preference(key: RequestEndKey.self, value: content.frame(in: .named(Self.space)).maxY)
                    }
                }
            }
            .coordinateSpace(.named(Self.space))
            .onPreferenceChange(RequestEndKey.self) { end in
                if let end, end <= viewport.size.height + 4 { hasReachedEnd = true }
            }
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.45)))
    }

    private static let space = "request"
}

private struct RequestEndKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil

    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}

/// One line on Home while an agent works or waits.
struct AgentRow: View {
    @EnvironmentObject var agents: AgentController
    let session: AgentBoard.Session

    var body: some View {
        Button {
            if let host = session.host { agents.open(host) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: session.phase.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.agent)
                Text(session.phase == .waiting ? "Needs you" : "Working")
                    .font(.system(size: 11.5, weight: .semibold))
                    .fixedSize()
                Spacer(minLength: 0)
                Text(AgentRequestText.visible(session.project))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(session.host == nil)
        .accessibilityLabel(
            session.phase == .waiting ? "Claude needs you in \(session.project)" : "Claude is working in \(session.project)"
        )
        .notchTooltip(session.host == nil ? session.project : String(localized: "Show the app Claude is running in"))
    }
}

extension AgentBoard.Phase {
    var symbol: String { self == .waiting ? "hand.raised.fill" : "terminal.fill" }
}

/// Settings › Agents.
struct AgentSettings: View {
    @EnvironmentObject var agents: AgentController
    @EnvironmentObject var model: NotchModel
    @State private var proposal: Proposal?

    private struct Proposal: Identifiable {
        let approvals: Bool
        var id: Bool { approvals }
    }

    var body: some View {
        Form {
            Section("Claude Code") {
                LabeledContent("Status") {
                    if agents.isConnected {
                        Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Text("Not connected").foregroundStyle(.secondary)
                    }
                }
                Text(
                    "Shows in the notch when Claude Code is working, needs you or has finished. NotchDeck gets the project folder's name and which app it's running in, never your prompts, Claude's replies or your code."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                HStack {
                    if agents.isConnected {
                        Button("Disconnect") { agents.disconnect() }
                    } else {
                        Button("Connect…") { proposal = Proposal(approvals: false) }
                    }
                    if case .installed(let approvals, isCurrent: false) = agents.hooks {
                        Button("Repair…") { proposal = Proposal(approvals: approvals) }
                        Text("The connection points to another copy of NotchDeck.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if let problem = agents.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Section("Permission requests") {
                Toggle("Allow or deny from the notch", isOn: approvals)
                    .disabled(!agents.isConnected)
                Text(
                    "When Claude Code asks to use a tool, the notch shows the full request with Allow once and Deny. You can still answer in the terminal, whichever comes first. If NotchDeck isn't running, Claude Code asks as usual. Requests can include commands and code. They're kept in memory until answered, and never saved or sent."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                if agents.approvalsOn && !model.showLiveActivity {
                    Text("Pop-ups are off in General, so requests are only shown in the terminal.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { agents.refresh() }
        .sheet(item: $proposal) { proposal in
            ConnectSheet(claude: agents.claude, approvals: proposal.approvals) { agents.connect(approvals: proposal.approvals) }
        }
    }

    /// Turning it on asks first. Turning it off happens at once.
    private var approvals: Binding<Bool> {
        Binding(
            get: { agents.approvalsOn },
            set: { on in if on { proposal = Proposal(approvals: true) } else { agents.connect(approvals: false) } })
    }
}

/// Shows exactly what will be added to Claude Code's settings before anything changes.
private struct ConnectSheet: View {
    @Environment(\.dismiss) private var dismiss
    let claude: ClaudeHooks
    let approvals: Bool
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(approvals ? "Allow or deny from the notch?" : "Connect to Claude Code?").font(.headline)
            Text(
                "NotchDeck adds these hooks to \(claude.settingsURL.path(percentEncoded: false)). Your other settings stay as they are, and a backup is saved next to the file. Sessions that are already open may need a restart."
            )
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            if approvals {
                Label(
                    "Allow once lets Claude Code run what the notch shows, with your account's access. Read it first, as you would in the terminal.",
                    systemImage: "exclamationmark.shield"
                )
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView([.vertical, .horizontal]) {
                Text(claude.additions(approvals: approvals).formatted())
                    .font(.system(size: 10.5, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize()
                    .padding(8)
            }
            .alwaysLeftToRight()
            .frame(height: 190)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(approvals ? "Turn On" : "Connect") {
                    onConfirm()
                    dismiss()
                }
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
