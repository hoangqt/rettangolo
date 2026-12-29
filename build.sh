#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
case "${1:-all}" in
  all)
    BUILD_SILICON=1
    BUILD_INTEL=1
    ;;
  silicon)
    BUILD_SILICON=1
    BUILD_INTEL=0
    ;;
  intel)
    BUILD_SILICON=0
    BUILD_INTEL=1
    ;;
  *)
    echo "usage: $0 [all|silicon|intel]" >&2
    exit 2
    ;;
esac

mkdir -p "$ROOT/dist"
MODULE_CACHE=$(mktemp -d "${TMPDIR:-/tmp}/rettangolo-swift-module-cache.XXXXXX")
STAGE=$(mktemp -d "$ROOT/dist/.rettangolo-build.XXXXXX")
COMMITTING=0
SILICON_BACKED=0
SILICON_PUBLISHED=0
INTEL_BACKED=0
INTEL_PUBLISHED=0

cleanup() {
  if [ "$COMMITTING" = 1 ]; then
    if [ "$SILICON_PUBLISHED" = 1 ]; then rm -rf "$ROOT/dist/rettangolo-silicon.app"; fi
    if [ "$INTEL_PUBLISHED" = 1 ]; then rm -rf "$ROOT/dist/rettangolo-intel.app"; fi
    if [ "$SILICON_BACKED" = 1 ]; then mv "$STAGE/backup-silicon.app" "$ROOT/dist/rettangolo-silicon.app"; fi
    if [ "$INTEL_BACKED" = 1 ]; then mv "$STAGE/backup-intel.app" "$ROOT/dist/rettangolo-intel.app"; fi
  fi
  rm -rf "$MODULE_CACHE" "$STAGE"
}
trap cleanup EXIT

build_app() {
  APP_NAME=$1
  ARCH=$2
  APP="$STAGE/$APP_NAME.app"
  CONTENTS="$APP/Contents"

  mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
  xcrun clang -arch "$ARCH" -mmacosx-version-min=15.0 "$ROOT/macos/layout-core.c" \
    -O2 -o "$CONTENTS/Resources/rettangolo-core"
  xcrun swiftc -module-cache-path "$MODULE_CACHE" -target "$ARCH-apple-macosx15.0" \
    -O "$ROOT/macos/main.swift" \
    -framework AppKit -framework ApplicationServices -framework Carbon -framework ServiceManagement \
    -o "$CONTENTS/MacOS/rettangolo"
  cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>rettangolo</string>
    <key>CFBundleIdentifier</key><string>dev.rettangolo.app</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
</dict>
</plist>
PLIST
  codesign --force --sign - --identifier dev.rettangolo.app \
    --requirements '=designated => identifier "dev.rettangolo.app"' "$APP"
  echo "Built $APP"
}

if [ "$BUILD_SILICON" = 1 ]; then
  build_app rettangolo-silicon arm64
fi
if [ "$BUILD_INTEL" = 1 ]; then
  build_app rettangolo-intel x86_64
fi

# Only replace installed bundles after every requested architecture built successfully.
COMMITTING=1
if [ "$BUILD_SILICON" = 1 ]; then
  if [ -e "$ROOT/dist/rettangolo-silicon.app" ]; then
    mv "$ROOT/dist/rettangolo-silicon.app" "$STAGE/backup-silicon.app"
    SILICON_BACKED=1
  fi
  mv "$STAGE/rettangolo-silicon.app" "$ROOT/dist/rettangolo-silicon.app"
  SILICON_PUBLISHED=1
fi
if [ "$BUILD_INTEL" = 1 ]; then
  if [ -e "$ROOT/dist/rettangolo-intel.app" ]; then
    mv "$ROOT/dist/rettangolo-intel.app" "$STAGE/backup-intel.app"
    INTEL_BACKED=1
  fi
  mv "$STAGE/rettangolo-intel.app" "$ROOT/dist/rettangolo-intel.app"
  INTEL_PUBLISHED=1
fi
COMMITTING=0
