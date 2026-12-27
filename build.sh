#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
APP="$ROOT/dist/rettangolo.app"
CONTENTS="$APP/Contents"

mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
blood build app.main -o "$CONTENTS/Resources/rettangolo-core"
MODULE_CACHE=$(mktemp -d "${TMPDIR:-/tmp}/rettangolo-swift-module-cache.XXXXXX")
trap 'rm -rf "$MODULE_CACHE"' EXIT
xcrun swiftc -module-cache-path "$MODULE_CACHE" -O "$ROOT/macos/main.swift" \
  -framework AppKit -framework ApplicationServices -framework Carbon -framework ServiceManagement \
  -o "$CONTENTS/MacOS/rettangolo"
cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>rettangolo</string>
    <key>CFBundleIdentifier</key><string>dev.rettangolo.app</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>rettangolo</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - --identifier dev.rettangolo.app \
  --requirements '=designated => identifier "dev.rettangolo.app"' "$APP"
echo "Built $APP"
