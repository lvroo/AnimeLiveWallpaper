import AppKit
import AVFoundation

enum WallpaperSetterError: LocalizedError {
    case frameExtractionFailed
    case desktopUpdateFailed(String)

    var errorDescription: String? {
        switch self {
        case .frameExtractionFailed:
            return "無法從影片擷取 4K 靜態畫面。"
        case .desktopUpdateFailed(let msg):
            return "設定桌面桌布失敗：\(msg)"
        }
    }
}

final class WallpaperSetter {
    static let shared = WallpaperSetter()
    private let originalWallpapersKey = "originalDesktopWallpaperPaths"

    @MainActor
    func backupOriginalDesktopWallpapersIfNeeded() {
        if UserDefaults.standard.stringArray(forKey: originalWallpapersKey) != nil {
            return
        }
        var paths: [String] = []
        for screen in NSScreen.screens {
            if let url = NSWorkspace.shared.desktopImageURL(for: screen),
               !url.path.contains("AnimeLiveWallpapers") {
                paths.append(url.path)
            }
        }
        if !paths.isEmpty {
            UserDefaults.standard.set(paths, forKey: originalWallpapersKey)
        }
    }

    @MainActor
    func restoreOriginalDesktopWallpapers() {
        let savedPaths = UserDefaults.standard.stringArray(forKey: originalWallpapersKey) ?? []
        let fallbackPaths = [
            "/System/Library/Desktop Pictures/Sequoia.heic",
            "/System/Library/Desktop Pictures/Sonoma.heic",
            "/System/Library/Desktop Pictures/Ventura Graphic.heic",
            "/System/Library/Desktop Pictures/Monterey Graphic.heic"
        ]

        var restoreURL: URL?
        for path in savedPaths + fallbackPaths {
            if FileManager.default.fileExists(atPath: path) {
                restoreURL = URL(fileURLWithPath: path)
                break
            }
        }

        guard let targetURL = restoreURL else { return }

        let workspace = NSWorkspace.shared
        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: true,
            .fillColor: NSColor.black
        ]
        for (idx, screen) in NSScreen.screens.enumerated() {
            let screenURL: URL
            if idx < savedPaths.count && FileManager.default.fileExists(atPath: savedPaths[idx]) {
                screenURL = URL(fileURLWithPath: savedPaths[idx])
            } else {
                screenURL = targetURL
            }
            try? workspace.setDesktopImageURL(screenURL, for: screen, options: options)
        }

        setAllSpacesViaSystemEvents(imageURL: targetURL)

        let home = FileManager.default.homeDirectoryForCurrentUser
        let indexPlist = home.appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")
        if FileManager.default.fileExists(atPath: indexPlist.path) {
            if updateSonomaWallpaperStore(plistURL: indexPlist, imageURL: targetURL, keys: ["Desktop", "Linked"]) {
                restartWallpaperAgent()
            }
        }

