#!/bin/sh
# Genera Support/AppIcon.icns desde los SVG. Solo hace falta si cambia el dibujo.
# Los tamaños de 16 y 32 píxeles usan AppIcon-small.svg, con el trazo más grueso.
set -e
cd "$(dirname "$0")/.."
SET="$(mktemp -d)/AppIcon.iconset"
mkdir "$SET"
trap 'rm -rf "$(dirname "$SET")"' EXIT
swift - "$SET" <<'SWIFT'
import AppKit
let out = CommandLine.arguments[1]
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ p in [(p, 1), (p, 2)] }) {
    let px = points * scale
    let image = NSImage(contentsOfFile: px <= 32 ? "Support/AppIcon-small.svg" : "Support/AppIcon.svg")!
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name)"))
}
SWIFT
iconutil -c icns "$SET" -o Support/AppIcon.icns
echo "$PWD/Support/AppIcon.icns"
