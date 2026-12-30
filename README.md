# NotchDeck

**Your MacBook notch, made liquid.** NotchDeck is a native macOS app that turns the notch into a control deck. Hover the notch and it melts open into a Liquid Glass panel; move away and it melts back.

- **Website:** https://ronakshishangia.github.io/NotchDeck/
- **Design canvas:** https://claude.ai/artifact/YPCQph2HVVrte48gQM3ADD (copy in [design/](design/README.md))
- **Changelog:** [CHANGELOG.md](CHANGELOG.md) · **Privacy:** [PRIVACY.md](PRIVACY.md) · **Security:** [SECURITY.md](SECURITY.md) · **Contributing:** [CONTRIBUTING.md](CONTRIBUTING.md)

## Features

| Tab | What it does |
| --- | --- |
| **Home** | Now playing from Music or Spotify (artwork, seek bar, play/pause/skip), or which other app is playing sound, like a browser playing a video, optionally with the video itself live. Also system volume and mute, clock, battery, quick 5-minute timer. Optionally your next meeting with a Join button, and what Claude Code is doing. Or choose its tiles yourself in Settings › Tabs: system, to-do, countdown, notes, Shelf, weather and market prices as well |
| **Apps** | Every running app: click to switch, hover ✕ to quit, right-click to hide, reveal, pin or force quit. A pinned row works as a launcher; drop an `.app` on it to pin |
| **Mirror** | Live camera preview, mirrored by default, with a camera picker (Continuity Camera works). The camera runs only while this tab is open |
| **Shelf** | Drop files on the notch to park them. Drag them back out anywhere, double-click to open, right-click to AirDrop, show in Finder, or convert an image to PNG, JPEG, HEIC or TIFF. Opt-in: Paste link downloads a link you copied, and shaking a dragged file opens a floating pocket to hold it |
| **AirDrop** | Drop files to send them. Quick send for Shelf items, whatever you copied (files, an image sent as a PNG, a link, or text sent as a .txt file), or files picked in Finder. "Receive" opens Finder's AirDrop window |
| **Clipboard** | Opt-in history of the last 30 things you copy, text and images, kept in memory only, with search. Pin up to 20 clips to keep them at the top; Clear never removes them, and they're saved on this Mac (`~/Library/Application Support/NotchDeck/Pins`) unless you turn that off. Items password managers mark as concealed are skipped |
| **Tools** | Timer with presets, Focus (25 minutes) and Break (5 minutes), CPU/memory/battery/thermal meters, Keep Awake, Dark Mode, Screenshot, Lock Screen, Display Off, Mission Control |
| **Desk** | Opt-in, in Settings › Extras: Notes, To-do, Countdown (days until your dates), a Teleprompter that scrolls your script below the camera at a set speed or by following your voice, a Typewriter with key sounds, and a Shell that runs a command and shows its output. Each has its own switch, and the tab appears when one is on. Saved only on this Mac (`~/Library/Application Support/NotchDeck/Desk`) |

**In the closed notch:**
- **Beside the camera:** album art and a level meter while music plays, or a countdown while a timer runs. If you turn them on, also a countdown to your next meeting and what Claude Code is doing.
- **Pop-ups:** a short message drops down when the track changes, a timer ends, an AirDrop finishes, you plug in, or the battery runs low. Optional ones cover meetings, Bluetooth devices and Claude Code. Important ones wait their turn instead of replacing each other.
- **Full screen:** an app in full screen doesn't put its own playback beside the notch, so a full-screen video stays uncluttered. Timers, other music and pop-ups still show.

**Screen sharing:** choose **Hide from Screen Sharing** in the menu bar icon's menu to leave the notch out of screen sharing, recordings and screenshots while you still see it. Whether it's hidden depends on your macOS version and the app you share with (checked on macOS 27.2), so try a test call before relying on it. Menus and the Settings window can still be seen; the notch's tooltips are turned off.

**Look and feel** (Settings › Appearance): choose an accent colour, or match your Mac's. These are off until you turn them on:
- **Colour glow:** a soft light around the notch, in the colour of the album art or whatever is showing.
- **Atmospheres:** aurora, rain, snow or fireflies behind the open notch.
- **Party Mode:** a button on Home that fills the screen with the music.
- **Standby:** a clock in the notch while you're away.
- **Volume and brightness** (Settings › Alerts): shown in the notch as they change. macOS still shows its own display too. Brightness is read through a private macOS framework, so a macOS update could stop it working.

