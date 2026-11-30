# NotchDeck design

The live, editable design is the canvas: **https://claude.ai/artifact/YPCQph2HVVrte48gQM3ADD** (private to you unless you share it from its Share menu).

This folder is a copy of that canvas, taken from its latest published version.

## Files

| Path | What it is |
|---|---|
| `canvas/canvas.json` | The canvas layout: where each board sits, its title, and the sticky notes |
| `canvas/*.dc.html` | One file per board: each is the board's complete HTML, CSS and logic |
| `assets/wallpaper.svg` | The dusk wallpaper behind every board |

## Boards

| Board | File | Shows |
|---|---|---|
| Collapsed · Idle | `Idle.dc.html` | The notch at rest: solid black, matching the hardware |
| Collapsed · Now playing | `LiveMusic.dc.html` | Album art and a level meter beside the camera |
| Collapsed · Timer running | `LiveTimer.dc.html` | Timer icon and countdown beside the camera |
| Collapsed · Peek on track change | `Peek.dc.html` | The glass pop-up that drops down when the track changes |
| Expanded · Home | `Main.dc.html` | Now playing, volume, clock, battery, quick timer |
| Expanded · Apps | `Apps.dc.html` | Running apps with the right-click menu, and pinned apps |
| Expanded · Mirror | `Mirror.dc.html` | Camera preview and its controls |
| Expanded · Shelf | `Shelf.dc.html` | Files parked in the notch |
| Expanded · Clipboard | `Clipboard.dc.html` | Clipboard history |
| Expanded · Tools | `Tools.dc.html` | Timer, system meters, quick actions |
| Dragging files · Shelf or AirDrop | `AirDropDrag.dc.html` | The two drop zones that appear while dragging files over the notch |
| Expanded · AirDrop | `AirDrop.dc.html` | The AirDrop drop zone, quick send, and Receive |
| Collapsed · Peek after AirDrop | `AirDropPeek.dc.html` | "Sent with AirDrop" pop-up |
| Liquid Glass · motion prototype | `LiquidMotion.dc.html` | Interactive: open/close morph, light that follows the pointer, sliding tab lens, button squash |
| Melt transition · player | `LiquidMelt.dc.html` | Interactive: the approved melt open/close, with loop, slow motion and a scrubber |
| Melt transition · keyframes | `MeltFilmstrip.dc.html` | Five frames each of the melt opening and closing |

## Viewing these files

The `.dc.html` files run on the Design canvas runtime (`support.js`), which is only served by the canvas. Opened straight from disk they won't render. To view or edit, open the canvas link above.

The image URL `/_blob/6a0e480428eb5430e3ab1da444e8e3ed` inside the boards is the canvas's copy of `assets/wallpaper.svg`.

## Design tokens (as built in the app)

| Token | Value |
|---|---|
| Accent | `#FF9F43` |
| AirDrop blue | `#0A84FF` |
| Success green | `#30D158` |
| Memory meter | `#64D2FF` |
| Text: secondary / tertiary | white at 62% / 50% |
| Card fill / edge | white at 9% / a gradient from white at 24% (top) to 5% (bottom) |
| Expanded panel | 680 × 254 pt; top corners 14 pt, bottom corners 30 pt |
| Collapsed notch | the physical notch plus 6 pt curved corners each side; bottom corners 11 pt |
| Camera strip | solid black for the notch height (32 pt), fading into the glass over the next 44–46 pt |
