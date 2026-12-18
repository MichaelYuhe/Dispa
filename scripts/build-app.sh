#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "Building Dispa (release)..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/Dispa"
APP_DIR="$ROOT_DIR/build/Dispa.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/Dispa"
chmod +x "$MACOS_DIR/Dispa"

ICON_TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$ICON_TMP_DIR"' EXIT
ICONSET_DIR="$ICON_TMP_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
if swift - "$ICONSET_DIR" << 'SWIFT'
import AppKit

let outDir = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (px, name) in sizes {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { continue }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(x: 0, y: 0, width: px, height: px)
    let inset = CGFloat(px) * 0.08
    let bgRect = rect.insetBy(dx: inset, dy: inset)
    let radius = CGFloat(px) * 0.22
    let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: radius, yRadius: radius)

    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.22, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.12, alpha: 1.0)
    )
    gradient?.draw(in: bgPath, angle: -90)

    NSColor(calibratedWhite: 1.0, alpha: 0.14).setStroke()
    bgPath.lineWidth = max(1, CGFloat(px) * 0.015)
    bgPath.stroke()

    let cx = CGFloat(px) * 0.5
    let cy = CGFloat(px) * 0.5
    let r = CGFloat(px) * 0.22
    let strokeW = max(1.5, CGFloat(px) * 0.042)

    NSColor.white.setStroke()
    let circle = NSBezierPath(ovalIn: NSRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
    circle.lineWidth = strokeW
    circle.stroke()

    let tickInner = r * 0.55
    let tickOuter = r * 1.45
    let lines: [(NSPoint, NSPoint)] = [
        (NSPoint(x: cx - tickOuter, y: cy), NSPoint(x: cx - tickInner, y: cy)),
        (NSPoint(x: cx + tickInner, y: cy), NSPoint(x: cx + tickOuter, y: cy)),
        (NSPoint(x: cx, y: cy - tickOuter), NSPoint(x: cx, y: cy - tickInner)),
        (NSPoint(x: cx, y: cy + tickInner), NSPoint(x: cx, y: cy + tickOuter))
    ]
    for (start, end) in lines {
        let p = NSBezierPath()
        p.move(to: start)
        p.line(to: end)
        p.lineWidth = strokeW
        p.lineCapStyle = .round
        p.stroke()
    }

    NSGraphicsContext.restoreGraphicsState()
    if let data = rep.representation(using: .png, properties: [:]) {
        try? data.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
    }
}
SWIFT
then
    iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns" || true
fi

cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Dispa</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.yuhangx.DisplayAlign</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Dispa</string>
    <key>CFBundleDisplayName</key>
    <string>Dispa</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

codesign --force --deep --options runtime --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "Built app bundle: $APP_DIR"
