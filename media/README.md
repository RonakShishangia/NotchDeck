# NotchDeck media

Images rendered by the app itself, plus the app icon.

## How these were made

They come from the debug-only snapshot mode:

```bash
swift build
.build/debug/NotchDeck --snapshot <output-folder>
```

It renders every notch state over a dusk wallpaper using SwiftUI's `ImageRenderer`.

**Limitations of this renderer** (re-run the command after UI changes to refresh the images):
- It can't draw system materials, so the glass is approximated with a plain tint, with no blur or refraction. The real app uses Liquid Glass (macOS 26 and later) or a frosted blur.
- Scroll views and drop targets are drawn as plain layouts.
- The Home tab sometimes comes out slightly dimmed. This is a quirk of the renderer, not the app.

## `snapshots/`: every state

| File | State |
|---|---|
| `1-idle.png` | Collapsed notch at rest |
| `2-live-music.png` | Collapsed, music playing (artwork and level meter) |
| `3-live-timer.png` | Collapsed, timer running |
| `4-peek.png` | Track-change pop-up |
| `5-home.png` | Home tab |
| `6-apps.png` | Apps tab |
| `7-camera.png` | Mirror tab (no camera permission in the renderer) |
| `8-shelf.png` | Shelf tab |
| `9-airdrop.png` | AirDrop tab |
| `10-clipboard.png` | Clipboard tab (made-up history) |
| `11-tools.png` | Tools tab |
| `12-drag-choice.png` | Dragging files: Shelf and AirDrop drop zones |
| `13-drag-choice-apps.png` | Dragging files on the Apps tab: adds "Pin to Apps" |
| `14-airdrop-peek.png` | "Sent with AirDrop" pop-up |

## `melt/`: the melt transition

| File | Moment |
|---|---|
| `m-open-140ms.png` | A hot bead drips out |
| `m-open-300ms.png` | It floods sideways, rippling and glowing |
| `m-open-520ms.png` | Waves settle, the glass cools |
| `m-open-880ms.png` | Open: hands off to the regular panel |
| `m-close-200ms.png` | The glass heats and sags |
| `m-close-330ms.png` | Drips stretch and narrow |
| `m-close-470ms.png` | Drops pinch off below the shrinking glass |
| `m-close-700ms.png` | Nearly back in the notch |
| `melt-open.png` | The four opening frames stacked |
| `melt-close.png` | The four closing frames stacked |

## `icon/`

| File | What it is |
|---|---|
| `icon_1024.png` | 1024 × 1024 master, drawn by `Scripts/make-icon.swift` |
| `AppIcon.icns` | The icon set bundled into the app |

## `social-preview.jpg`

The picture that links to the launch page show. It's 1280 × 640, so it can also be uploaded as the repository's social preview (Settings › General). It isn't rendered by the app: the open notch is the launch page's own demo, placed over a photo that was recoloured for five times of day.

The photo is [Yosemite Valley from Tunnel View](https://commons.wikimedia.org/wiki/File:Yosemite_National_Park_Unsplash.jpg), listed on Wikimedia Commons as CC0.
