#!/bin/zsh
# Builds "build/Task Tracker.app". With --install, also copies it to /Applications.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Task Tracker.app"

swift build -c release --product TaskTracker
BIN="$(swift build -c release --show-bin-path)/TaskTracker"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/TaskTracker"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns Resources/MenuBarIcon.pdf "$APP/Contents/Resources/"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict "$APP"
echo "Built: $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x TaskTracker 2>/dev/null || true
  for _ in {1..20}; do pgrep -x TaskTracker >/dev/null || break; sleep 0.2; done
  rm -rf "/Applications/Task Tracker.app"
  cp -R "$APP" "/Applications/Task Tracker.app"
  echo "Installed: /Applications/Task Tracker.app"
  open "/Applications/Task Tracker.app"
fi
