#!/bin/bash
# Installs MouseKit to /Applications. Uses the MouseKit.app next to this script (the prebuilt zip);
# otherwise builds from source, which needs Xcode. Usage: ./install.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="/Applications/MouseKit.app"
BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT

if [ -d "$HERE/MouseKit.app" ]; then
    SRC="$HERE/MouseKit.app"
else
    command -v xcodebuild >/dev/null || { echo "No prebuilt MouseKit.app here and Xcode isn't installed." >&2; exit 1; }
    echo "Building MouseKit..."
    # Quiet build; show the full log only if it fails.
    xcodebuild -project "$HERE/../MouseKit.xcodeproj" -scheme MouseKit -configuration Release \
        -derivedDataPath "$BUILD" build >"$BUILD/build.log" 2>&1 || { cat "$BUILD/build.log" >&2; echo "Build failed." >&2; exit 1; }
    SRC="$BUILD/Build/Products/Release/MouseKit.app"
    "$HERE/sign.sh" "$SRC"
fi

pkill -x MouseKit 2>/dev/null && sleep 1 || true   # replace a running copy
# A permission grant is tied to the app's signing identity. If the identity changed (ad-hoc build, or switching between
# ad-hoc and the local certificate), the old grant shows as "on" but doesn't apply. Clear it. Same identity: grant carries over.
identity() { codesign -d -r- "$1" 2>&1 | grep 'designated =>' || true; }   # ad-hoc prints it with a leading "# "
if [ "$(identity "$SRC")" != "$(identity "$DEST")" ]; then
    tccutil reset Accessibility app.mousekit.MouseKit >/dev/null 2>&1 || true
    tccutil reset ListenEvent app.mousekit.MouseKit >/dev/null 2>&1 || true
fi
rm -rf "$DEST.new"
cp -R "$SRC" "$DEST.new"   # copy first, so a failed copy never leaves the Mac without an app
xattr -dr com.apple.quarantine "$DEST.new" 2>/dev/null || true   # unsigned app: skip Gatekeeper's "can't verify" block
rm -rf "$DEST"
mv "$DEST.new" "$DEST"
echo "Installed to $DEST"

open "$DEST"
cat <<'MSG'

Last step (macOS requires you to do this by hand):
  System Settings → Privacy & Security → Accessibility → turn MouseKit on
  System Settings → Privacy & Security → Input Monitoring → turn MouseKit on (only for side buttons that send keystrokes)
Then quit and reopen MouseKit once.

To remove everything later: ./uninstall.sh
MSG
