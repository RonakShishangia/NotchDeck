# Changelog

All notable changes to NotchDeck are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added
- **20 languages:** English plus Arabic, Chinese (Simplified and Traditional), Dutch, French, German, Indonesian, Italian, Japanese, Korean, Polish, Portuguese (Brazil), Russian, Spanish, Swedish, Thai, Turkish, Ukrainian and Vietnamese. NotchDeck follows your Mac's language, or choose one for it alone in System Settings › General › Language & Region › Applications. In Arabic the layout is mirrored, while playback controls, commands and code stay left to right. The translations were written by Claude, Anthropic's AI, and haven't been checked by native speakers yet.
- **Live features** (all off by default, Settings › Live):
  - **Weather** on Home for a town you type, from MET Norway. It never asks for your location. It needs a contact address in the build (`NDWeatherContact`).
  - **Messages:** new iMessages and texts pop up, and Reply answers them from the notch. You can blur the text until you point at it, play a chime, and show names from Contacts. It needs Full Disk Access, because macOS has no official way to read messages, so a macOS update could stop it working. Nothing is sent until you press Send or Return.
  - **Lyrics** under the closed notch for Music and Spotify, line by line. NotchDeck comes with none: choose a folder of timed `.lrc` files, or enter the address of a server that works like LRCLIB.
  - **Markets:** prices for up to four symbols on Home, from Finnhub with your own key, which is kept in your keychain.
- **Choose Home's tiles** (off by default, Settings › Tabs): now playing, clock, battery and timer, system, to-do, countdown, notes and Shelf, in the order you like. Six fit, or Now playing and four others.
- **Downloads in the notch** (off by default, Settings › Extras): the closed notch shows how far along downloads to your Downloads folder are, and a pop-up says when one is done, with a button to show the file. It works with browsers that report their progress to macOS, and with Paste link.
- **File pockets** (off by default, Settings › Extras): shake a file from side to side while dragging it, and a small floating window opens to hold it. Drag files out again, or send them all to the Shelf or AirDrop. Up to five can be open.
- **Shell** in Desk (off by default): type a command, watch its output and stop it. It runs in your login shell and home folder, one at a time. Commands that ask for typed input aren't supported.
- **Teleprompter that follows your voice** (off by default, Settings › Extras): the script moves as you speak, and copes with skipped lines and slips. Speech is recognised on this Mac only; if your language needs Apple's servers, it won't start.
- **The notch on every display** (off by default, Settings › General): point at the notch on any display to open it there.
- **Accent colours** (Settings › Appearance): six presets, your Mac's own accent, or a custom colour. A dark colour is lightened just enough to stay readable.
- **Colour glow** (off by default): a soft light around the notch, in the colour of the album art or whatever is showing.
- **Atmospheres** (off by default): aurora, rain, snow or fireflies behind the open notch. They stand still with Reduce Motion or in Low Power Mode.
- **Party Mode** (off by default): a button on Home that fills the screen with the album art and its colours, moving slowly and never flashing. Esc, a click or switching apps closes it.
- **Standby** (off by default): after 1 to 10 minutes away, the closed notch shows the time, date and battery until you're back. It never covers a full-screen app or keeps the display awake.
- **Volume and brightness in the notch** (off by default, Settings › Alerts). macOS still shows its own display as well. Brightness works on a MacBook's own display.
- **Desk tab** (off by default, Settings › Extras). Turn on any of its six tools and the tab appears:
  - **Notes:** a page for quick notes.
  - **To-do:** a list of up to 100 things to tick off.
  - **Countdown:** the days left until up to eight dates.
  - **Teleprompter:** scrolls your script right below the camera at the speed you choose, and keeps the notch open while it plays.
  - **Typewriter:** a sheet of paper with the sound of keys, which you can turn off.
  - What you write is saved only on this Mac, in `~/Library/Application Support/NotchDeck/Desk`. Turning a tool off hides it and keeps what you wrote.
- **Download copied links on the Shelf** (off by default, Settings › Extras): Paste link downloads the https link you copied to your Downloads folder and puts the file on the Shelf. It only runs when you click it. Files are marked as downloaded from the internet, so macOS checks apps before they first open.
- **Hide the notch from screen sharing** (off by default): you still see the notch, but it's left out of screen sharing, recordings and screenshots. Switch it from the menu bar icon, the notch's ⋯ menu or Settings › General. It needs no permission. Whether it's hidden depends on your macOS version and the app you share with, so check with a test call first. Menus and the Settings window can still be seen; the notch's tooltips are turned off.
- **Claude Code in the notch** (off by default, Settings › Agents):
  - The closed notch and Home show when Claude Code is working or needs you, and a pop-up tells you when a longer turn finishes. NotchDeck gets the project folder's name, never your prompts, Claude's replies or your code.
  - Connecting adds hooks to `~/.claude/settings.json`. NotchDeck shows the exact change first and saves a backup, and Disconnect takes out only its own hooks.
  - **Allow or deny from the notch** (a separate switch, also off by default) shows each permission request in full, with Allow once and Deny. You can still answer in the terminal, and if NotchDeck isn't running, Claude Code asks as usual.
