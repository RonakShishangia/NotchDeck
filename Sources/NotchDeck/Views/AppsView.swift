import SwiftUI

struct AppsView: View {
    @EnvironmentObject var apps: AppsController

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionLabel(title: String(localized: "Running · \(apps.running.count)"))
                Spacer()
                PillButton(title: String(localized: "Hide others"), symbol: "eye.slash") { apps.hideOthers() }
            }
            .frame(height: 22)

            AdaptiveScroll(axis: .horizontal) {
                HStack(spacing: 6) {
                    ForEach(apps.running) { app in
                        RunningAppTile(app: app)
                    }
                }
            }
            .frame(height: 66)

            HStack {
                SectionLabel(title: String(localized: "Pinned"))
                Spacer()
                Text("Drop an app here to pin it")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.tertiary)
            }
            .frame(height: 22)
            .padding(.top, 6)

            AdaptiveScroll(axis: .horizontal) {
                HStack(spacing: 6) {
                    ForEach(apps.favorites, id: \.self) { url in
                        PinnedAppTile(url: url)
                    }
                }
            }
            .frame(height: 66)
        }
    }
}

struct RunningAppTile: View {
    @EnvironmentObject var apps: AppsController
    let app: RunningApp
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 3) {
            AppIconView(image: app.icon, size: 36)
                .opacity(app.isHidden ? 0.45 : 1)
            Text(app.name)
                .font(.system(size: 9.5, weight: app.isActive ? .semibold : .medium))
                .foregroundStyle(app.isActive ? Color.white : Theme.secondary)
                .lineLimit(1)
                .frame(width: 54)
            Circle()
                .fill(app.isActive ? Theme.accent : Color.white.opacity(app.isHidden ? 0 : 0.4))
                .frame(width: 4, height: 4)
        }
        .frame(width: 58, height: 66)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.08 : 0))
        )
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button {
                    apps.quit(app)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 7, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color(red: 0.898, green: 0.282, blue: 0.302)))
                }
                .buttonStyle(PressableStyle())
                .notchTooltip(String(localized: "Quit \(app.name)"))
                .offset(x: -6, y: 0)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { apps.activate(app) }
        .notchTooltip(app.name)
        .contextMenu {
            Button("Open") { apps.activate(app) }
            Button(app.isHidden ? "Show" : "Hide") { app.isHidden ? apps.activate(app) : apps.hide(app) }
            Button("Show in Finder") { apps.reveal(app) }
            Button(apps.isPinned(app) ? "Unpin" : "Pin") { apps.togglePin(app) }
            Divider()
            Button("Quit") { apps.quit(app) }
            Button("Force Quit") { apps.forceQuit(app) }
        }
    }
}

struct PinnedAppTile: View {
    @EnvironmentObject var apps: AppsController
    let url: URL
    @State private var hovering = false

    private var name: String {
        FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    var body: some View {
        let running = apps.isRunning(url)
        VStack(spacing: 3) {
            AppIconView(image: NSWorkspace.shared.icon(forFile: url.path), size: 36)
            Text(name)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                .frame(width: 54)
            Circle()
                .fill(Color.white.opacity(running ? 0.4 : 0))
                .frame(width: 4, height: 4)
        }
        .frame(width: 58, height: 66)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.08 : 0))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { apps.launch(url) }
        .notchTooltip(name)
        .contextMenu {
            Button("Open") { apps.launch(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Divider()
            Button("Unpin") { apps.unpin(url) }
        }
    }
}
