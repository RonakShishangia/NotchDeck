#!/bin/sh
# Claude Code PostToolUse hook: formats a Swift file in place after Claude edits or writes it, so
# `make lint` (and CI) never fails on formatting. Reads the hook's JSON on stdin; never blocks the edit.
file="$(plutil -extract tool_input.file_path raw -o - - 2>/dev/null)" || exit 0
case "$file" in
  *.swift) ;;
  *) exit 0 ;;
esac
[ -f "$file" ] || exit 0
swift format --in-place "$file" >/dev/null 2>&1 || true
exit 0
