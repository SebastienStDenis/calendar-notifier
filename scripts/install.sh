#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
app="build/Calendar Notifier.app"
installed="$HOME/Applications/Calendar Notifier.app"
log="$(mktemp)"
trap 'cat "$log" >&2; echo "Calendar Notifier could not be installed." >&2' ERR
trap 'rm -f "$log"' EXIT

echo "Building Calendar Notifier. This can take a few minutes the first time."
swift build -c release >"$log" 2>&1
: >"$log"
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/AppIcon.iconset
cp Info.plist "$app/Contents/"
cp "$(swift build -c release --show-bin-path)/CalendarNotifier" "$app/Contents/MacOS/"
cp assets/calendar.svg assets/github.svg "$app/Contents/Resources/"
swift scripts/make-icon.swift assets/calendar.svg build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app" 2>"$log"

pkill -x CalendarNotifier || true
while pgrep -xq CalendarNotifier; do sleep 0.2; done
mkdir -p "$HOME/Applications"
rm -rf "$installed"
mv "$app" "$installed"
open "$installed"
echo "Installed. Look for the calendar icon in the menu bar."
