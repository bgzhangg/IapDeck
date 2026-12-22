#!/bin/sh
# Compila IAP Deck y genera «build/IAP Deck.app» (firma local ad hoc, sin sandbox).
# Uso: scripts/build-app.sh [release|debug]
# Variables: ARCHS («arm64 x86_64» para un binario universal; por defecto, la de este Mac)
#            OUT   (carpeta de destino; por defecto, build)
set -e
cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
ARCHS="${ARCHS:-$(uname -m)}"
APP="${OUT:-build}/IAP Deck.app"

BINS=""
for arch in $ARCHS; do
    # Una carpeta por arquitectura: así no se pisan entre sí.
    scratch=".build"
    [ "$arch" = "$(uname -m)" ] || scratch=".build/cross-$arch"
    set -- -c "$CONFIG" --triple "$arch-apple-macosx14.0" --scratch-path "$scratch" --product IAPDeck
    swift build "$@" >&2
    cp "$(swift build "$@" --show-bin-path)/IAPDeck" ".build/IAPDeck-$arch"
    BINS="$BINS .build/IAPDeck-$arch"
done

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create $BINS -output "$APP/Contents/MacOS/IAP Deck"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Las licencias obligan a acompañar el binario con sus avisos.
cp ../LICENSE.txt "$APP/Contents/Resources/LICENSE.txt"
cp .build/checkouts/SwiftTerm/LICENSE "$APP/Contents/Resources/LICENSE-SwiftTerm.txt"
# Sin símbolos de depuración, que llevan las rutas del Mac donde se compila.
[ "$CONFIG" = debug ] || strip -Sx "$APP/Contents/MacOS/IAP Deck" 2>/dev/null
codesign --force --sign - "$APP" >/dev/null
case "$APP" in /*) echo "$APP" ;; *) echo "$PWD/$APP" ;; esac
