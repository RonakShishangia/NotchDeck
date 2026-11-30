# Release notes

One Markdown file per release, named after its tag: `v1.0.0.md`, `v1.0.0-preview.1.md`.

[.github/workflows/release.yml](../.github/workflows/release.yml) puts the file in two places: the GitHub release page, and Sparkle's update window in the app. Without a file, it falls back to the matching [CHANGELOG](../CHANGELOG.md) section.

Write these for people using NotchDeck, not for contributors:
- Put what's new first, because it's what the update window shows first.
- Name features as they appear in the app.
- Leave out build and pipeline changes; those belong in the CHANGELOG.
