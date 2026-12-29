# Contributing to NotchDeck

## Setup

- **Toolchain:** Xcode 26 or later, with the command-line tools selected (`xcode-select -p`).
- **First run:** `make help` lists every command; `make run` builds and launches the app.
- **Claude Code:** [CLAUDE.md](CLAUDE.md) has the commands and rules for the repo. `.claude/settings.json` allows the routine commands, and formats each Swift file after Claude edits it. Put personal settings in `.claude/settings.local.json`, which git ignores.

The only third-party dependency is [Sparkle](https://sparkle-project.org), for in-app updates. Don't add another unless it's clearly worth its cost, and discuss it first.

## Branches

- **Where to open pull requests:** against `main`, from a short-lived branch named for the change, such as `fix/…`, `feat/…` or `docs/…`. GitHub deletes the branch once it's merged.
- **Protected branches:** `main` and every `release/*` branch. Nothing is pushed to them directly, and the "Lint, test, build" check must pass before a merge.
- **Release branches:** `release/<major>.<minor>` is where maintainers ship a version line from. See [Branches and versions](README.md#branches-and-versions).

## Before opening a pull request

Run `make check`. It runs exactly what CI runs: a strict formatting check, the translation check, the unit tests, and a full app build. Then:

- [ ] `make format` has been run (CI fails on any formatting difference).
- [ ] New logic has tests in `Tests/NotchDeckTests` (Swift Testing). Pure logic such as timelines, models and parsing should always be covered.
- [ ] UI changes: run `make snapshots` and look at the renders, and check the change against the [design canvas](https://claude.ai/artifact/YPCQph2HVVrte48gQM3ADD).
- [ ] New or changed texts are translated in every language (see [Translations](#translations)).
- [ ] User-visible changes have an entry under **Unreleased** in [CHANGELOG.md](CHANGELOG.md).
- [ ] No new permission, entitlement, network request or stored data without updating [PRIVACY.md](PRIVACY.md), `Resources/PrivacyInfo.xcprivacy` and the Settings › Permissions screen.

## Conventions

- **Concurrency:** UI-facing types are `@MainActor`. Background work goes on a dedicated serial queue (AppleScript, camera session). Hop back with `Task { @MainActor in … }`, and capture `self` weakly in long-lived callbacks.
- **Energy:** nothing should wake the Mac while the notch is idle. Prefer system notifications to polling. If a timer is unavoidable, run it only while its UI is visible and give it a `tolerance`.
- **Logging:** use `Log.<category>` (`os.Logger`), never `print` or `NSLog`. Mark values `privacy: .public` only when they can't contain user content.
- **Errors:** don't swallow failures with `try?` when the user would notice the result. Log them and, where it helps, show a pop-up or a status in Settings.
- **Accessibility:** icon-only buttons need an `accessibilityLabel` or `help`. Respect Reduce Motion and Reduce Transparency for any new animation or material.
- **Debug-only code:** wrap it in `#if DEBUG` (see `DebugSnapshot.swift`).

## Translations

The English text in the code is the key. Each language has a `Resources/<language>.lproj` folder with `Localizable.strings` (the app) and `InfoPlist.strings` (the reasons macOS shows when it asks for a permission).

- **Correct a translation:** edit the right-hand side of its line. Keep placeholders such as `%@` and `%lld`; number them (`%1$@`) if the order changes.
- **Add or change a text in the code:** SwiftUI's `Text("…")`, `Toggle("…")` and similar are picked up by themselves. Anywhere a `String` is needed, write `String(localized: "…")`. Then add the text to every `Localizable.strings`. `make strings` lists what's missing or no longer used.
- **Counts:** use `Plural`, or word the text so that it works for any number.
- **Add a language:** copy a folder, translate it, and add its code to `CFBundleLocalizations` in `Resources/Info.plist`.
- **Check that it fits:** `make snapshots LANGUAGE=de` renders the notch in that language. The notch is small, so prefer short words on buttons.
- **Right to left:** Arabic mirrors the layout. Use `.leading` and `.trailing`, symbols like `chevron.forward`, and `.alwaysLeftToRight()` for playback controls, commands and code. Give the root view of a new window `.followsReadingDirection()`.

## Releases

Maintainers: see the **Release** section of the [README](README.md).
