#!/usr/bin/env bash
# sign-release.sh — Signiert einen fertigen Build mit dem festen Zertifikat „VoiKoo Signatur“.
#
# macOS bindet Mikrofon- und Bedienungshilfen-Freigaben an dieses Zertifikat. Nur wenn jede
# Version damit signiert ist, bleiben die Freigaben bei Updates erhalten.
#
# Xcode akzeptiert ein selbst erstelltes Zertifikat nicht direkt. Deshalb wird ad-hoc gebaut
# und hier neu signiert.
#
# Aufruf: scripts/sign-release.sh <Pfad zu VoiKoo.app>

set -euo pipefail

CERT_SHA1="CE3354D089E581C97FFA0E40622EF321A564B2D3"
BUNDLE_ID="com.stefanwiggeshoff.VoiKoo"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:?Pfad zu VoiKoo.app fehlt}"

if ! security find-identity -p codesigning | grep -q "$CERT_SHA1"; then
    echo "❌  Zertifikat „VoiKoo Signatur“ fehlt im Schlüsselbund." >&2
    echo "    Nicht ad-hoc veröffentlichen: Alle Nutzer müssten die Freigaben neu erteilen." >&2
    echo "    Stattdessen VoiKoo-Signatur.p12 aus der Sicherung importieren." >&2
    exit 1
fi

codesign --force --sign "$CERT_SHA1" --options runtime --timestamp=none \
    --entitlements "$REPO/VoiKoo/VoiKoo.entitlements" "$APP"

codesign --verify --strict \
    -R="identifier \"$BUNDLE_ID\" and certificate leaf = H\"$CERT_SHA1\"" "$APP"

echo "✅  Signiert mit fester Identität: $APP"
