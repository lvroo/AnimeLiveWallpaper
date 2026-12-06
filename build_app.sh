#!/bin/bash
set -euo pipefail

APP_NAME="AnimeLiveWallpaper"
BUNDLE_NAME="${APP_NAME}.app"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="${SCRIPT_DIR}/build"
APP_DIR="${BUILD_DIR}/${BUNDLE_NAME}"

echo "=== 檢查 Xcode Command Line Tools ==="
if ! command -v swiftc >/dev/null 2>&1; then
    echo "找不到 swiftc，正在觸發安裝 Xcode Command Line Tools..."
    xcode-select --install || true
    echo "請先完成 Xcode Command Line Tools 安裝後，再重新執行此腳本。"
    exit 1
fi

echo "=== 清理舊建置並建立 .app 結構 ==="
rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS"
mkdir -p "${APP_DIR}/Contents/Resources"

cp "${SCRIPT_DIR}/Info.plist" "${APP_DIR}/Contents/Info.plist"

if [ -f "${SCRIPT_DIR}/AppIcon.png" ] && command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
    echo "=== 產生 AppIcon.icns 圖示 ==="
    ICONSET="${BUILD_DIR}/AppIcon.iconset"
    rm -rf "${ICONSET}"
    mkdir -p "${ICONSET}"
    sips -z 16 16     "${SCRIPT_DIR}/AppIcon.png" --out "${ICONSET}/icon_16x16.png" >/dev/null
    sips -z 32 32     "${SCRIPT_DIR}/AppIcon.png" --out "${ICONSET}/icon_16x16@2x.png" >/dev/null
    sips -z 32 32     "${SCRIPT_DIR}/AppIcon.png" --out "${ICONSET}/icon_32x32.png" >/dev/null
    sips -z 64 64     "${SCRIPT_DIR}/AppIcon.png" --out "${ICONSET}/icon_32x32@2x.png" >/dev/null
    sips -z 128 128   "${SCRIPT_DIR}/AppIcon.png" --out "${ICONSET}/icon_128x128.png" >/dev/null
    sips -z 256 256   "${SCRIPT_DIR}/AppIcon.png" --out "${ICONSET}/icon_128x128@2x.png" >/dev/null
    sips -z 256 256   "${SCRIPT_DIR}/AppIcon.png" --out "${ICONSET}/icon_256x256.png" >/dev/null
    sips -z 512 512   "${SCRIPT_DIR}/AppIcon.png" --out "${ICONSET}/icon_256x256@2x.png" >/dev/null
    sips -z 512 512   "${SCRIPT_DIR}/AppIcon.png" --out "${ICONSET}/icon_512x512.png" >/dev/null
    sips -z 1024 1024 "${SCRIPT_DIR}/AppIcon.png" --out "${ICONSET}/icon_512x512@2x.png" >/dev/null
    iconutil -c icns "${ICONSET}" -o "${APP_DIR}/Contents/Resources/AppIcon.icns"
    rm -rf "${ICONSET}"
fi

COMMON_FLAGS=(
    -Onone
    -parse-as-library
    -framework SwiftUI
    -framework AppKit
    -framework AVFoundation
    -framework AVKit
    -framework CoreGraphics
    -framework CoreMedia
    -framework IOKit
    -framework ServiceManagement
    -framework UniformTypeIdentifiers
)

BIN_X86="${BUILD_DIR}/${APP_NAME}_x86_64"
BIN_ARM="${BUILD_DIR}/${APP_NAME}_arm64"
BIN_OUT="${APP_DIR}/Contents/MacOS/${APP_NAME}"

echo "=== 編譯 Intel (x86_64) 與 Apple Silicon (arm64) 通用執行檔 ==="
swiftc -target x86_64-apple-macosx13.0 "${COMMON_FLAGS[@]}" "${SCRIPT_DIR}/Sources/"*.swift -o "${BIN_X86}"
swiftc -target arm64-apple-macosx13.0  "${COMMON_FLAGS[@]}" "${SCRIPT_DIR}/Sources/"*.swift -o "${BIN_ARM}"

echo "=== 合併為 Universal Binary (Intel + M1/M2/M3/M4 原生支援) ==="
lipo -create "${BIN_X86}" "${BIN_ARM}" -output "${BIN_OUT}"
rm -f "${BIN_X86}" "${BIN_ARM}"

echo "=== 進行本機簽章 (Ad-hoc Codesign) ==="
codesign --force --deep --sign - "${APP_DIR}"

echo ""
echo "✅ Universal Binary 建置完成！支援 Intel 與 Apple Silicon (M1+) 原生執行。"
pkill -x "${APP_NAME}" >/dev/null 2>&1 || true
sleep 0.3
open "${APP_DIR}"
