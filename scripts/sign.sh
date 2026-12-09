#!/bin/bash
# Signs an app with the local certificate from make-signing-cert.sh. Does nothing (stays ad-hoc) if it doesn't exist.
# Usage: scripts/sign.sh path/to/MouseKit.app
set -euo pipefail
NAME="MouseKit Local Signing"
KC="$HOME/Library/Keychains/MouseKit-signing.keychain-db"
if [ -f "$KC" ] && security find-certificate -c "$NAME" "$KC" >/dev/null 2>&1; then
    security unlock-keychain -p "" "$KC"
    codesign --force --sign "$NAME" --keychain "$KC" "$1"   # errors stay visible: a silent failure here would abort the install with no explanation
    echo "Signed with '$NAME'"
else
    echo "No signing certificate (run scripts/make-signing-cert.sh): using the ad-hoc signature."
fi
