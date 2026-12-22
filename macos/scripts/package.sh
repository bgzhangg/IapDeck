#!/bin/sh
# Genera «dist/IAP-Deck-<versión>-macOS.zip», listo para compartir: app universal
# (Apple Silicon e Intel) con LEEME.txt. La firma es ad hoc: ver LEEME.txt.
# Uso: scripts/package.sh
set -e
cd "$(dirname "$0")/.."
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Support/Info.plist)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
DIR="$STAGE/IAP Deck $VERSION"
mkdir -p "$DIR" dist

ARCHS="arm64 x86_64" OUT="$DIR" scripts/build-app.sh release >/dev/null
cp Support/LEEME.txt "$DIR/LEEME.txt"
FOUND="$(lipo -archs "$DIR/IAP Deck.app/Contents/MacOS/IAP Deck")"
for arch in arm64 x86_64; do
    case " $FOUND " in *" $arch "*) ;; *) echo "Falta la arquitectura $arch (hay: $FOUND)" >&2; exit 1 ;; esac
done
codesign --verify --deep --strict "$DIR/IAP Deck.app"

ZIP="dist/IAP-Deck-$VERSION-macOS.zip"
rm -f "$ZIP"
ditto -c -k --norsrc --keepParent "$DIR" "$ZIP"
echo "$PWD/$ZIP"
shasum -a 256 "$ZIP" | cut -d' ' -f1
