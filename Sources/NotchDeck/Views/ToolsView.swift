import SwiftUI

struct ToolsView: View {
    var body: some View {
        HStack(spacing: 10) {
            TimerCard().frame(width: 196)
            StatsCard().frame(width: 176)
            ActionsCard()
        }
    }
}

struct TimerCard: View {
    @EnvironmentObject var timer: TimerController

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 9) {
                SectionLabel(title: timer.mode.title)
                Text(timer.remainingText)
                    .font(.rounded(32))
                    .monospacedDigit()
                    .foregroundStyle(timer.isRunning ? Theme.accent : Color.white)
                    .contentTransition(.numericText())
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule().fill(Theme.accent).frame(width: max(4, geometry.size.width * timer.progress))
                    }
                }
                .frame(height: 4)
                HStack(spacing: 5) {
                    ForEach([1, 5, 15, 25], id: \.self) { minutes in
                        Chip(title: "\(minutes)m", selected: timer.mode == .timer && Int(timer.duration) == minutes * 60) {
                            timer.set(minutes: minutes)
                        }
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    IconButton(
                        symbol: timer.isRunning ? "pause.fill" : "play.fill", filled: true,
                        help: timer.isRunning ? String(localized: "Pause timer") : String(localized: "Start timer")
                    ) {
                        timer.toggle()
                    }
                    IconButton(symbol: "arrow.counterclockwise", help: String(localized: "Reset timer")) { timer.reset() }
                    IconButton(symbol: "plus", help: String(localized: "Add one minute")) { timer.add(minutes: 1) }
                    Spacer(minLength: 0)
                    Chip(title: String(localized: "Focus"), selected: timer.mode == .focus) { timer.startFocus() }
                        .notchTooltip(
                            String(
                                localized: "Focus for \(TimerMode.focusMinutes) minutes, then take a \(TimerMode.restMinutes) minute break")
                        )
                }
            }
        }
    }
}

struct StatsCard: View {
    @EnvironmentObject var stats: SystemStats

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: String(localized: "System"))
                MeterRow(title: "CPU", value: String(localized: "\(Int((stats.cpu * 100).rounded()))%"), fraction: stats.cpu)
                MeterRow(
                    title: String(localized: "Memory"),
                    value: String(format: "%.1f / %.0f GB", stats.memoryUsedGB, stats.memoryTotalGB),
                    fraction: stats.memoryFraction,
                    tint: Theme.memory
                )
                if let battery = stats.battery {
                    MeterRow(
                        title: String(localized: "Battery"), value: "\(battery.percent)%", fraction: battery.level,
                        tint: battery.isCharging ? .green : .white)
                } else {
                    MeterRow(title: String(localized: "Thermal"), value: stats.thermalText, fraction: stats.thermalFraction, tint: .white)
                }
            }
        }
    }
}

struct ActionsCard: View {
    @EnvironmentObject var actions: QuickActions
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        Card(padding: 10) {
            LazyVGrid(columns: columns, spacing: 8) {
                ActionTile(symbol: "cup.and.saucer.fill", title: String(localized: "Keep Awake"), isOn: actions.keepAwake) {
                    actions.toggleKeepAwake()
                }
                ActionTile(
                    symbol: actions.darkMode ? "moon.fill" : "sun.max.fill", title: String(localized: "Dark Mode"), isOn: actions.darkMode
                ) {
                    actions.toggleDarkMode()
                }
                ActionTile(symbol: "camera.viewfinder", title: String(localized: "Screenshot")) { actions.takeScreenshot() }
                ActionTile(symbol: "lock.fill", title: String(localized: "Lock Screen")) { actions.lockScreen() }
                ActionTile(symbol: "display", title: String(localized: "Display Off")) { actions.sleepDisplay() }
                ActionTile(symbol: "rectangle.3.group.fill", title: String(localized: "Mission Control")) { actions.missionControl() }
            }
            .frame(maxHeight: .infinity)
        }
    }
}

struct ActionTile: View {
    let symbol: String
    let title: String
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isOn ? Color.black : Color.white)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(isOn ? Theme.accent : Color.white.opacity(0.1)))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(isOn ? 0.12 : 0.05))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityValue(isOn ? "On" : "Off")
    }
}
