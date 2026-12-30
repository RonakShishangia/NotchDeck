#!/usr/bin/env bash
# Lists every text the app shows, straight from the compiler, one JSON string per line and sorted.
#
#   Scripts/list-strings.sh          Prints the list
#   Scripts/list-strings.sh --check  Fails if a text is missing from a language, or a language has one the app no longer uses
#
# Text that holds only numbers and symbols, such as "42%", is left out: it's the same in every language.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build >/dev/null
BIN_DIR="$(swift build --show-bin-path)"
# Xcode 26 keeps the modules in a folder of their own, later versions next to the products.
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
mkdir "$OUT/strings"
git ls-files -co --deduplicate --exclude-standard 'Sources/NotchDeck/*.swift' | while read -r file; do [ -f "$file" ] && echo "$file"; done > "$OUT/files"
swiftc -c -wmo -module-name NotchDeck -swift-version 5 -parse-as-library -D DEBUG -suppress-warnings \
  -target "$(uname -m)-apple-macosx14.0" -sdk "$(xcrun --show-sdk-path)" -I "$BIN_DIR" -I "$BIN_DIR/Modules" -F "$BIN_DIR" \
  -emit-localized-strings -emit-localized-strings-path "$OUT/strings" -o "$OUT/app.o" "@$OUT/files"
swift Scripts/strings.swift "$OUT/strings" "${1:-}"
