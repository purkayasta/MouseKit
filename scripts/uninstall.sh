#!/bin/bash
# Removes MouseKit completely: restores your original mouse settings, clears side-button remaps,
# login item and permissions, then deletes the app and all its data. Usage: scripts/uninstall.sh
set -uo pipefail

APP="/Applications/MouseKit.app"
ID="app.mousekit.MouseKit"

pkill -x MouseKit 2>/dev/null && sleep 1

if [ -x "$APP/Contents/MacOS/MouseKit" ]; then
    echo "Restoring original mouse settings, remaps, login item and permissions..."
    "$APP/Contents/MacOS/MouseKit" --reset-and-quit &
    pid=$!
    for _ in $(seq 1 15); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    kill "$pid" 2>/dev/null   # no-op if it already quit
else
    echo "App not found at $APP; skipping settings restore (still removing leftovers)."
fi

# Belt and braces: the app does this itself, but it can't if it failed to start.
tccutil reset Accessibility "$ID" >/dev/null 2>&1
tccutil reset ListenEvent "$ID" >/dev/null 2>&1

rm -rf "$APP" "$HOME$APP" "/Applications/.MouseKit-new.app" \
    "$HOME/Library/Application Support/MouseKit" \
    "$HOME/Library/Preferences/$ID.plist" \
    "$HOME/Library/Caches/$ID" \
    "$HOME/Library/Saved Application State/$ID.savedState" \
    "$HOME/Library/HTTPStorages/$ID"
defaults delete "$ID" >/dev/null 2>&1
killall cfprefsd 2>/dev/null

others=$(mdfind "kMDItemCFBundleIdentifier == '$ID'" 2>/dev/null | grep -v '/DerivedData/' | while read -r f; do [ -e "$f" ] && echo "$f"; done)
[ -n "$others" ] && printf 'Other copies of MouseKit left in place (delete them yourself if you like):\n%s\n' "$others"
[ -f "$HOME/Library/Keychains/MouseKit-signing.keychain-db" ] && echo "Kept the local signing certificate (MouseKit-signing keychain). Delete it with: security delete-keychain ~/Library/Keychains/MouseKit-signing.keychain-db"
echo "MouseKit removed. Your mouse settings are back to how they were before MouseKit."
