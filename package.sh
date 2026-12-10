#!/bin/bash
# Package Trace.app for distribution.
#
#   ./package.sh              -> ad-hoc signed zip + dmg + README (works immediately, recipient must allow the app in Gatekeeper)
#   SIGN_IDENTITY="Developer ID Application: XXX" NOTARY_PROFILE=xxx ./package.sh
#                               -> Developer ID signed, notarized and stapled, recipient can double-click and run
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="Trace"
BUILD_DIR="$ROOT/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
DIST="$ROOT/dist"
WORK="$HOME/tmp/trace_pkg"

# ---------- 1. build ----------
"$ROOT/build.sh"
[ -d "$APP_DIR" ] || { echo "build failed"; exit 1; }

# 版本号在重新编译之后再读，保证拿到的是本次构建的 Info.plist（来源 version.env）
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
  "$APP_DIR/Contents/Info.plist" 2>/dev/null || true)"
if [ -z "$VERSION" ]; then
  VERSION="$(sed -n 's/^MARKETING_VERSION=//p' "$ROOT/version.env" 2>/dev/null || true)"
fi
[ -n "$VERSION" ] || VERSION="0.0.0"

rm -rf "$WORK"
mkdir -p "$WORK"
mkdir -p "$DIST"

# ---------- 2. sign ----------
SIGN_IDENTITY="${SIGN_IDENTITY:-}"
if [ -z "$SIGN_IDENTITY" ]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
    | grep 'Developer ID Application' | head -1 | sed 's/.*"\(.*\)"/\1/' || true)"
fi

if [ -n "$SIGN_IDENTITY" ]; then
  echo "==> signing with: $SIGN_IDENTITY"
  # Sign the inner executable first, then the bundle (required for notarization).
  codesign --force --options runtime --timestamp \
    --sign "$SIGN_IDENTITY" "$APP_DIR/Contents/MacOS/$APP_NAME"
  codesign --force --options runtime --timestamp \
    --sign "$SIGN_IDENTITY" "$APP_DIR"
  codesign --verify --strict --verbose=2 "$APP_DIR"
else
  echo "==> no Developer ID identity found, using ad-hoc signature"
  codesign --force --sign - "$APP_DIR"
fi

# ---------- 3. notarize (optional, needs Developer ID + NOTARY_PROFILE) ----------
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
ZIP_PATH="$DIST/$APP_NAME-$VERSION.zip"
DMG_PATH="$DIST/$APP_NAME-$VERSION.dmg"

if [ -n "$SIGN_IDENTITY" ] && [ -n "$NOTARY_PROFILE" ]; then
  echo "==> notarizing (this can take a few minutes)..."
  rm -f "$ZIP_PATH"
  ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"
  xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP_DIR"
  echo "==> stapled"
else
  echo "==> skipping notarization (set NOTARY_PROFILE to enable)"
fi

# ---------- 4. zip ----------
rm -f "$ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

# ---------- 5. dmg ----------
DMG_STAGE="$WORK/dmg"
mkdir -p "$DMG_STAGE"
cp -R "$APP_DIR" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"
rm -f "$DMG_PATH"
hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null

# ---------- 6. instructions ----------
cat > "$DIST/安装说明.txt" <<EOF
Trace ${VERSION} · macOS 应用
=====================================

一、下载后如何打开
本应用未在 Apple 商店上架，未做付费开发者签名（Developer ID + 公证）时，
首次打开会被 macOS 安全机制拦截，属于正常现象，任选一种方式：

方式 A（推荐）：右键打开
  在「下载」文件夹里右键点击 Trace 图标 -> 选「打开」-> 弹窗中再点「打开」。
  之后可直接双击使用。

方式 B：系统设置放行
  打开「系统设置」->「隐私与安全性」-> 往下找到被拦截的提示，
  点「仍要打开」，再回到访达双击。

方式 C：命令行放行（完全跳过提示）
  把 Trace.app 拖到「应用程序」文件夹后，在终端执行：
    xattr -dr com.apple.quarantine /Applications/Trace.app
  然后双击即可。

二、系统要求
  macOS 15 (Sequoia) 或更高版本。
  同时支持 Apple Silicon (M 系列) 与 Intel Mac。

三、数据与隐私
  所有数据仅保存在本机：~/Library/Application Support/Trace/data.json
  AI 月报功能需在「设置」中自行填写 API 地址 / 模型 / 密钥，
  密钥保存在系统钥匙串，不会上传到开发者。
EOF

if [ -n "$SIGN_IDENTITY" ]; then
  echo "==> verify:"
  spctl --assess --type execute -vv "$APP_DIR" || true
fi

echo
echo "packaged:"
ls -lh "$DIST" | sed 's/^/  /'
