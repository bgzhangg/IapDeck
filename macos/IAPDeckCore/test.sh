#!/bin/sh
# Ejecuta `swift test` del núcleo.
# Con solo Command Line Tools (sin Xcode), el plugin de macros de Swift Testing a veces
# no se encuentra al compilar; cargarlo explícitamente lo evita. Con Xcode no hace falta.
set -e
cd "$(dirname "$0")"
DEV="$(xcode-select -p 2>/dev/null || true)"
PLUGIN="$DEV/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
case "$DEV" in
  *CommandLineTools*)
    if [ -f "$PLUGIN" ]; then
      exec swift test -Xswiftc -load-plugin-library -Xswiftc "$PLUGIN" "$@"
    fi ;;
esac
exec swift test "$@"