**Your tabs:** hide the ones you don't use and reorder the rest in Settings › Tabs. Home stays first.

**Claude Code** (off by default, Settings › Agents):
- **Status:** the notch shows when Claude Code is working, needs you or has finished. Your prompts, Claude's replies and your code never reach NotchDeck.
- **Allow or deny** (a separate switch): the notch shows each permission request in full. You can still answer in the terminal, and if NotchDeck isn't running, Claude Code asks as usual.
- **How it connects:** NotchDeck adds hooks to `~/.claude/settings.json`, after showing you the change. They run `notchdeck-hook`, a small helper inside the app, which talks to NotchDeck over a private Unix socket.

**Dragging files onto the notch** opens it with two drop zones: **Shelf** (keep them) and **AirDrop** (send them). On the Apps tab, a third zone pins dropped apps. AirDrop uses the macOS device picker, because apps can't list nearby devices themselves.

**Liquid Glass:**
- **Material:** the open notch and its pop-ups use the system Liquid Glass material on macOS 26 and later, or a frosted blur on macOS 14–15.
- **Camera strip:** the strip over the camera stays solid black, so the notch still reads as part of the hardware.
- **Light:** a rim light and a pointer-following light play across the glass.

**Melt transition:**
- **Opening (0.88 s):** a hot bead drips out, floods sideways and cools to clear glass.
- **Closing (0.82 s):** the glass sags into drips that pinch off and are pulled back in.
- **Reversing:** moving away mid-opening plays the melt backwards from that point.

**Languages:** English plus Arabic, Chinese (Simplified and Traditional), Dutch, French, German, Indonesian, Italian, Japanese, Korean, Polish, Portuguese (Brazil), Russian, Spanish, Swedish, Thai, Turkish, Ukrainian and Vietnamese. The app follows your Mac's language, or the one you choose for it in System Settings › General › Language & Region › Applications. The translations were written by Claude, Anthropic's AI, and haven't been checked by native speakers yet; [corrections are welcome](CONTRIBUTING.md#translations).

**Accessibility:** Reduce Transparency switches the panel to solid black, and Reduce Motion replaces the melt and springs with fades.

