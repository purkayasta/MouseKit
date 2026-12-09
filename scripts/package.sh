#!/bin/bash
# Builds an Apple silicon Release MouseKit.app and zips it with the install/uninstall scripts into dist/MouseKit.zip.
# Hand that zip to anyone: unzip, run ./install.sh. No Xcode needed on their Mac. Usage: scripts/package.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/dist"
BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT

xcodebuild -project "$ROOT/MouseKit.xcodeproj" -scheme MouseKit -configuration Release \
    -derivedDataPath "$BUILD" ARCHS=arm64 build -quiet

rm -rf "$OUT"; mkdir -p "$OUT/MouseKit"
cp -R "$BUILD/Build/Products/Release/MouseKit.app" "$OUT/MouseKit/"
BIN="$OUT/MouseKit/MouseKit.app/Contents/MacOS/MouseKit"
# Drop debug info: it carries the build machine's source paths (your account name) and temp folders. Must come before signing.
strip -S -x "$BIN" 2>/dev/null
if grep -aqF "$HOME/" "$BIN"; then echo "Refusing to package: the binary still contains $HOME/" >&2; exit 1; fi
"$ROOT/scripts/sign.sh" "$OUT/MouseKit/MouseKit.app"
cp "$ROOT/scripts/install.sh" "$ROOT/scripts/uninstall.sh" "$OUT/MouseKit/"
(cd "$OUT" && ditto -c -k --keepParent MouseKit MouseKit.zip && rm -rf MouseKit)
echo "Created $OUT/MouseKit.zip"
lipo -archs "$BUILD/Build/Products/Release/MouseKit.app/Contents/MacOS/MouseKit"
