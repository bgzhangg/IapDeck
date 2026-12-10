#!/bin/sh
# Compila IAP Deck y genera «build/IAP Deck.app» (firma local ad hoc, sin sandbox).
# Uso: scripts/build-app.sh [release|debug]
set -e
cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
swift build -c "$CONFIG" --product IAPDeck
BIN="$(swift build -c "$CONFIG" --show-bin-path)/IAPDeck"
APP="build/IAP Deck.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/IAP Deck"
cp Support/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" >/dev/null
echo "$PWD/$APP"
