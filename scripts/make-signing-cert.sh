#!/bin/bash
# Creates a free self-signed code-signing certificate in its own keychain, so every MouseKit build has the
# same identity. macOS then keeps the Accessibility / Input Monitoring grant across rebuilds and updates.
# Safe to re-run. install.sh and package.sh use it automatically when it exists. Usage: scripts/make-signing-cert.sh
set -euo pipefail

NAME="MouseKit Local Signing"
KC="$HOME/Library/Keychains/MouseKit-signing.keychain-db"

if [ -f "$KC" ] && security find-certificate -c "$NAME" "$KC" >/dev/null 2>&1; then
    echo "Signing certificate already exists in $KC"; exit 0
fi

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
[ -f "$KC" ] || security create-keychain -p "" "$KC"
security set-keychain-settings "$KC"            # never auto-lock
security unlock-keychain -p "" "$KC"

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=$NAME" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
    -addext "keyUsage=critical,digitalSignature" -addext "extendedKeyUsage=critical,codeSigning" \
    -addext "basicConstraints=critical,CA:false" 2>/dev/null
# 3DES/SHA1 PKCS#12 because macOS's importer rejects newer defaults.
openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -out "$TMP/id.p12" -passout pass:mk \
    -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1

security import "$TMP/id.p12" -k "$KC" -P mk -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "" "$KC" >/dev/null
# Put the keychain on the search list so codesign finds it.
security list-keychains -d user -s "$KC" $(security list-keychains -d user | tr -d '"')

echo "Created '$NAME' in $KC"
echo "Sign with: codesign --force --sign \"$NAME\" --keychain \"$KC\" MouseKit.app"
