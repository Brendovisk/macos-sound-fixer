#!/bin/bash
# Stops Sound Fixer and removes everything install.sh added.
LABEL=local.macos-sound-fixer
APP="/Applications/Sound Fixer.app"
launchctl bootout "gui/$UID/$LABEL" 2>/dev/null
pkill -U "$UID" -f "^$APP/Contents/MacOS/macos-sound-fixer"
rm -rf "$APP"
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
defaults delete "$LABEL" 2>/dev/null
echo "Removed."
