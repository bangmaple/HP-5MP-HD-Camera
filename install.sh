#!/bin/bash
# Installs the "HP 5MP HD" virtual camera. Run as your normal user (it asks for sudo only for the /Applications copy).
#   ./install.sh                 normal install
#   DEV_MODE=1 ./install.sh      also runs `sudo systemextensionsctl developer on` first (only needed if activation is refused)
set -euo pipefail
cd "$(dirname "$0")"
APP=/Applications/HP5MPHD.app
LABEL=com.hp5mphd.vcam
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"
EXT_ID=com.hp5mphd.vcam.camera

[ "$(id -u)" != 0 ] || { echo "Run this as your normal user, not with sudo."; exit 1; }
[ -d HP5MPHD.app ] || { echo "HP5MPHD.app not found next to this script (run ./build.sh first)."; exit 1; }

echo "1/6 verifying checksums"
grep ' HP5MPHD.app/' SHA256SUMS | shasum -a 256 -c >/dev/null || { echo "Checksum mismatch: the app was modified after SHA256SUMS was made (rebuild, or regenerate SHA256SUMS)."; exit 1; }
codesign --verify --deep --strict HP5MPHD.app

echo "2/6 copying to /Applications (sudo; macOS only lets apps in /Applications activate system extensions)"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
sudo rm -rf "$APP"
sudo ditto HP5MPHD.app "$APP"
sudo chown -R root:wheel "$APP"

if [ "${DEV_MODE:-0}" = 1 ]; then
  echo "3/6 enabling system-extension developer mode (sudo)."
  echo "    Developer mode lets macOS load system extensions that are not notarized / not from a developer team and"
  echo "    that live outside the normal approval flow. It stays on until you run: sudo systemextensionsctl developer off"
  sudo systemextensionsctl developer on
else
  echo "3/6 developer mode: skipped (not needed when the app is in /Applications; re-run with DEV_MODE=1 if activation is refused)"
fi

echo "4/6 activating the camera extension"
echo "    macOS will ask you to approve it: System Settings > General > Login Items & Extensions > Camera Extensions"
echo "    (or Privacy & Security). Turn on \"HP 5MP HD\". This command waits up to 10 minutes."
"$APP/Contents/MacOS/HP5MPHD" --activate || {
  echo "Activation failed. See the message above; common fixes are in README.md (Troubleshooting)."; exit 1; }

echo "5/6 installing the menu-bar app LaunchAgent"
mkdir -p "$HOME/Library/LaunchAgents"
cp LaunchAgent.plist.in "$AGENT"
launchctl bootstrap "gui/$(id -u)" "$AGENT"
echo "    macOS will ask once for Camera access for HP5MPHD: click OK."

echo "6/6 status"
"$APP/Contents/MacOS/HP5MPHD" --status || true
systemextensionsctl list 2>/dev/null | grep -i hp5mphd || true
echo
echo "Done. Open FaceTime / Photo Booth / a browser camera test and pick \"HP 5MP HD\"."
echo "Logs: log stream --predicate 'process == \"HP5MPHD\" OR process == \"$EXT_ID\"'"
