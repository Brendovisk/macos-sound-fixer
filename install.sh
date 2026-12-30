#!/bin/bash
# Builds Sound Fixer.app, installs it, and starts it now and at every login.
set -euo pipefail
cd "$(dirname "$0")"
LABEL=local.macos-sound-fixer
APP="/Applications/Sound Fixer.app"
BIN="$APP/Contents/MacOS/macos-sound-fixer"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
BUILD="build/Sound Fixer.app"

rm -rf "$BUILD" build/AppIcon.iconset
mkdir -p "$BUILD/Contents/MacOS" "$BUILD/Contents/Resources" "$HOME/Library/LaunchAgents"
swiftc -O -swift-version 5 main.swift -o "$BUILD/Contents/MacOS/macos-sound-fixer"
swift make-icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$BUILD/Contents/Resources/AppIcon.icns"
cp Info.plist "$BUILD/Contents/Info.plist"
codesign --force --sign - "$BUILD"

# Stop the running copy, whether launchd started it or it was opened by hand.
if launchctl print "gui/$UID/$LABEL" >/dev/null 2>&1; then
  launchctl bootout "gui/$UID/$LABEL"
fi
pkill -U "$UID" -f "^$BIN" || true
sleep 1

rm -rf "$APP"
cp -R "$BUILD" "$APP"
rm -rf "$BUILD"   # keep a single copy for Spotlight to find

cat > "$PLIST" <<PLIST_END
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$BIN</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLIST_END
plutil -lint "$PLIST"
launchctl bootstrap "gui/$UID" "$PLIST"
echo "Installed and running."