        UserDefaults.standard.removeObject(forKey: originalWallpapersKey)
    }

    /// Extracts a high-resolution PNG frame from the downloaded MP4 video.
    func extractStillFrame(from videoURL: URL, outputURL: URL) async throws -> URL {
        if FileManager.default.fileExists(atPath: outputURL.path) {
            return outputURL
        }

        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        let time = CMTime(seconds: 0.5, preferredTimescale: 600)
        let cgImage: CGImage = try await withCheckedThrowingContinuation { continuation in
            generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { _, image, _, _, error in
                if let image {
                    continuation.resume(returning: image)
                } else {
                    continuation.resume(throwing: error ?? WallpaperSetterError.frameExtractionFailed)
                }
            }
        }

        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
            throw WallpaperSetterError.frameExtractionFailed
        }
        try pngData.write(to: outputURL, options: .atomic)
        return outputURL
    }

    private func savePersistentStillCopy(from imageURL: URL) -> URL {
        let picturesDir = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("AnimeLiveWallpapers", isDirectory: true)
        try? FileManager.default.createDirectory(at: picturesDir, withIntermediateDirectories: true)

        let savedCopy = picturesDir.appendingPathComponent(imageURL.lastPathComponent)
        if FileManager.default.fileExists(atPath: savedCopy.path) {
            try? FileManager.default.removeItem(at: savedCopy)
        }
        try? FileManager.default.copyItem(at: imageURL, to: savedCopy)
        return savedCopy
    }

    /// Sets the static desktop image across all screens AND all macOS Spaces (including Mission Control thumbnails).
    @MainActor
    func setStaticDesktopWallpaper(imageURL: URL) throws {
        backupOriginalDesktopWallpapersIfNeeded()
        let savedCopy = savePersistentStillCopy(from: imageURL)

        let workspace = NSWorkspace.shared
        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: true,
            .fillColor: NSColor.black
        ]
        for screen in NSScreen.screens {
            try? workspace.setDesktopImageURL(savedCopy, for: screen, options: options)
        }
        setAllSpacesViaSystemEvents(imageURL: savedCopy)

        // Also update macOS 14/15 WallpaperStore for all Spaces (Desktop + Linked) so Mission Control updates too
        let home = FileManager.default.homeDirectoryForCurrentUser
        let indexPlist = home.appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")
        if FileManager.default.fileExists(atPath: indexPlist.path) {
            if updateSonomaWallpaperStore(plistURL: indexPlist, imageURL: savedCopy, keys: ["Desktop", "Linked"]) {
                restartWallpaperAgent()
            }
        }
    }

    /// Sets the macOS Lock Screen wallpaper across all displays and Spaces.
    func setLockScreenWallpaper(imageURL: URL) -> (success: Bool, message: String) {
        let savedCopy = savePersistentStillCopy(from: imageURL)
        let home = FileManager.default.homeDirectoryForCurrentUser
        let indexPlist = home.appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")

        if FileManager.default.fileExists(atPath: indexPlist.path) {
            if updateSonomaWallpaperStore(plistURL: indexPlist, imageURL: savedCopy, keys: ["Idle", "Linked"]) {
                restartWallpaperAgent()
                return (true, "已一鍵套用為鎖屏桌布！")
            }
        }

        NSWorkspace.shared.activateFileViewerSelecting([savedCopy])
        if let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension") {
            NSWorkspace.shared.open(settingsURL)
        }
        return (false, "已將 4K 圖片儲存至「圖片/AnimeLiveWallpapers」並開啟系統背景設定。")
    }

    /// Sets both Desktop (all Spaces + Mission Control) and Lock Screen in one atomic plist update.
    @MainActor
    func setBothDesktopAndLockScreenStatic(imageURL: URL) {
        backupOriginalDesktopWallpapersIfNeeded()
        let savedCopy = savePersistentStillCopy(from: imageURL)

        let workspace = NSWorkspace.shared
        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: true,
            .fillColor: NSColor.black
        ]
        for screen in NSScreen.screens {
            try? workspace.setDesktopImageURL(savedCopy, for: screen, options: options)
        }
        setAllSpacesViaSystemEvents(imageURL: savedCopy)

        let home = FileManager.default.homeDirectoryForCurrentUser
        let indexPlist = home.appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")
        if FileManager.default.fileExists(atPath: indexPlist.path) {
            if updateSonomaWallpaperStore(plistURL: indexPlist, imageURL: savedCopy, keys: ["Desktop", "Idle", "Linked"]) {
                restartWallpaperAgent()
            }
        }
    }

    private func updateSonomaWallpaperStore(plistURL: URL, imageURL: URL, keys: [String]) -> Bool {
        do {
            let data = try Data(contentsOf: plistURL)
            var format = PropertyListSerialization.PropertyListFormat.binary
            guard var root = try PropertyListSerialization.propertyList(
                from: data,
                options: [.mutableContainersAndLeaves],
                format: &format
            ) as? [String: Any] else {
                return false
            }

            let fileURLString = imageURL.absoluteString
            let configDict: [String: Any] = [
                "type": "imageFile",
                "url": ["relative": fileURLString]
            ]
            let configData = try PropertyListSerialization.data(fromPropertyList: configDict, format: .binary, options: 0)

            func patchSection(_ section: inout [String: Any]) {
                var content = (section["Content"] as? [String: Any]) ?? [:]
                var choices = (content["Choices"] as? [[String: Any]]) ?? [[:]]
                if choices.isEmpty { choices = [[:]] }
                choices[0]["Configuration"] = configData
                choices[0]["Provider"] = "com.apple.wallpaper.choice.image"
                choices[0]["Files"] = [["relative": fileURLString]]
                content["Choices"] = choices
                content.removeValue(forKey: "Shuffle")
                section["Content"] = content
                section["LastSet"] = Date()
                section["LastUse"] = Date()
            }

            func patchContainer(_ container: inout [String: Any]) -> Bool {
                var changed = false
                for key in keys {
                    if var section = container[key] as? [String: Any] {
                        patchSection(&section)
                        container[key] = section
                        changed = true
                    }
                }
                if var def = container["Default"] as? [String: Any] {
                    if patchContainer(&def) {
                        container["Default"] = def
                        changed = true
                    }
                }
                return changed
            }

            var updated = false

            if var allSpaces = root["AllSpacesAndDisplays"] as? [String: Any] {
                if patchContainer(&allSpaces) { updated = true }
                root["AllSpacesAndDisplays"] = allSpaces
            }

            if var systemDefault = root["SystemDefault"] as? [String: Any] {
                if patchContainer(&systemDefault) { updated = true }
                root["SystemDefault"] = systemDefault
            }

            if var spaces = root["Spaces"] as? [String: Any] {
                for (spaceKey, spaceVal) in spaces {
                    if var spaceDict = spaceVal as? [String: Any] {
                        if patchContainer(&spaceDict) { updated = true }
                        spaces[spaceKey] = spaceDict
                    }
                }
                root["Spaces"] = spaces
            }

            if var displays = root["Displays"] as? [String: Any] {
                for (dispKey, dispVal) in displays {
                    if var dispDict = dispVal as? [String: Any] {
                        if patchContainer(&dispDict) { updated = true }
                        displays[dispKey] = dispDict
                    }
                }
                root["Displays"] = displays
            }

            guard updated else { return false }

            let outData = try PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)
            try outData.write(to: plistURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func setAllSpacesViaSystemEvents(imageURL: URL) {
        let escapedPath = imageURL.path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let scriptSource = "tell application \"System Events\" to tell every desktop to set picture to POSIX file \"\(escapedPath)\""
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", scriptSource]
        try? task.run()
    }

    private func restartWallpaperAgent() {
        let wpTask = Process()
        wpTask.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        wpTask.arguments = ["WallpaperAgent"]
        try? wpTask.run()
        wpTask.waitUntilExit()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let dockTask = Process()
            dockTask.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            dockTask.arguments = ["Dock"]
            try? dockTask.run()
        }
    }
}