- **Bluetooth pop-ups** (off by default, Settings › Alerts) when headphones, a mouse or another paired device connects or disconnects. They need Bluetooth access. NotchDeck never scans for devices.
- **Convert images on the Shelf:** right-click › Convert to PNG, JPEG, HEIC or TIFF. The new file is saved next to the original and added to the Shelf. Nothing is overwritten.
- **Search in Clipboard history:** matches the whole text of each copy, not just the line on its card. Esc closes the search.
- **Meetings** (off by default, Settings › Alerts):
  - Five minutes before a meeting, a pop-up shows its title and time, and the closed notch counts down until it starts.
  - Home shows your next event, with a Join button for Zoom, Google Meet, Teams, Webex, FaceTime, Whereby and Jitsi links.
  - Hide event titles for when you share your screen.
  - It needs calendar access. NotchDeck only reads events, and never changes, saves or sends them.
- **Focus and Break** in Tools: Focus runs for 25 minutes, then offers a 5 minute break. Neither starts by itself, and the closed notch shows a cup during a break.
- **Battery pop-ups** when you plug in, and once when the battery drops to 20%. On by default; turn them off in Settings › Alerts. macOS reports these changes, so nothing runs in the background.
- **Choose your tabs** (Settings › Tabs): hide the ones you don't use and change their order. Home stays first. Hidden tabs still open from the menu bar, from links and when you drop files.
- **Keyboard shortcuts in the open notch:** ⌘1–⌘8 switch tabs and Esc closes, after you open the notch with ⌃⌥N or from the menu bar. Hovering never takes the keyboard, and closing hands it back to the app you were in.
- **Pop-ups take turns:** important ones, such as a finished timer, wait for each other instead of being replaced, and a track change never covers them. While the notch is open they show as a banner, with a button when there's something to do.
- **Pinned clips** in the Clipboard tab:
  - Hover a clip and click the pin, or right-click › Pin. Pins sit in a row at the top, newest first, up to 20, text or images.
  - Click a pin to copy it. Clear never removes pins, and new copies never push them out; right-click › Unpin removes one.
  - Pins still show when clipboard history is off.
  - **Remember pinned clips** (Settings › General, on by default) saves only the pins in `~/Library/Application Support/NotchDeck/Pins`, so they survive quitting. Turning it off deletes that folder.
- **The Home tile shows what's playing in other apps:**
  - When a browser or another app plays sound, the tile says "Playing in Chrome" with the app's icon, instead of "Nothing playing".
  - It reads only which app is making sound, from macOS audio, with no permission. It never reads titles or web addresses.
  - Whatever started playing most recently takes the tile after two seconds. A stopped app keeps it for 10 minutes or until it quits, and "‹ Spotify" puts your music back.
  - Calls and meetings (FaceTime, Zoom, Teams and others, or any app using the microphone) never take the tile.
  - Play/pause sends the media key, then checks that the app's sound changed. If it didn't, the button is removed and "Open Chrome" stays.
  - The closed notch shows the app's icon and a white level meter, with no title.
  - New Media tab in Settings to turn it off.
- **Live video in the notch** (opt-in, Settings › Media):
  - While the notch is open on Home, the tile shows the playing app's window live, cropped automatically to the part that's moving, which is the video.
  - It needs Screen Recording, captures only while you're looking at Home, and stops when the notch closes or you switch tabs. Nothing is recorded, saved or sent, and the closed notch never shows video.
  - Protected video, such as Netflix, shows black.
- **In-app updates** with Sparkle 2:
  - "Check for Updates…" in the menu bar menu.
  - Automatic checks, which you can turn on or off in Settings › General.
  - Updates found by a background check don't interrupt you; the menu offers "Update Available…" instead.
- **Release pipeline:**
  - Sparkle.framework is embedded and signed inside-out.
  - Each DMG is signed with an EdDSA key, checked against the app's public key, and added to an appcast on GitHub Pages.
  - Preview releases (`v<version>-preview.<n>` tags): ad-hoc signed and not notarized, for before a Developer ID exists.
  - Release notes written for users come from `release-notes/<tag>.md`, with the CHANGELOG as the fallback.
  - Release branches: each version line ships from `release/<major>.<minor>`, starting with `release/1.0`. The workflow refuses a tag that isn't on its release branch, and a build that isn't newer than every build in the appcast. CI also runs on release branches.
