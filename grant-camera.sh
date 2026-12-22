#!/bin/zsh
# Grants Camera access to the HP5MPHD menu-bar app in the user TCC database.
# Why: with amfi_get_out_of_my_way=0x1, ad-hoc apps carry CS_PLATFORM_BINARY without an Apple
# signature, and tccd logs "CS_PLATFORM_BINARY set but not AppleSigned; prompt policy is Deny",
# so macOS never shows the Camera prompt. The grant is pinned to the app identifier via csreq.
# Run from Terminal (Terminal needs Full Disk Access). Undo: tccutil reset Camera com.hp5mphd.vcam
set -e
DB="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
REQ=$(mktemp)
echo 'identifier "com.hp5mphd.vcam"' | csreq -r- -b "$REQ"
HEX=$(xxd -p "$REQ" | tr -d '\n'); rm -f "$REQ"
sqlite3 "$DB" "DELETE FROM access WHERE service='kTCCServiceCamera' AND client='com.hp5mphd.vcam';
INSERT INTO access (service,client,client_type,auth_value,auth_reason,auth_version,csreq,flags,last_modified)
VALUES ('kTCCServiceCamera','com.hp5mphd.vcam',0,2,3,1,X'$HEX',0,CAST(strftime('%s','now') AS INTEGER));"
sqlite3 "$DB" "SELECT client,auth_value FROM access WHERE service='kTCCServiceCamera' AND client='com.hp5mphd.vcam';"
killall tccd 2>/dev/null || true
launchctl kickstart -k gui/$(id -u)/com.hp5mphd.vcam
echo "Granted. Reopen Photo Booth (Cmd+Q first) and pick HP 5MP HD."
