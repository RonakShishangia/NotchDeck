# NotchDeck

A macOS 14+ menu-bar app (`LSUIElement`, no Dock icon) that turns the MacBook notch into a control deck. It's a SwiftPM package with no Xcode project. [Sparkle 2](https://sparkle-project.org) is the only dependency, used for in-app updates. Read [CONTRIBUTING.md](CONTRIBUTING.md) for the code conventions. This file covers how to work in the repo.

## Commands

| Command | What it does |
| --- | --- |
| `make check` | Lint, the translation check, tests and a signed app build, exactly what CI runs. It must pass before a pull request. |
| `make format` | Formats Swift in place. `make lint` fails on any difference. The project hook already formats each Swift file you edit. |
| `make test` | `swift test` (Swift Testing, in `Tests/NotchDeckTests`). |
| `make strings` | Lists texts that are missing from a translation or no longer used. Part of `make check`. |
| `make build`, `make run` | Builds `build/NotchDeck.app`, signed locally (ad hoc without a Developer ID); `run` also launches it. |
| `make snapshots` | Renders every notch state to `build/snapshots/*.png` (debug build, no screen access needed); `LANGUAGE=de` renders another language. Look at the renders for any UI change. |
| `make site` | Builds the launch page into `build/site`. The `launch-page` preview in `.claude/launch.json` builds and serves it on port 8777. |

`make install` and `./build.sh --install` replace `/Applications/NotchDeck.app`, which is the user's own copy. Don't run them unless asked. `make release` notarizes and needs Apple credentials.

## Git, branches and releases

- **Protected branches:** `main` and every `release/*` branch. Never push to them directly. Work on `fix/…`, `feat/…` or `docs/…` branches and open a pull request into `main`.
- **Merging:** the "Lint, test, build" check must pass first. Squash-merge, and GitHub deletes the branch.
- **Shared folder:** other sessions may be using this checkout. Don't switch its branch; use `git worktree add` for branch work.
- **Release branches:** each version line ships from `release/<major>.<minor>` (now `release/1.0`). Tags `v<version>` or `v<version>-preview.<n>` are cut from it. Before tagging, bring it up to date with a pull request from a `chore/…` branch that starts at the release branch and merges `main` (create it with `git worktree add`). Then merge the pull request with a merge commit. A pull request straight from `main` is blocked: `release/*` requires the pull request's branch to be up to date with it, and `main` never gets the release branch's merge commits. The README's "Branches and versions" section has the full flow.
- **Release notes:** user-facing notes go in `release-notes/<tag>.md`. They appear on the GitHub release and in Sparkle's update window, so write them for people using the app.
- **Build numbers:** the build number is the git commit count. Sparkle offers the highest build, so the release workflow refuses a build that isn't newer than the appcast's. Never move or re-publish a released tag; ship the next preview instead.
- **Publishing is outward-facing:** merging into `main` and pushing a tag publish to the repository, the website and installed copies. Ask before you do either.

## Before calling a change done

- **Checks:** `make check` passes, and new logic has tests. Pure logic (models, parsing, timelines) should always be covered.
- **Translations:** a new or changed text needs all 19 translations in `Resources/*.lproj` (see CONTRIBUTING, "Translations").
- **CHANGELOG:** user-visible changes get an entry under **Unreleased** in [CHANGELOG.md](CHANGELOG.md).
- **Privacy:** any new permission, entitlement, network request or stored data also updates [PRIVACY.md](PRIVACY.md), `Resources/PrivacyInfo.xcprivacy` and Settings › Permissions.
- **Wording:** if the change alters what a feature does, update the README feature table and `site/index.html` too.

## Running and checking the app

- **One copy at a time:** only one NotchDeck should run. To test a build, quit the installed copy first (`pkill -x NotchDeck`), then relaunch `/Applications/NotchDeck.app` when done.
- **Open a tab:** `open -a build/NotchDeck.app "notchdeck://open?tab=clipboard&pin=1"`. The tabs are `home`, `apps`, `camera`, `shelf`, `airdrop`, `clipboard`, `tools` and, while one of its tools is on, `desk`. Close it with `notchdeck://close`. Always pass `-a build/NotchDeck.app`; otherwise macOS sends the link to the installed copy.
- **Seeing the panel:** computer-use tools can't click or capture the notch panel, because it's an `LSUIElement` panel. Capture it with `/usr/sbin/screencapture -x -R295,0,880,330 out.png`, sized for a 1470-pt-wide display, or use `make snapshots`.
- **Leave the user's Mac as you found it:** back up and restore the clipboard if a test writes to it. Restore any defaults you change, such as `clipboardEnabled` and `selectedTab` in the `app.notchdeck.NotchDeck` domain.
- **Logs:** `/usr/bin/log stream --predicate 'subsystem == "app.notchdeck.NotchDeck"'`.

## Gotchas

- **`log`:** in zsh, `log` is a shell builtin, so always write `/usr/bin/log`.
- **zsh globs:** quote glob arguments (`--include='*.swift'`), or zsh fails with "no matches found".
- **Ad-hoc signing:** ad-hoc builds use the hardened runtime, and macOS refuses to load an ad-hoc `Sparkle.framework` unless library validation is turned off. `build.sh` adds that entitlement for ad-hoc builds only. Don't add it to release builds.
- **Updates:** `Resources/Info.plist` holds the real `SUFeedURL` and `SUPublicEDKey`, so local builds check the live feed.
- **Secrets:** the Sparkle private key and the Developer ID and notary credentials live only in GitHub secrets and the maintainer's backup. Never print, read or commit them (`*.p12`, `*.p8`, `sparkle-private-key*`).
- **Claude Code hooks:** the hook must exit 0 with no output whenever anything goes wrong, and never answer "allow" without a click. The app only listens to the `notchdeck-hook` in its own bundle, so `swift run` can't receive its messages. Test settings edits on a copy (`ClaudeHooks(settingsURL:)`), never on the real `~/.claude/settings.json`.
- **Paste privacy:** reading pasteboard contents can trigger macOS's paste-privacy prompt. Judge a copy by its pasteboard types (see `ClipboardKind`) until the user acts.

## Where things are

- `Sources/NotchDeck/Notch/`: the panel window, the notch shape and the melt animation.
- `Sources/NotchDeck/Services/`: media, apps, camera, AirDrop, Shelf, Clipboard, timers, updates and logging.
- `Sources/NotchDeck/Services/Agents/`: Claude Code status and permission requests. `Sources/NotchDeckHook/` is the bundled `notchdeck-hook` that Claude Code runs, and `Sources/AgentWire/` is what both sides share.
- `Sources/NotchDeck/Views/`: the SwiftUI tabs.
- `Sources/NotchDeck/DebugSnapshot.swift`: the `--snapshot` renders.
- `Scripts/`:
  - `appcast.swift` adds a release to the Sparkle appcast.
  - `build-site.sh` builds the launch page.
  - `set-release-secrets.sh` uploads the release secrets.
- `.github/workflows/`:
  - `ci.yml`: `make check` on pull requests, `main` and `release/*`.
  - `release.yml`: runs on tag pushes.
  - `site.yml`: publishes the launch page to `gh-pages`.
- `media/snapshots/`: the renders used by the README. `media/social-preview.jpg` is the picture that links to the launch page and the repository show. `site/` is the launch page source.
