#!/bin/bash
# Builds HP5MPHD.app (host menu-bar app + embedded camera system extension), ad-hoc signed, using only the
# Command Line Tools (no Xcode). Also builds the offline before/after tool. No sudo, nothing is installed.
#   SANDBOX=0 ./build.sh   builds the extension without the App Sandbox (fallback variant, see README)
#   VERSION=1.0.1 BUILD=2 ./build.sh   bump the version (needed when replacing an installed extension)
set -euo pipefail
cd "$(dirname "$0")"
VERSION="${VERSION:-1.0.0}"
BUILD="${BUILD:-1}"
SANDBOX="${SANDBOX:-1}"
SRC=src
OUT=build
APP="$OUT/HP5MPHD.app"
EXT_ID=com.hp5mphd.vcam.camera
EXT="$APP/Contents/Library/SystemExtensions/$EXT_ID.systemextension"
TARGET=x86_64-apple-macos14.0
SWIFTC=(swiftc -swift-version 5 -O -target "$TARGET" -sdk "$(xcrun --show-sdk-path)")

rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$EXT/Contents/MacOS"

echo "== extension"
"${SWIFTC[@]}" -module-name HPCamExtension -o "$EXT/Contents/MacOS/$EXT_ID" \
    $SRC/Common/Shared.swift $SRC/Extension/*.swift
sed -e "s/@VERSION@/$VERSION/g" -e "s/@BUILD@/$BUILD/g" $SRC/resources/Extension-Info.plist > "$EXT/Contents/Info.plist"

echo "== host app"
"${SWIFTC[@]}" -module-name HP5MPHD -o "$APP/Contents/MacOS/HP5MPHD" \
    $SRC/Common/*.swift $SRC/App/*.swift
sed -e "s/@VERSION@/$VERSION/g" -e "s/@BUILD@/$BUILD/g" $SRC/resources/App-Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "== offline tool"
"${SWIFTC[@]}" -module-name hpcam_offline -o "$OUT/hpcam-offline" \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker $SRC/resources/Offline-Info.plist \
    $SRC/Common/Shared.swift $SRC/Common/Pipeline.swift $SRC/Common/CameraCapture.swift $SRC/Offline/main.swift

echo "== sign (ad-hoc)"
if [ "$SANDBOX" = "0" ]; then EXT_ENT=$SRC/resources/Extension-nosandbox.entitlements; else EXT_ENT=$SRC/resources/Extension.entitlements; fi
codesign --force --sign - --timestamp=none --identifier "$EXT_ID" --entitlements "$EXT_ENT" "$EXT"
# App: explicit identifier-based designated requirement. The ad-hoc default is the cdhash, so every rebuild
# looked like a different app to TCC and the Camera grant came back "denied".
codesign --force --sign - --timestamp=none --identifier com.hp5mphd.vcam -r="designated => identifier \"com.hp5mphd.vcam\"" --entitlements $SRC/resources/App.entitlements "$APP"
codesign --force --sign - --timestamp=none --identifier com.hp5mphd.vcam.offline "$OUT/hpcam-offline"
codesign --verify --deep --strict "$APP"

# Final artefacts next to the scripts.
rm -rf HP5MPHD.app hpcam-offline
cp -R "$APP" HP5MPHD.app
cp "$OUT/hpcam-offline" hpcam-offline
cp $SRC/resources/LaunchAgent.plist.in LaunchAgent.plist.in
# Checksums of the app, tools, scripts and sources (install.sh verifies the app lines).
{ find HP5MPHD.app -type f; echo hpcam-offline; echo build.sh; echo install.sh; echo uninstall.sh; echo LaunchAgent.plist.in; find src -type f; } | LC_ALL=C sort | while read -r f; do shasum -a 256 "$f"; done > SHA256SUMS
echo "built HP5MPHD.app $VERSION ($BUILD) sandbox=$SANDBOX"
