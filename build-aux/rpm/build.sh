#!/bin/bash
# Genera dist/iapdeck-<versión>-1.fcNN.noarch.rpm. Ejecutar en Fedora, con:
#   sudo dnf install rpm-build && sudo dnf builddep build-aux/rpm/iapdeck.spec
# Uso: build-aux/rpm/build.sh [carpeta de destino]
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="$(realpath -m "${1:-dist}")"
VERSION="$(sed -n 's/^__version__ = "\(.*\)"/\1/p' iapdeck/__init__.py)"
TOP="$(mktemp -d)"
trap 'rm -rf "$TOP"' EXIT
mkdir -p "$TOP"/{SOURCES,SPECS} "$OUT"
sed "s/@VERSION@/$VERSION/" build-aux/rpm/iapdeck.spec > "$TOP/SPECS/iapdeck.spec"
tar czf "$TOP/SOURCES/iapdeck-$VERSION.tar.gz" --exclude=__pycache__ --transform "s,^,iapdeck-$VERSION/," \
    iapdeck data meson.build meson_options.txt LICENSE.txt README.md README.en.md
rpmbuild -bb --define "_topdir $TOP" "$TOP/SPECS/iapdeck.spec"
cp "$TOP"/RPMS/noarch/*.rpm "$OUT/"
ls -la "$OUT"/*.rpm
