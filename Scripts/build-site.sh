#!/usr/bin/env bash
# Builds the launch page into build/site (or the folder given): the HTML, CSS, JS and font from site/,
# plus web-sized copies of the app's own renders from media/. .github/workflows/site.yml publishes the
# result to GitHub Pages, next to the Sparkle appcast. Needs macOS (sips).
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="${1:-build/site}"
rm -rf "$OUT"
mkdir -p "$OUT/assets"
cp -R site/. "$OUT/"

jpeg() { sips -s format jpeg -s formatOptions 82 "$1" --out "$2" >/dev/null; }
for png in media/snapshots/*.png media/melt/m-open-*.png; do
  jpeg "$png" "$OUT/assets/$(basename "${png%.png}").jpg"
done
sips -z 256 256 media/icon/icon_1024.png --out "$OUT/assets/icon-256.png" >/dev/null
sips -z 64 64 media/icon/icon_1024.png --out "$OUT/assets/favicon.png" >/dev/null

echo "Launch page built in $OUT ($(du -sh "$OUT" | cut -f1))"
