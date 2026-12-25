#!/bin/bash
# Arguments are passed on to swift build.
set -euo pipefail

cd "$(dirname "$0")/.."
app="build/Calendar Notifier.app"
log="$(mktemp)"
trap 'cat "$log" >&2' ERR
trap 'rm -f "$log"' EXIT

echo "Building Calendar Notifier. This can take a few minutes the first time."
swift build -c release "$@" >"$log" 2>&1
: >"$log"
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/AppIcon.iconset
cp Info.plist "$app/Contents/"
# Leaves out commits that are not on main, so that a build from a branch still gets the next update.
version="1.$(git rev-list --count "$(git merge-base HEAD origin/main)")"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
cp "$(swift build -c release "$@" --show-bin-path)/CalendarNotifier" "$app/Contents/MacOS/"
cp assets/calendar.svg assets/github.svg assets/google.svg assets/update.svg "$app/Contents/Resources/"
swift scripts/make-icon.swift assets/calendar.svg build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app" 2>"$log"
