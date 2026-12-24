#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
app="build/Calendar Notifier.app"
installed="$HOME/Applications/Calendar Notifier.app"

swift test
swift build -c release
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/AppIcon.iconset
cp Info.plist "$app/Contents/"
cp "$(swift build -c release --show-bin-path)/CalendarNotifier" "$app/Contents/MacOS/"
cp assets/calendar.svg assets/github.svg "$app/Contents/Resources/"
swift scripts/make-icon.swift assets/calendar.svg build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"

pkill -x CalendarNotifier || true
while pgrep -xq CalendarNotifier; do sleep 0.2; done
mkdir -p "$HOME/Applications"
rm -rf "$installed"
mv "$app" "$installed"
open "$installed"
echo "Installed. Look for the calendar icon in the menu bar."
