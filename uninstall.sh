#!/bin/bash
# Removes the "HP 5MP HD" virtual camera: LaunchAgent, system extension, app. Run as your normal user.
set -uo pipefail
APP=/Applications/HP5MPHD.app
LABEL=com.hp5mphd.vcam
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"
EXT_ID=com.hp5mphd.vcam.camera
[ "$(id -u)" != 0 ] || { echo "Run this as your normal user, not with sudo."; exit 1; }

echo "1/4 stopping the menu-bar app and removing the LaunchAgent"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$AGENT"
osascript -e 'tell application id "com.hp5mphd.vcam" to quit' 2>/dev/null || true

echo "2/4 deactivating the camera extension (macOS may ask for approval or a restart to finish)"
if [ -x "$APP/Contents/MacOS/HP5MPHD" ]; then
  "$APP/Contents/MacOS/HP5MPHD" --deactivate || echo "  deactivation request failed (see message); trying the fallback below"
fi
if systemextensionsctl list 2>/dev/null | grep -q "$EXT_ID"; then
  echo "  extension is still listed; trying: sudo systemextensionsctl uninstall - $EXT_ID"
  sudo systemextensionsctl uninstall - "$EXT_ID" || echo "  fallback failed (it needs SIP developer relaxations); a reboot after step 3 usually finishes the removal"
fi

echo "3/4 removing the app (sudo)"
sudo rm -rf "$APP"

echo "4/4 resetting the camera permission entry"
tccutil reset Camera "$LABEL" >/dev/null 2>&1 || true
rm -rf "$HOME/Library/Preferences/$LABEL.plist" 2>/dev/null || true

systemextensionsctl list 2>/dev/null | grep -i hp5mphd || echo "No HP5MPHD extension listed. Removed."
echo "If an app still shows \"HP 5MP HD\", quit and reopen it (or reboot once)."
