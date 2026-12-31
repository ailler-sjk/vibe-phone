#!/bin/bash
# 一键构建 Mac 端「Vibe 服务.app」并打包成 DMG。
# 用法：
#   scripts/build-mac-app.sh
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" scripts/build-mac-app.sh
# 不设置 SIGN_IDENTITY 时使用 ad-hoc 签名，仅适合本机或让用户右键“打开”。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Vibe 服务"
BUILD_DIR="$ROOT/.build"
STAGE="$BUILD_DIR/dmg"
APP="$STAGE/$APP_NAME.app"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

if ! command -v xcrun >/dev/null 2>&1; then
  echo "需要先安装 Xcode Command Line Tools：xcode-select --install" >&2
  exit 1
fi

mkdir -p "$BUILD_DIR"

echo "==> 编译原生面板 VibePanel.swift"
xcrun swiftc -O -swift-version 5 -parse-as-library "$ROOT/VibePanel.swift" -o "$BUILD_DIR/VibeService"

echo "==> 预编译内置 helper"
xcrun swiftc -O "$ROOT/MacApps.swift" -o "$BUILD_DIR/vibe-mac-apps"
xcrun swiftc -O "$ROOT/QR.swift" -o "$BUILD_DIR/vibe-qr"

echo "==> 组装 App"
rm -rf "$STAGE"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/.build"
cp "$ROOT/mac/Info.plist" "$APP/Contents/Info.plist"
cp "$BUILD_DIR/VibeService" "$APP/Contents/MacOS/VibeService"
cp "$ROOT/server.py" "$ROOT/connect.html" "$ROOT/index.html" "$ROOT/MacApps.swift" "$ROOT/QR.swift" "$APP/Contents/Resources/"
cp "$BUILD_DIR/vibe-mac-apps" "$BUILD_DIR/vibe-qr" "$APP/Contents/Resources/.build/"
if [ -f "$ROOT/mac-icon/AppIcon.icns" ]; then
  cp "$ROOT/mac-icon/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "==> 签名：$SIGN_IDENTITY"
codesign --force --deep --sign "$SIGN_IDENTITY" "$APP"

echo "==> 生成 DMG"
rm -f "$ROOT/VibeMacService.dmg"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$ROOT/VibeMacService.dmg" >/dev/null
hdiutil verify "$ROOT/VibeMacService.dmg" >/dev/null
echo "完成：$ROOT/VibeMacService.dmg"
