import AVFoundation
import AppKit
import Foundation

struct DesktopHutPageResult {
    let items: [WallpaperItem]
    let currentPage: Int
    let hasNextPage: Bool
}

final class DesktopHutService: NSObject {
    static let shared = DesktopHutService()

    private let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36"
    private var resolvedVideoURLCache: [String: URL] = [:]
    private var pageCache: [String: DesktopHutPageResult] = [:]
    private let cacheLock = NSLock()

    let cacheDirectory: URL

    private override init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("AnimeLiveWallpaper/Cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.cacheDirectory = dir
        super.init()
    }


    func importLocalVideo(from sourceURL: URL) async throws -> WallpaperItem {
        let ext = sourceURL.pathExtension.isEmpty ? "mp4" : sourceURL.pathExtension.lowercased()
        let baseTitle = sourceURL.deletingPathExtension().lastPathComponent
        let id = "local-" + UUID().uuidString.prefix(8).lowercased()
        let destVideo = cacheDirectory.appendingPathComponent("\(id).mp4")
        let destStill = cacheDirectory.appendingPathComponent("\(id)_still.png")

        if FileManager.default.fileExists(atPath: destVideo.path) {
            try FileManager.default.removeItem(at: destVideo)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destVideo)

        let asset = AVURLAsset(url: destVideo)
        var resString = "4K Local"
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let size = try? await track.load(.naturalSize) {
            let w = Int(abs(size.width))
            let h = Int(abs(size.height))
            if w > 0 && h > 0 {
                resString = "\(w)x\(h)"
            }
        }

        // Extract thumbnail still frame
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let time = CMTime(seconds: 0.5, preferredTimescale: 600)
        if let cgImage = try? await withCheckedThrowingContinuation({ (cont: CheckedContinuation<CGImage, Error>) in
            generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { _, img, _, _, err in
                if let img { cont.resume(returning: img) }
                else { cont.resume(throwing: err ?? URLError(.cannotDecodeContentData)) }
            }
        }) {
            let bitmap = NSBitmapImageRep(cgImage: cgImage)
            if let png = bitmap.representation(using: .png, properties: [:]) {
                try? png.write(to: destStill, options: .atomic)
            }
        }

        let thumbURL = FileManager.default.fileExists(atPath: destStill.path) ? destStill : destVideo
        _ = ext
        return WallpaperItem(
            id: id,
            title: baseTitle,
            pageURL: destVideo,
            thumbnailURL: thumbURL,
            resolution: resString,
            videoURL: destVideo
        )
    }

    func localVideoURL(for item: WallpaperItem) -> URL {
        let safeID = item.id.replacingOccurrences(of: "/", with: "_")
        return cacheDirectory.appendingPathComponent("\(safeID).mp4")
    }

    func localStillURL(for item: WallpaperItem) -> URL {
        let safeID = item.id.replacingOccurrences(of: "/", with: "_")
        return cacheDirectory.appendingPathComponent("\(safeID)_still.png")
    }

    func removeDownload(for item: WallpaperItem) {
        let video = localVideoURL(for: item)
        let still = localStillURL(for: item)
        try? FileManager.default.removeItem(at: video)
        try? FileManager.default.removeItem(at: still)
    }

    func isDownloaded(_ item: WallpaperItem) -> Bool {
        FileManager.default.fileExists(atPath: localVideoURL(for: item).path)
    }

