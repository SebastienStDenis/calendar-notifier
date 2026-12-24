#!/bin/bash
# Usage: scripts/install.sh [path to Google client file]
set -euo pipefail

support="$HOME/Library/Application Support/Calendar Notifier"
client="$support/google-client.json"
if [ $# -gt 0 ]; then
    mkdir -p -m 700 "$support"
    install -m 600 "$1" "$client"
fi
if [ ! -f "$client" ]; then
    echo "Google client file not found. Run: scripts/install.sh path/to/client_secret.json" >&2
    exit 1
fi

cd "$(dirname "$0")/.."
app="build/Calendar Notifier.app"
installed="$HOME/Applications/Calendar Notifier.app"

swift test
swift build -c release
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/AppIcon.iconset
cp Info.plist "$app/Contents/"
# macOS can keep showing an old icon in notifications if the version stays the same.
plutil -replace CFBundleVersion -string "$(date +%y%m%d.%H%M%S)" "$app/Contents/Info.plist"
cp "$(swift build -c release --show-bin-path)/CalendarNotifier" "$app/Contents/MacOS/"
cp assets/calendar.svg "$app/Contents/Resources/"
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
