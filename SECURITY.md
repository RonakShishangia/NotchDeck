# Security policy

## Supported versions

Only the latest release of the newest version line receives security fixes. Releases ship from that line's `release/<major>.<minor>` branch, currently `release/1.0`. See [Branches and versions](README.md#branches-and-versions).

## Reporting a vulnerability

Please report vulnerabilities privately, not in a public issue. Use the repository's **Security › Report a vulnerability** (GitHub private advisories), or contact the maintainers directly. Include the steps to reproduce, the impact, and the NotchDeck and macOS versions. You'll get an acknowledgement within a few working days.

## Security model

- **Code signing:** releases are signed with Developer ID, use the **hardened runtime** with a secure timestamp, and are **notarized** by Apple. Gatekeeper verifies them on first launch.
- **Preview builds** (GitHub prereleases named `-preview.<n>`) are the exception, published before a Developer ID exists:
  - **Signing:** ad-hoc signed and not notarized, so macOS asks before opening them.
  - **Library validation:** off, as in every ad-hoc build.
  - **Updates:** still EdDSA-signed and verified by Sparkle.
- **Entitlements:** only two.
  - `com.apple.security.device.camera`, for the Mirror tab.
  - `com.apple.security.automation.apple-events`, for Music, Spotify and System Events.

  Library validation stays on in releases. Only local ad-hoc builds turn it off, because they have no Team ID to match the embedded Sparkle.framework against.
- **Not sandboxed:** NotchDeck controls other apps, posts media keys and locks the screen, none of which the App Sandbox allows. It is distributed directly, not through the Mac App Store.
- **System permissions:** macOS asks before NotchDeck uses the camera, controls another app or posts media keys. Each can be revoked in System Settings › Privacy & Security.
- **Private APIs:** two, both looked up at runtime with a fallback.
  - Lock Screen calls `SACLockScreenImmediate` from the system `login` framework. If it's missing, NotchDeck sleeps the display instead.
  - The Home tile calls `responsibility_get_pid_responsible_for_pid` (libsystem) to find which app a sound-playing helper process belongs to, such as Safari for WebKit's shared audio process. It only returns a process ID. If it's missing, NotchDeck matches helpers by bundle ID, and sound from WebKit's shared process isn't shown.
- **Updates:** NotchDeck updates itself with [Sparkle 2](https://sparkle-project.org).
  - **Feed:** fetched over HTTPS from the appcast in `SUFeedURL` (GitHub Pages).
  - **Signature:** every DMG is signed with an EdDSA (Ed25519) key. Sparkle refuses an update whose signature doesn't verify with the public key built into the app (`SUPublicEDKey`), and checks the new app's Apple code signature too.
  - **Private key:** kept in the maintainer's keychain and the `SPARKLE_ED_PRIVATE_KEY` CI secret, never in the repository. Before anything is published, the release workflow checks that the signature verifies with the app's public key.
  - **Bundle:** Sparkle.framework is embedded and signed inside-out with the same Developer ID and hardened runtime, then notarized with the app.
  - **Off by default:** automatic checks run only if the user allows them (Sparkle asks on the second launch; Settings › General). Builds without a configured feed and key never start the updater.
- **Third-party code:** Sparkle is the only dependency, pinned to an exact version in `Package.resolved`.
- **Network:** NotchDeck makes two kinds of request, both over HTTPS:
  - downloading the album artwork URL that Spotify itself provides;
  - Sparkle's update check, plus the update download when the user installs one.

  There's no analytics or telemetry.
- **Stored data:** preferences, pinned app paths and Shelf file paths are kept in the app's own defaults. Clipboard history stays in memory and is never written to disk. Pinned clips are saved in `~/Library/Application Support/NotchDeck/Pins` (text in a JSON file, images as PNGs) unless Remember pinned clips is off. Copied text and images sent by AirDrop are written to temporary files in the app's temporary directory.
