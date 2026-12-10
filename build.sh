#!/bin/bash
# Build and package Trace.app (requires only CommandLineTools, no Xcode)
# Produces a universal (arm64 + x86_64) binary so it runs on both Apple Silicon and Intel Macs.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="Trace"
BUILD_DIR="$ROOT/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
SDK_ROOT="/Library/Developer/CommandLineTools/SDKs"
TARGETS=("arm64-apple-macos15.0" "x86_64-apple-macos15.0")
BIN_DIR="$HOME/tmp/aireport_bin"
LOG="$HOME/tmp/aireport_build.log"

# 版本号唯一来源：version.env
MARKETING_VERSION="1.1.1"
BUILD_NUMBER="1"
if [ -f "$ROOT/version.env" ]; then
  # shellcheck disable=SC1091
  . "$ROOT/version.env"
fi

mkdir -p "$BUILD_DIR" "$BIN_DIR"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

# Pick the first SDK that this swiftc can actually compile against.
BUILD_SDK=""
for candidate in MacOSX26.5.sdk MacOSX26.sdk MacOSX27.0.sdk MacOSX15.4.sdk MacOSX15.sdk; do
  [ -d "${SDK_ROOT}/${candidate}" ] || continue
  if grep -q "this SDK is not supported by the compiler" "${LOG}" 2>/dev/null; then
    continue
  fi
  ok=1
  for target in "${TARGETS[@]}"; do
    if ! find "$ROOT/Sources" -name '*.swift' | sort | tr '\n' '\0' | \
        xargs -0 swiftc -parse-as-library -swift-version 5 -sdk "${SDK_ROOT}/${candidate}" \
        -target "${target}" -o "$BIN_DIR/Trace-${target%%-*}" 2>"${LOG}"; then
      ok=0
      break
    fi
  done
  if [ "$ok" = "1" ]; then
    BUILD_SDK="$candidate"
    break
  fi
  if grep -q "this SDK is not supported by the compiler" "${LOG}"; then
    continue
  fi
  echo "compile failed with SDK ${candidate}:"
  cat "${LOG}"
  exit 1
done

if [ -z "${BUILD_SDK}" ]; then
  echo "no usable SDK found, please update CommandLineTools or install Xcode"
  exit 1
fi

lipo -create \
  "$BIN_DIR/Trace-arm64" "$BIN_DIR/Trace-x86_64" \
  -output "$APP_DIR/Contents/MacOS/${APP_NAME}"

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Trace</string>
    <key>CFBundleDisplayName</key><string>Trace</string>
    <key>CFBundleExecutable</key><string>Trace</string>
    <key>CFBundleIdentifier</key><string>com.clay.trace</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${MARKETING_VERSION}</string>
    <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
    <key>CFBundleIconFile</key><string>Trace</string>
    <key>CFBundleLocalizations</key>
    <array><string>zh_CN</string><string>en</string></array>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# ---------- icon ----------
# Regenerate Resources/Trace.icns from Resources/icon.svg whenever the SVG is newer.
ICON_SRC="$ROOT/Resources/icon.svg"
ICON_ICNS="$ROOT/Resources/Trace.icns"
if [ -f "$ICON_SRC" ]; then
  if [ ! -f "$ICON_ICNS" ] || [ "$ICON_SRC" -nt "$ICON_ICNS" ]; then
    echo "==> generating Trace.icns from icon.svg"
    ICON_WORK="$BUILD_DIR/.icon_work"
    rm -rf "$ICON_WORK"
    mkdir -p "$ICON_WORK/Trace.iconset"
    sips -s format png "$ICON_SRC" --out "$ICON_WORK/master.png" >/dev/null
    sips -z 1024 1024 "$ICON_WORK/master.png" \
      --out "$ICON_WORK/Trace.iconset/icon_512x512@2x.png" >/dev/null
    for spec in \
      "icon_16x16.png:16" "icon_16x16@2x.png:32" \
      "icon_32x32.png:32" "icon_32x32@2x.png:64" \
      "icon_128x128.png:128" "icon_128x128@2x.png:256" \
      "icon_256x256.png:256" "icon_256x256@2x.png:512" \
      "icon_512x512.png:512"; do
      name="${spec%%:*}"
      size="${spec##*:}"
      sips -z "$size" "$size" "$ICON_WORK/master.png" \
        --out "$ICON_WORK/Trace.iconset/$name" >/dev/null
    done
    iconutil -c icns "$ICON_WORK/Trace.iconset" -o "$ICON_ICNS"
    rm -rf "$ICON_WORK"
  fi
fi

if [ -f "$ROOT/Resources/Trace.icns" ]; then
  cp "$ROOT/Resources/Trace.icns" "$APP_DIR/Contents/Resources/Trace.icns"
fi

codesign --force --sign - "$APP_DIR" >/dev/null 2>&1 || true

echo "build done: $APP_DIR"
echo "sdk: ${BUILD_SDK}   arch: arm64 + x86_64 (universal)"