- **Launch page** at https://ronakshishangia.github.io/NotchDeck/:
  - The page is a Mac's screen that goes from morning to night as you scroll. The notch at the top is a working model of the app's: hover or click to open it, switch tabs and try its buttons.
  - Each part of the day shows one job: a meeting, a Claude Code request, the Shelf, Focus, music and charging.
  - It uses fonts already on your Mac, with no web fonts to download, and respects Reduce Motion.
  - It's published from `site/` with GitHub Pages.

### Fixed
- **The "Show music, timers and pop-ups" setting covers every pop-up.** Timer and AirDrop pop-ups used to show even when it was off.
- **Full-screen video stays uncluttered** ([#15](https://github.com/RonakShishangia/NotchDeck/issues/15)):
  - While an app is in full screen on the notch's display, the closed notch no longer shows that app's own playback. For example, a full-screen video in Chrome no longer puts Chrome's icon and a level meter beside the notch, and a full-screen Music or Spotify player gets no track pop-ups.
  - Everything else still shows: a running timer, music from another app, and pop-ups for timers and AirDrop.
  - It works for macOS full screen, Split View and apps with their own full-screen mode, and reads only window frames, so it needs no permission.
- **Clipboard history records images** ([#3](https://github.com/RonakShishangia/NotchDeck/issues/3)):
  - Screenshots copied to the clipboard and other copied images now show up, with a thumbnail and their size.
  - Clicking one copies the image again.
  - Text still wins when a copy has both, so copying a file in Finder or cells in a spreadsheet records text, as before.
  - Up to 10 images are kept among the last 30 items, in memory only.
- **AirDrop sends copied images:** with an image on the clipboard, such as a screenshot, the AirDrop tab's clipboard row now offers "Copied image" and sends it as a PNG. It used to say "Copy something to send it".
- The log commands in the README and the bug report template now use `/usr/bin/log`, because in zsh `log` is a shell builtin.

### Security and privacy
- **New network requests:** the update check, which sends no personal data, and the update download. Both are HTTPS and go to GitHub.
- **Privacy manifest:** declares the required-reason APIs Sparkle uses.

## [1.0.0] - 2026-11-27

### Added
- **Notch panel:**
  - Opens on hover over the notch, with ⌃⌥N, from the menu bar icon, or through the `notchdeck://` URL scheme.
  - Shows on every Space, including full-screen apps, and never takes keyboard focus.
- **Home:** now playing from Music and Spotify (artwork, seek, play/pause/skip), volume and mute, clock, battery, quick timer. Media keys are the fallback for other players.
- **Apps:** switch, hide, quit and force quit running apps; pinned launchers; drop an app to pin it.
- **Mirror:** live camera preview with a camera picker. The camera runs only while the tab is visible.
- **Shelf:** park files in the notch, drag them out, open them, reveal them, or AirDrop them.
- **AirDrop:**
  - Shelf and AirDrop drop zones appear when files are dragged onto the notch.
  - Quick send for the Shelf, the clipboard (text goes as a .txt file) or files chosen in Finder.
  - "Receive" opens Finder's AirDrop window, and a pop-up confirms when a send finishes.
- **Clipboard:** opt-in, in-memory history of the last 30 text copies. Items password managers mark as concealed are skipped.
- **Tools:**
  - A timer with presets.
  - CPU, memory, battery and thermal meters.
  - Keep Awake, Dark Mode, Screenshot, Lock Screen, Display Off and Mission Control.
- **In the closed notch:** music and timer indicators beside the camera; pop-ups for track changes, finished timers and AirDrop results.
- **Liquid Glass:**
  - System Liquid Glass material on macOS 26 and later, or a frosted blur on macOS 14–15.
  - Rim light and a pointer-following light.
  - A glass lens that slides between tabs, and buttons that squash when pressed.
- **Melt transition:** the notch melts open (0.88 s) and closed (0.82 s) as molten or clear glass, and reverses smoothly when interrupted.
- **Settings window:**
  - General options and appearance (Liquid Glass, Clear Glass, Frosted, Solid).
  - Melt colour.
  - Permissions status, read without triggering any prompts.
  - About.
- **First launch:** a hint pointing at the notch.
- **Accessibility:** Reduce Transparency and Reduce Motion are respected.

### Security and privacy
- Hardened runtime with only the camera and Apple Events entitlements; Developer ID signing and notarization pipeline.
- Privacy manifest; no tracking or analytics; nothing leaves the Mac except Spotify album artwork, fetched over HTTPS from Spotify's own servers.

### Performance
- No timers run while the notch is idle.
- **Now playing:** updates come from the players' own change notifications.
- **Mouse fallback:** the pointer is polled only while a mouse button is held.
- **System stats:** sampled only while the notch is open.
