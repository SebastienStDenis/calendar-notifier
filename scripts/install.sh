#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
installed="$HOME/Applications/Calendar Notifier.app"
trap 'echo "Calendar Notifier could not be installed." >&2' ERR

scripts/build.sh

pkill -x CalendarNotifier || true
while pgrep -xq CalendarNotifier; do sleep 0.2; done
mkdir -p "$HOME/Applications"
rm -rf "$installed"
mv "build/Calendar Notifier.app" "$installed"
open "$installed"
echo "Installed. Look for the calendar icon in the menu bar."
