#!/usr/bin/env bash
# Signs the exported Mac app. Apple silicon runs nothing unsigned, so without
# an Apple Developer account the signature is ad hoc: it identifies nobody, and
# players have to allow the app once (see the player readme).
#
# With an account, set these (repository secrets of the same names in CI):
#   MACOS_SIGN_IDENTITY         "Developer ID Application: ..."
#   MACOS_CERTIFICATE           that certificate and its key, a .p12 in base64
#   MACOS_CERTIFICATE_PASSWORD  the .p12's password
# and to have Apple notarise the app, which ends the warning:
#   MACOS_NOTARY_APPLE_ID, MACOS_NOTARY_TEAM_ID, MACOS_NOTARY_PASSWORD
# The ad hoc way is what CI runs; the rest has never been tried.
#
# usage: scripts/sign-macos.sh APP
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

APP=${1:?usage: sign-macos.sh APP}
IDENTITY=${MACOS_SIGN_IDENTITY:-}

if [[ -z $IDENTITY ]]; then
    codesign --force --deep -s - "$APP"
    codesign --verify --deep --strict "$APP"
    exit 0
fi

work=$(mktemp -d)
keychain="$work/signing.keychain-db"
before=$(security list-keychains -d user | tr -d '"')
clean_up() {
    # shellcheck disable=SC2086  # one path a word
    security list-keychains -d user -s $before
    security delete-keychain "$keychain" 2>/dev/null || true
    rm -rf "$work"
}
trap clean_up EXIT
if [[ -n ${MACOS_CERTIFICATE:-} ]]; then
    password=$(uuidgen)
    printf '%s' "$MACOS_CERTIFICATE" | base64 -D > "$work/certificate.p12"
    security create-keychain -p "$password" "$keychain"
    security unlock-keychain -p "$password" "$keychain"
    security import "$work/certificate.p12" -k "$keychain" -P "${MACOS_CERTIFICATE_PASSWORD:-}" -T /usr/bin/codesign
    security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
    # shellcheck disable=SC2086
    security list-keychains -d user -s "$keychain" $before
fi
# Inside out, with the hardened runtime that notarising asks for.
for part in "$APP"/Contents/Frameworks/*.dylib "$APP"; do
    codesign --force --options runtime --timestamp -s "$IDENTITY" "$part"
done
codesign --verify --deep --strict "$APP"

if [[ -n ${MACOS_NOTARY_APPLE_ID:-} ]]; then
    ditto -c -k --keepParent "$APP" "$work/app.zip"
    xcrun notarytool submit "$work/app.zip" --wait --apple-id "$MACOS_NOTARY_APPLE_ID" \
        --team-id "$MACOS_NOTARY_TEAM_ID" --password "$MACOS_NOTARY_PASSWORD"
    xcrun stapler staple "$APP"
fi
