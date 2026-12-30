import QuickLookThumbnailing
import SwiftUI

struct ShelfView: View {
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var airdrop: AirDropService

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                SectionLabel(
                    title: shelf.items.isEmpty
                        ? String(localized: "Shelf") : String(localized: "Shelf") + " · " + Plural.items(shelf.items.count))
                Spacer()
                if shelf.isDownloading {
                    PillButton(title: String(localized: "Downloading… Cancel"), symbol: "xmark") { shelf.cancelDownload() }
                } else if shelf.downloadsLinks {
                    PillButton(title: String(localized: "Paste link"), symbol: "link") { shelf.downloadCopiedLink() }
                        .notchTooltip(String(localized: "Download the link you copied to Downloads and put it here"))
                }
                if !shelf.items.isEmpty {
                    PillButton(title: String(localized: "AirDrop all"), symbol: "dot.radiowaves.up.forward") {
                        airdrop.send(files: shelf.items)
                    }
                    PillButton(title: String(localized: "Clear"), symbol: "trash") { shelf.clear() }
                }
            }
            .frame(height: 22)

            if shelf.items.isEmpty {
                DropZone(isTargeted: model.isDropTargeted, large: true)
                    .frame(maxHeight: .infinity)
            } else {
                AdaptiveScroll(axis: .horizontal) {
                    HStack(spacing: 10) {
                        ForEach(shelf.items, id: \.self) { url in
                            ShelfTile(url: url)
                        }
                        DropZone(isTargeted: model.isDropTargeted, large: false)
                            .frame(width: 120)
                    }
                    .padding(.top, 5)
                    .padding(.trailing, 5)
                }
                .frame(height: 146)

                Text(
                    "Drag a file out to drop it anywhere · Double-click to open · Right-click to AirDrop, convert images or show in Finder"
                )
                .font(.system(size: 10))
                .foregroundStyle(Theme.tertiary)
                .lineLimit(1)
            }
        }
    }
}

struct DropZone: View {
    let isTargeted: Bool
    let large: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.accent.opacity(isTargeted ? 0.14 : 0.06))
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.accent.opacity(isTargeted ? 1 : 0.7), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            VStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: large ? 24 : 20, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("Drop files here").font(.system(size: large ? 13 : 11.5, weight: .semibold))
                if large {
                    Text("Keep files handy, drag them out anywhere, or AirDrop them.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        .frame(height: large ? nil : 136)
    }
}

struct ShelfTile: View {
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var airdrop: AirDropService
    let url: URL
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 8) {
            FileThumbnail(url: url, size: 56)
                .overlay {
                    if shelf.converting.contains(url) {
                        ProgressView()
                            .controlSize(.small)
                            .padding(7)
                            .background(Circle().fill(Color.black.opacity(0.65)))
                            .accessibilityLabel("Converting")
                    }
                }
            Text(url.lastPathComponent)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.85))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 8)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(width: 100, height: 136, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.11 : 0.065))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(hovering ? 0.16 : 0.07), lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button {
                    shelf.remove(url)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 7, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(Color(white: 0.3)))
                }
                .buttonStyle(PressableStyle())
                .notchTooltip(String(localized: "Remove from Shelf"))
                .offset(x: 5, y: -5)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { shelf.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL) }
        .notchTooltip(url.path)
        .contextMenu {
            Button("Open") { shelf.open(url) }
            Button("Show in Finder") { shelf.reveal(url) }
            Button("AirDrop") { airdrop.send(files: [url]) }
            let formats = ImageConverter.formats(for: url)
            if !formats.isEmpty {
                Menu("Convert to") {
                    ForEach(formats) { format in
                        Button(format.title) { shelf.convert(url, to: format) }
                    }
                }
                .disabled(shelf.converting.contains(url))
            }
            Divider()
            Button("Remove from Shelf") { shelf.remove(url) }
        }
    }
}

struct FileThumbnail: View {
    let url: URL
    var size: CGFloat = 56
    @State private var thumbnail: NSImage?

    var body: some View {
        Image(nsImage: thumbnail ?? NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .task(id: url) {
                let request = QLThumbnailGenerator.Request(
                    fileAt: url,
                    size: CGSize(width: size, height: size),
                    scale: 2,
                    representationTypes: .thumbnail
                )
                if let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                    thumbnail = representation.nsImage
                }
            }
    }
}