**Updates:** NotchDeck updates itself with [Sparkle](https://sparkle-project.org). Every update is signed, and the signature is checked before it's installed.

## Requirements

| | |
| --- | --- |
| **Run** | macOS 14 Sonoma or later on Apple silicon. Designed for MacBooks with a notch; other displays get a notch-shaped pill at the top centre. One display at a time, or all of them if you turn that on in Settings › General |
| **Build** | Xcode 26 or later (the Liquid Glass APIs need the macOS 26 SDK) |
| **Release** | A paid Apple Developer account for Developer ID signing and notarization |

## Install

- **Users:** download the latest `NotchDeck-<version>.dmg` from the [website](https://ronakshishangia.github.io/NotchDeck/) or the [releases page](https://github.com/RonakShishangia/NotchDeck/releases), open it, and drag NotchDeck to Applications.
- **From source:**

```bash
make install    # build, copy to /Applications, launch
```

## Use

| Action | How |
| --- | --- |
| Open | Hover the notch, press **⌃⌥N**, or click the menu bar icon |
| Keep open | The pin button in the panel |
| Switch tabs, close | **⌘1**–**⌘8** and **Esc**, after opening with ⌃⌥N or from the menu bar |
| Settings | ⋯ › Settings…, or the menu bar icon › Settings… |
| Update | Menu bar icon › Check for Updates…. Automatic checks are in Settings › General |
| Reply to a message | Point at its pop-up and click Reply, after turning on messages in Settings › Live |
| Automate | `open "notchdeck://open?tab=camera"` (`tab` = home, apps, camera, shelf, airdrop, clipboard, tools, desk; add `&pin=1` to pin), `notchdeck://close`, `notchdeck://toggle` |

### Permissions

macOS asks for each one the first time a feature needs it. Settings › Permissions shows what's allowed, without triggering any prompt, and links to System Settings.

| Permission | Used for |
| --- | --- |
| Camera | Mirror tab |
| Automation › Music / Spotify | Reading the current track; play, pause, skip, seek |
| Automation › System Events | Dark Mode toggle |
| Accessibility | Media keys for other players (for example, a browser), only when Music and Spotify aren't running |
| Calendars | Upcoming meetings, only if you turn them on in Settings › Alerts |
| Bluetooth | Device pop-ups, only if you turn them on in Settings › Alerts |
| Microphone, Speech Recognition | A teleprompter that follows your voice, only if you turn it on in Settings › Extras. Recognised on this Mac |
| Full Disk Access | New messages in the notch, only if you turn them on in Settings › Live. macOS has no smaller permission for this |
| Contacts | Names on those messages, only if you turn that on |
| Automation › Messages | Sending a reply when you press Send |
| Screen Recording | Live video in the Home tile, only if you turn it on in Settings › Media |

## Development

```bash
make help        # every command
make run         # build and launch
make test        # unit tests (Swift Testing)
make lint        # strict formatting check (swift-format)
make format      # format in place
make strings     # check that every text is translated
make check       # lint + strings + test + build: exactly what CI runs
make snapshots   # render every notch state to PNG (LANGUAGE=de for another language)
make site        # build the launch page into build/site
```

**Logs:** NotchDeck uses unified logging with the subsystem `app.notchdeck.NotchDeck`. To follow them (the full path matters in zsh, where `log` is a shell builtin):

```bash
/usr/bin/log stream --predicate 'subsystem == "app.notchdeck.NotchDeck"' --level debug
```

**Signing during development:** local builds are signed with your Apple Development identity if one is installed, otherwise ad hoc. With an ad-hoc signature macOS may ask for permissions again after each rebuild. Every build uses the hardened runtime and the release entitlements, so it behaves like a release. The one difference: ad-hoc builds also turn off library validation, because without a Team ID macOS would refuse to load the embedded Sparkle.framework.

**Updates during development:** every build reads the real feed and key from Info.plist, so Check for Updates… works in local builds too. Forks should put their own `SUFeedURL` and `SUPublicEDKey` there (see [In-app updates](#in-app-updates)). With placeholder values the updater stays off and the menu item is disabled.

## Release

### Branches and versions

| Branch | What it's for |
| --- | --- |
| `main` | Where all work lands, through pull requests. The launch page is published from here. |
| `release/<major>.<minor>` | One per version line, for example `release/1.0` for 1.0.0, its previews and 1.0.x fixes. Every release tag is cut from it. |
| `fix/…`, `feat/…`, `docs/…` | Short-lived branches for pull requests into `main`. GitHub deletes them once they're merged. |
| `gh-pages` | The published launch page and `appcast.xml`. Only the workflows write to it. |

`main` and every `release/*` branch are protected: changes arrive through pull requests, CI must pass, and force pushes and deletion are blocked. Tags are `v<version>`, such as `v1.0.0` or `v1.0.0-preview.3`.

**Shipping from a release branch:**

1. **Land the work on `main`,** with a CHANGELOG entry and the notes in `release-notes/v<version>.md`.
2. **Update the release branch** with a pull request from a branch that merges `main` into it. Don't open the pull request from `main` itself. A release branch only accepts a pull request whose branch already contains its newest commit, and `main` never gets the merge commits made on the release branch.

   ```bash
   git fetch origin
   git switch -c chore/release-1.0-preview-6 origin/release/1.0
   git merge --no-ff origin/main -m "Merge main into release/1.0 for v1.0.0-preview.6"
   git push -u origin chore/release-1.0-preview-6
   ```

   Open a pull request from that branch into `release/1.0`. Once CI passes, merge it with **Create a merge commit**. If `main` has already moved on to the next version line, start the branch the same way, but cherry-pick just the fix instead of merging `main`.
3. **Tag the head of the release branch:**

   ```bash
   git fetch origin
   git tag -a v1.0.0-preview.3 -m "NotchDeck 1.0.0-preview.3" origin/release/1.0
   git push origin v1.0.0-preview.3
   ```

**Starting a new version line:** bump [VERSION](VERSION) on `main`, then create its branch from `main`. The branch rules apply to it straight away:

```bash
git push origin origin/main:refs/heads/release/1.1
```

**Two checks guard every release.** [release.yml](.github/workflows/release.yml) refuses:

- **A tag that isn't on its version's release branch,** for example a 1.0 tag that isn't on `release/1.0`.
- **A build number that isn't higher than every build already in the appcast.**

Sparkle offers whichever update has the highest build number (`CFBundleVersion`, the git commit count), whatever its version. So only the newest version line receives updates.

### Building and publishing

1. **One-time setup:** install a *Developer ID Application* certificate, then store notarization credentials:

   ```bash
   xcrun notarytool store-credentials notchdeck --apple-id <apple-id> --team-id <TEAMID>
   ```

2. **Version:** bump [VERSION](VERSION) and add a [CHANGELOG](CHANGELOG.md) entry. For the release page and Sparkle's update window, write notes for people installing the app in `release-notes/v<version>.md` (see [release-notes/](release-notes/)). Without that file, the workflow uses the CHANGELOG section.
3. **Build:**

   ```bash
   NOTARY_PROFILE=notchdeck make release
   ```

   This produces `build/NotchDeck-<version>.dmg`. It's signed with the hardened runtime and a secure timestamp, notarized, stapled, and checked with `spctl`. The build number is the git commit count.

4. **Or let CI do it:** push a tag `v<version>` from the release branch (see [Branches and versions](#branches-and-versions)). [.github/workflows/release.yml](.github/workflows/release.yml) builds, notarizes and publishes the DMG to a GitHub release, signs it for Sparkle, and adds it to the appcast on GitHub Pages. It needs the repository secrets listed at the top of that file. To upload them all at once, export the Developer ID certificate from Keychain Access as a `.p12`, then run:

   ```bash
   Scripts/set-release-secrets.sh DeveloperID.p12 AuthKey_<KEYID>.p8 <issuer-id>
   ```

5. **Preview releases, before a Developer ID exists:** push a tag `v<version>-preview.<n>` from the release branch, for example `v1.0.0-preview.3`. The workflow builds an ad-hoc signed DMG, publishes it as a GitHub prerelease, and adds it to the appcast. It isn't notarized, so the first time people open it macOS blocks it until they click **Open Anyway** in System Settings › Privacy & Security. Only `SPARKLE_ED_PRIVATE_KEY` is needed. Once a full release exists, preview tags are refused, so nobody gets updated from a notarized build to a preview. Previews update to later full releases in place. To build one locally:

   ```bash
   MARKETING_VERSION=1.0.0-preview.1 ./build.sh --preview
   ```

**Distribution is direct download (Developer ID), not the Mac App Store.** The App Sandbox would block controlling other apps, media keys and the Lock Screen call.

### In-app updates

NotchDeck uses [Sparkle 2](https://sparkle-project.org). Installed copies read an appcast (`appcast.xml`) on GitHub Pages and download the DMG from GitHub Releases. Sparkle installs an update only if its EdDSA signature verifies with the public key built into the app.

**One-time setup:**

1. **Make the key pair.** Sparkle's tools come with the package (`swift package resolve` fetches them):

   ```bash
   .build/artifacts/sparkle/Sparkle/bin/generate_keys
   ```

   This stores the private key in your login keychain and prints the public key. Put the public key in `SUPublicEDKey` in [Resources/Info.plist](Resources/Info.plist). The public key is safe to commit.

2. **Give CI the private key.** Export it, store the file's single line as the repository secret `SPARKLE_ED_PRIVATE_KEY`, then delete the file:

   ```bash
   .build/artifacts/sparkle/Sparkle/bin/generate_keys -x sparkle-private-key.txt
   ```

   The private key never goes in the repository (`.gitignore` covers `sparkle-private-key*`). Keep a backup, for example in a password manager. Without it you can't ship updates to existing installs.

3. **Point the app at the feed.** Set `SUFeedURL` in [Resources/Info.plist](Resources/Info.plist) to `https://<owner>.github.io/<repo>/appcast.xml`.

4. **Turn on GitHub Pages:** Settings › Pages › Deploy from a branch › `gh-pages`, `/ (root)`. The first release creates that branch.

Until steps 1 and 3 are done, the updater stays off and `make release` refuses to build.

**Each release:** the workflow signs the stapled DMG with `sign_update`, then runs [Scripts/appcast.swift](Scripts/appcast.swift). The script checks the signature against the app's public key, so a mismatched key fails the run before anything is published. It then adds the release to `appcast.xml` with the CHANGELOG notes, publishes the GitHub release, and pushes the appcast to `gh-pages`.

**Releasing by hand:** after `make release`, sign the DMG with the key in your keychain and add it to a checkout of the `gh-pages` branch:

```bash
SIGNATURE="$(.build/artifacts/sparkle/Sparkle/bin/sign_update -p build/NotchDeck-<version>.dmg)"
swift Scripts/appcast.swift --appcast <gh-pages checkout>/appcast.xml --app build/NotchDeck.app \
  --archive build/NotchDeck-<version>.dmg --signature "$SIGNATURE" \
  --url https://github.com/<owner>/<repo>/releases/download/v<version>/NotchDeck-<version>.dmg
```

Upload the DMG to the release before you push the appcast.

**Build numbers:** Sparkle orders releases by `CFBundleVersion`, the git commit count of the tagged commit, not by version. The release workflow refuses a build that isn't higher than the newest one in the appcast (see [Branches and versions](#branches-and-versions)).

### Launch page

The website lives in [site/](site/) (HTML, CSS and JS; type is the system font, so there are no web fonts). [Scripts/build-site.sh](Scripts/build-site.sh) adds the icon and the link-preview picture. The notch on the page is a working HTML model of the app's, so change it when the app's tabs or pop-ups change. On every push to `main` that touches them, [.github/workflows/site.yml](.github/workflows/site.yml) publishes the result to the `gh-pages` branch. That branch also holds `appcast.xml`, which the site workflow leaves alone. To preview it locally, run `make site` and serve `build/site`.

## Project layout

```
Sources/NotchDeck/
  Notch/       NotchPanel (borderless, above the menu bar, every Space), NotchWindowController (geometry,
               hover/drag/click logic), NotchModel, NotchShape, MeltDriver (reversible melt runs)
  Views/       NotchRootView, one file per tab, Melt (liquid outline + light), Glass (materials, rim light),
               SettingsView, Components (design tokens)
  Services/    Media, Apps, Camera, AirDrop, Shelf, Clipboard, Timer, SystemStats, QuickActions, Permissions,
               HotKey, LoginItem, AppleScript, Log, UpdateController (Sparkle), Power, Calendar, Bluetooth,
               ImageConverter; Agents/ (Claude Code status, permission requests, settings editor)
  DebugSnapshot.swift   debug builds only: render every state to PNG
Sources/NotchDeckHook/  notchdeck-hook, the helper Claude Code runs; bundled in the app
Sources/AgentWire/      The messages and socket the app and the helper share
Tests/NotchDeckTests/   Swift Testing suites: melt timelines, driver reversals, liquid outline, model, timer,
                        now playing, clipboard detection, AirDrop, battery, pointer light, update configuration
Resources/     Info.plist, NotchDeck.entitlements (hardened runtime), PrivacyInfo.xcprivacy
Scripts/       make-icon.swift (draws the app icon); appcast.swift (adds a release to the Sparkle appcast);
               build-site.sh (builds the launch page); dev/ helper scripts
site/          Launch page, published to GitHub Pages
design/        Copy of the design canvas (see design/README.md)
media/         App-rendered snapshots, melt keyframes, app icon (see media/README.md)
marketing/     LaunchVideoScript.md (60-second launch film)
build.sh       Build, embed and sign Sparkle, package, notarize · Makefile wraps it · VERSION is the single
               version source
```

## Known limitations

- **Now playing:** supports Music and Spotify in full detail. Since macOS 15.4, apps can't read system-wide now-playing info, so for other players the tile shows only which app is playing, and play/pause uses the media key.
- **Lock Screen:** uses a private login-framework call, and falls back to sleeping the display. This is one reason the app isn't Mac App Store–compatible.
- **Clipboard history:** records plain text and images (PNG and TIFF), up to 10 images at a time. Formatting, and other kinds of content such as PDFs, aren't kept.
