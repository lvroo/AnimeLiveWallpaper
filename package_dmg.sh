#!/bin/bash
set -euo pipefail

APP_NAME="AnimeLiveWallpaper"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="${SCRIPT_DIR}/build/${APP_NAME}.app"
DMG_STAGING="${SCRIPT_DIR}/build/dmg_staging"
DMG_OUT="${SCRIPT_DIR}/build/${APP_NAME}-Universal.dmg"

if [ ! -d "${APP_DIR}" ]; then
    echo "找不到 ${APP_DIR}，先為您執行 build_app.sh..."
    chmod +x "${SCRIPT_DIR}/build_app.sh"
    "${SCRIPT_DIR}/build_app.sh"
fi

echo "=== 準備 DMG 打包資料夾 (含「應用程式」捷徑) ==="
rm -rf "${DMG_STAGING}" "${DMG_OUT}"
mkdir -p "${DMG_STAGING}"
cp -R "${APP_DIR}" "${DMG_STAGING}/"
ln -s /Applications "${DMG_STAGING}/Applications"

echo "=== 封裝壓縮為 .dmg 安裝檔 ==="
hdiutil create \
    -volname "AnimeLiveWallpaper" \
    -srcfolder "${DMG_STAGING}" \
    -ov -format UDZO \
    "${DMG_OUT}"

rm -rf "${DMG_STAGING}"

echo ""
echo "✅ DMG 打包完成：${DMG_OUT}"
open -R "${DMG_OUT}"