    func cacheSizeFormatted() -> String {
        guard let files = try? FileManager.default.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: [.fileSizeKey]) else {
            return "0 MB"
        }
        let totalBytes = files.reduce(Int64(0)) { sum, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(size)
        }
        let mb = Double(totalBytes) / (1024.0 * 1024.0)
        if mb >= 1024.0 {
            return String(format: "%.2f GB", mb / 1024.0)
        }
        return String(format: "%.1f MB", mb)
    }

    func clearCache(keepingActiveURL activeURL: URL? = nil) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) else {
            return
        }
        for file in files {
            if let activeURL, file.standardizedFileURL == activeURL.standardizedFileURL {
                continue
            }
            try? FileManager.default.removeItem(at: file)
        }
    }

    func fetchPage(_ page: Int, category: WallpaperCategory = .anime) async throws -> DesktopHutPageResult {
        let targetPage = max(1, page)
        let cacheKey = "\(category.rawValue)_\(targetPage)"
        if let cachedPage = cacheLock.withLock({ pageCache[cacheKey] }) {
            return cachedPage
        }
        let baseURL = category.baseURLString
        let urlString = targetPage == 1 ? baseURL : "\(baseURL)?page=\(targetPage)"
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 25

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "DesktopHut", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "網頁回應錯誤 (HTTP \(http.statusCode))"
            ])
        }

        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) else {
            throw NSError(domain: "DesktopHut", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "無法解碼網頁內容"
            ])
        }

        let items = parseListingHTML(html)
        let hasNext = html.contains("?page=\(targetPage + 1)")
            || html.contains("page=\(targetPage + 1)")
            || html.range(of: #"rel=["']next["']"#, options: .regularExpression) != nil

        let pageResult = DesktopHutPageResult(items: items, currentPage: targetPage, hasNextPage: hasNext)
        cacheLock.withLock { pageCache[cacheKey] = pageResult }
        return pageResult
    }

    private func storeCachedVideoURL(_ url: URL, for id: String) {
        cacheLock.withLock {
            resolvedVideoURLCache[id] = url
        }
    }

    func cachedVideoURL(for item: WallpaperItem) -> URL? {
        let local = localVideoURL(for: item)
        if FileManager.default.fileExists(atPath: local.path) {
            return local
        }
        return cacheLock.withLock {
            item.videoURL ?? resolvedVideoURLCache[item.id]
        }
    }

    func prefetchVideoURLs(for items: [WallpaperItem]) async {
        await withTaskGroup(of: Void.self) { group in
            for item in items {
                group.addTask {
                    _ = try? await self.fetchVideoURL(for: item)
                }
            }
        }
    }

    func fetchVideoURL(for item: WallpaperItem) async throws -> URL {
        if let cached = cachedVideoURL(for: item) {
            return cached
        }

        var request = URLRequest(url: item.pageURL)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 25

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) else {
            throw NSError(domain: "DesktopHut", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "無法解碼詳細頁面內容"
            ])
        }

        let normalizedHTML = html
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "&amp;", with: "&")

        let patterns = [
            #"https?://media\.desktophut\.com/files/[^"'\s<>]+\.mp4[^"'\s<>]*"#,
            #"https?://[^"'\s<>]+\.mp4[^"'\s<>]*"#,
            #"<source[^>]+src=["']([^"']+\.(?:mp4|webm)[^"']*)["']"#,
            #"<video[^>]+src=["']([^"']+\.(?:mp4|webm)[^"']*)["']"#,
            #"href=["']([^"']+\.mp4[^"']*)["']"#,
            #"src=["']([^"']+\.mp4[^"']*)["']"#
        ]

        for (index, pattern) in patterns.enumerated() {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(normalizedHTML.startIndex..., in: normalizedHTML)
                if let match = regex.firstMatch(in: normalizedHTML, range: range) {
                    let captureIndex = (index <= 1) ? 0 : 1
                    if match.numberOfRanges > captureIndex,
                       let r = Range(match.range(at: captureIndex), in: normalizedHTML) {
                        var found = String(normalizedHTML[r])
                        if found.hasPrefix("//") {
                            found = "https:" + found
                        } else if found.hasPrefix("/") {
                            found = "https://www.desktophut.com" + found
                        }
                        if let videoURL = URL(string: found) {
                            storeCachedVideoURL(videoURL, for: item.id)
                            return videoURL
                        }
                    }
                }
            }
        }

        throw NSError(domain: "DesktopHut", code: -2, userInfo: [
            NSLocalizedDescriptionKey: "在詳細頁面找不到 MP4 影片連結"
        ])
    }

    func downloadVideo(for item: WallpaperItem, onProgress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let destination = localVideoURL(for: item)
        if FileManager.default.fileExists(atPath: destination.path) {
            onProgress(1.0)
            return destination
        }

        let videoURL = try await fetchVideoURL(for: item)
        let delegate = DownloadProgressDelegate(onProgress: onProgress)
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)

        var request = URLRequest(url: videoURL)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(item.pageURL.absoluteString, forHTTPHeaderField: "Referer")
        request.timeoutInterval = 180

        let (tempURL, response) = try await session.download(for: request)
        session.finishTasksAndInvalidate()

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "DesktopHut", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "影片下載失敗 (HTTP \(http.statusCode))"
            ])
        }

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: tempURL, to: destination)
        onProgress(1.0)
        return destination
    }

    // MARK: - HTML Parsing

    private func parseListingHTML(_ html: String) -> [WallpaperItem] {
        var results: [WallpaperItem] = []
        var seenIDs = Set<String>()

        let anchorPattern = #"<a\b[^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)</a>"#
        guard let anchorRegex = try? NSRegularExpression(pattern: anchorPattern, options: [.caseInsensitive]) else {
            return []
        }

        let fullRange = NSRange(html.startIndex..., in: html)
        let matches = anchorRegex.matches(in: html, range: fullRange)

        for match in matches {
            guard match.numberOfRanges >= 3,
                  let hrefRange = Range(match.range(at: 1), in: html),
                  let bodyRange = Range(match.range(at: 2), in: html) else {
                continue
            }

            let rawHref = String(html[hrefRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let body = String(html[bodyRange])

            guard let imgSrc = extractFirstMatch(in: body, pattern: #"(?:data-src|src)=["']([^"']+/images/[^"']+)["']"#) else {
                continue
            }

            if rawHref.contains("/category/") || rawHref.contains("/tag/") || rawHref.contains("?page=") || rawHref.hasPrefix("#") {
                continue
            }

            let fullPageURLString: String
            if rawHref.hasPrefix("http") {
                fullPageURLString = rawHref
            } else if rawHref.hasPrefix("/") {
                fullPageURLString = "https://www.desktophut.com" + rawHref
            } else {
                fullPageURLString = "https://www.desktophut.com/" + rawHref
            }

            let fullImgURLString: String
            if imgSrc.hasPrefix("http") {
                fullImgURLString = imgSrc
            } else if imgSrc.hasPrefix("//") {
                fullImgURLString = "https:" + imgSrc
            } else if imgSrc.hasPrefix("/") {
                fullImgURLString = "https://www.desktophut.com" + imgSrc
            } else {
                fullImgURLString = "https://www.desktophut.com/" + imgSrc
            }

            guard let pageURL = URL(string: fullPageURLString),
                  let thumbURL = URL(string: fullImgURLString) else {
                continue
            }

            let slugID = pageURL.lastPathComponent
            guard !slugID.isEmpty, !seenIDs.contains(slugID) else {
                continue
            }
            seenIDs.insert(slugID)

            let altTitle = extractFirstMatch(in: body, pattern: #"alt=["']([^"']+)["']"#)
                ?? extractFirstMatch(in: body, pattern: #"title=["']([^"']+)["']"#)
            let title = cleanTitle(altTitle ?? formatSlugAsTitle(slugID))

            let afterEnd = html.index(bodyRange.upperBound, offsetBy: 350, limitedBy: html.endIndex) ?? html.endIndex
            let nearbyText = String(html[bodyRange.lowerBound..<afterEnd])
            let resolution = (extractFirstMatch(in: body, pattern: #"(\d{3,4}\s*[x×]\s*\d{3,4})"#)
                ?? extractFirstMatch(in: nearbyText, pattern: #"(\d{3,4}\s*[x×]\s*\d{3,4})"#))?
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "×", with: "x")

            results.append(WallpaperItem(
                id: slugID,
                title: title,
                pageURL: pageURL,
                thumbnailURL: thumbURL,
                resolution: resolution,
                videoURL: nil
            ))
        }

        return results
    }

    private func extractFirstMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges > 1,
              let r = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[r])
    }

    private func formatSlugAsTitle(_ slug: String) -> String {
        let parts = slug.split(separator: "-")
        let trimmed = parts.count > 1 ? parts.dropLast() : parts[...]
        return trimmed.map { $0.capitalized }.joined(separator: " ")
    }

    private func cleanTitle(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&amp;", with: "&")
           .replacingOccurrences(of: "&#39;", with: "'")
           .replacingOccurrences(of: "&quot;", with: "\"")
           .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double) -> Void

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let progress = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        onProgress(progress)
    }
}
