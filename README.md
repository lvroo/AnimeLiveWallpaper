# Anime 4K Live Wallpaper (Mac Intel x86_64)-(Apple Silicon)

專為 **Intel or Apple Silicon芯片 Mac（macOS 13.0 Ventura / 14 Sonoma / 15 Sequoia）** 打造的原生 SwiftUI 動態桌布應用程式。

## 功能特色
1. **DesktopHut 動漫動態桌布瀏覽與分頁**：
   - 直接載入 `https://www.desktophut.com/category/anime-live-wallpapers`。
   - 支援「上一頁 / 下一頁」與「載入更多（`?page=2`, `?page=3`...）」瀏覽更多桌布。
   - 支援「僅 4K 桌布（3840×2160）」篩選、關鍵字搜尋與「已下載」快取列表。
2. **即時預覽與自動快取**：
   - 點擊桌布卡片即可在右側預覽 MP4 動態影片。
   - 下載後的 4K MP4 會快取於 `~/Library/Application Support/AnimeLiveWallpaper/Cache/`，重複套用免重新下載。
3. **一鍵設為桌面＋鎖屏桌布**：
   - **一鍵設為桌面＋鎖屏桌布**：同時啟動無邊框 `AVQueuePlayer` 循環播放動態桌面（支援多螢幕與所有桌面空間 Spaces），並擷取 4K 靜態影格設為桌面底圖與鎖屏桌布。
   - **獨立按鈕**：也可單獨「僅設為動態桌面桌布」或「僅設為鎖屏桌布」。
4. **系統選單列常駐控制**：
   - 關閉主視窗後動態桌布仍會在背景持續播放，可從上方選單列圖示隨時「播放 / 暫停」、「靜音 / 取消靜音」或「停止動態桌布」。

## 在您的 Intel or Apple Silicon Mac 上一鍵建置 `.app`
1. 解壓縮 `AnimeLiveWallpaper-MacIntel.zip`。
2. 開啟「終端機（Terminal）」，進入解壓縮後的資料夾：
   ```bash
   cd ~/Downloads/AnimeLiveWallpaper
   chmod +x build_app.sh
   ./build_app.sh
   ```
   *(若尚未安裝編譯器，系統會自動跳出安裝 Apple Command Line Tools 視窗，不需下載完整 Xcode。)*
3. 編譯完成後，會在 `build/AnimeLiveWallpaper.app` 產生完整的應用程式，直接雙擊即可執行，或拖曳至「應用程式（Applications）」資料夾。

> **鎖屏桌布權限說明**：在 macOS 14 Sonoma / 15 Sequoia 上，程式會自動嘗試更新系統桌布資料庫（`com.apple.wallpaper/Store/Index.plist`）並重啟 `WallpaperAgent`；若因系統保護機制無法直接寫入，程式會自動將 4K 圖片存至 `~/Pictures/AnimeLiveWallpapers/` 並開啟「系統設定 → 背景圖片」讓您一秒選取套用。
<img width="1680" height="1050" alt="截圖 2026-12-06 下午6 36 42" src="https://github.com/user-attachments/assets/4f66efa4-687b-4659-833d-161eabba9cf5" />
<img width="1680" height="1050" alt="截圖 2026-12-06 下午6 39 02" src="https://github.com/user-attachments/assets/abaefa17-1e44-4b1d-b71f-70393db88065" />
<img width="1680" height="1050" alt="截圖 2026-12-06 下午6 39 15" src="https://github.com/user-attachments/assets/4b89e301-cac2-4177-9448-3ead2c8e74f6" />
<img width="1680" height="1050" alt="截圖 2026-12-06 下午6 39 27" src="https://github.com/user-attachments/assets/9c5d8860-03c6-44fc-8d6b-d32b45cc7153" />



