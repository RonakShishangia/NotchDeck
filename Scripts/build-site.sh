#!/usr/bin/env bash
# Builds the launch page into build/site (or the folder given): the HTML, CSS and JS from site/, plus
# web-sized copies of the icon and a link-preview picture from media/. .github/workflows/site.yml publishes the
# result to GitHub Pages, next to the Sparkle appcast. Needs macOS (sips).
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="${1:-build/site}"
rm -rf "$OUT"
mkdir -p "$OUT/assets"
cp -R site/. "$OUT/"

# The picture that link previews show. The page itself draws the notch in HTML.
sips -s format jpeg -s formatOptions 82 media/snapshots/5-home.png --out "$OUT/assets/og.jpg" >/dev/null
sips -z 256 256 media/icon/icon_1024.png --out "$OUT/assets/icon-256.png" >/dev/null
sips -z 64 64 media/icon/icon_1024.png --out "$OUT/assets/favicon.png" >/dev/null

echo "Launch page built in $OUT ($(du -sh "$OUT" | cut -f1))"
