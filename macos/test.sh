#!/bin/sh
# Tests del núcleo y de la app. Ver IAPDeckCore/test.sh sobre el plugin de macros.
set -e
cd "$(dirname "$0")"
./IAPDeckCore/test.sh
DEV="$(xcode-select -p 2>/dev/null || true)"
PLUGIN="$DEV/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
case "$DEV" in
  *CommandLineTools*)
    if [ -f "$PLUGIN" ]; then
      exec swift test -Xswiftc -load-plugin-library -Xswiftc "$PLUGIN" "$@"
    fi ;;
esac
exec swift test "$@"
