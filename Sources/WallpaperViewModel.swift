import AppKit
import UniformTypeIdentifiers
import Foundation
import SwiftUI

@MainActor
final class WallpaperViewModel: ObservableObject {
    @Published var selectedTab: MainTab = .home
    @Published var selectedCategory: WallpaperCategory = .anime
    @Published var resolutionFilter: ResolutionFilter = .only4K
    @Published var libraryFilter: LibraryFilter = .downloaded

    @Published var homeItems: [WallpaperItem] = []
    @Published var heroPool: [WallpaperItem] = []
    @Published var home4KItems: [WallpaperItem] = []
    @Published var heroItem: WallpaperItem?

    @Published var items: [WallpaperItem] = []
    @Published var currentPage: Int = 1
    @Published var hasNextPage: Bool = false
    @Published var isLoadingPage: Bool = false
    @Published var pageError: String?

    @Published var searchText: String = ""
    @Published var isSearchVisible: Bool = false
    @Published var detailItem: WallpaperItem?
    @Published var previewVideoURL: URL?
    @Published var isLoadingPreview: Bool = false
    @Published var actionStatus: WallpaperActionStatus = .idle {
        didSet {
            scheduleToastAutoDismiss()
        }
    }
    private var toastDismissTask: Task<Void, Never>?
    private var rotationTask: Task<Void, Never>?
    private var rotationObserver: Any?
    @Published var cacheSizeText: String = "0 MB"

    @Published var favorites: [WallpaperItem] = []
    @Published var downloadedItems: [WallpaperItem] = []

    private let service = DesktopHutService.shared
    private let setter = WallpaperSetter.shared
    private let liveManager = LiveWallpaperManager.shared
    private let favoritesKey = "savedFavoriteWallpapers"
    private let downloadedKey = "savedDownloadedWallpapers"

    init() {
        loadPersistedLists()
        scheduleRotationTimer()
        rotationObserver = NotificationCenter.default.addObserver(
            forName: .rotationIntervalChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.scheduleRotationTimer()
            }
        }
    }

    var filteredExploreItems: [WallpaperItem] {
        filterList(items)
    }

    var filteredLibraryItems: [WallpaperItem] {
        let base = (libraryFilter == .downloaded) ? downloadedItems : favorites
        return filterList(base)
    }

    private func filterList(_ list: [WallpaperItem]) -> [WallpaperItem] {
        list.filter { item in
            if selectedTab == .explore && selectedCategory == .nsfw {
                guard item.isNSFW else { return false }
            } else if selectedTab != .library {
                guard !item.isNSFW else { return false }
            }
            let matchesRes = (resolutionFilter == .all) || item.is4K
            let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return matchesRes
            }
            return matchesRes && (
                item.title.localizedCaseInsensitiveContains(trimmed) ||
                (item.resolution?.localizedCaseInsensitiveContains(trimmed) ?? false)
            )
        }
    }

    func isFavorite(_ item: WallpaperItem) -> Bool {
        favorites.contains(where: { $0.id == item.id })
    }

    func toggleFavorite(_ item: WallpaperItem) {
        if let idx = favorites.firstIndex(where: { $0.id == item.id }) {
            favorites.remove(at: idx)
        } else {
            favorites.insert(item, at: 0)
        }
        savePersistedLists()
    }

    func loadInitialHome() async {
        guard homeItems.isEmpty else { return }
        isLoadingPage = true
        pageError = nil
        do {
            // Fetch Anime page 2, Remastered 4K page 1 & 2, and 4K UHD page 2 so Home is completely fresh
            async let animeP2Task = service.fetchPage(2, category: .anime)
            async let remasteredP1Task = service.fetchPage(1, category: .remastered4K)
            async let remasteredP2Task = service.fetchPage(2, category: .remastered4K)
            async let uhdP2Task = service.fetchPage(2, category: .uhd4K)
            let (animeP2Res, remasteredP1Res, remasteredP2Res, uhdP2Res) = try await (animeP2Task, remasteredP1Task, remasteredP2Task, uhdP2Task)

            let qualityAnimeP2 = animeP2Res.items.filter { $0.is4K && !$0.isNSFW }
            let qualityRemastered = (remasteredP1Res.items + remasteredP2Res.items).filter { $0.is4K && !$0.isNSFW }
            let qualityUHDP2 = uhdP2Res.items.filter { $0.is4K && !$0.isNSFW }

            // Curate true 16:9 3840x2160 wallpapers from Remastered 4K & Anime Page 2
            let combined = qualityRemastered + qualityAnimeP2 + qualityUHDP2
            var seen = Set<String>()
            let curatedPool = combined.filter { item in
                guard !seen.contains(item.id) else { return false }
                seen.insert(item.id)
                return item.resolution?.contains("2160") ?? false
            }

            let candidates = Array((curatedPool.isEmpty ? qualityAnimeP2 : curatedPool).shuffled().prefix(10))
            await service.prefetchVideoURLs(for: candidates)
            let dynamicHeroItems = candidates.filter { service.cachedVideoURL(for: $0) != nil }

            heroPool = dynamicHeroItems.isEmpty ? candidates : dynamicHeroItems
            homeItems = qualityAnimeP2.isEmpty ? animeP2Res.items : qualityAnimeP2
            home4KItems = qualityRemastered.isEmpty ? qualityUHDP2 : qualityRemastered
            heroItem = heroPool.first
            items = animeP2Res.items
            currentPage = animeP2Res.currentPage
            hasNextPage = animeP2Res.hasNextPage
            refreshCacheSize()
            let topVisible = Array(items.prefix(6))
            Task.detached(priority: .utility) {
                await DesktopHutService.shared.prefetchVideoURLs(for: topVisible)
            }
        } catch {
            pageError = error.localizedDescription
        }
        isLoadingPage = false
    }

    func shuffleHeroSelection() async {
        let randomPage = Int.random(in: 2...5)
        if let res = try? await service.fetchPage(randomPage, category: Bool.random() ? .remastered4K : .anime) {
            let clean = res.items.filter { ($0.resolution?.contains("2160") ?? false) && !$0.isNSFW }
            let picks = Array(clean.shuffled().prefix(8))
            if !picks.isEmpty {
                await service.prefetchVideoURLs(for: picks)
                let dynamic = picks.filter { service.cachedVideoURL(for: $0) != nil }
                heroPool = dynamic.isEmpty ? picks : dynamic
                heroItem = heroPool.first
            }
        }
    }

    func switchTab(_ tab: MainTab) async {
        selectedTab = tab
        switch tab {
        case .home:
            if homeItems.isEmpty {
                await loadInitialHome()
            }
        case .explore:
            if items.isEmpty {
                await loadPage(1)
            }
        case .uhd4K:
            selectedCategory = .uhd4K
            await loadPage(1)
        case .library:
            refreshCacheSize()
        }
    }

    func selectCategory(_ category: WallpaperCategory) async {
        selectedCategory = category
        items = []
        await loadPage(1)
    }

    func refreshCacheSize() {
        cacheSizeText = service.cacheSizeFormatted()
        downloadedItems = downloadedItems.filter { service.isDownloaded($0) }
        savePersistedLists()
    }

    func scheduleRotationTimer() {
        rotationTask?.cancel()
        let minutes = liveManager.rotationIntervalMinutes
        guard minutes > 0 else { return }
        rotationTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(minutes) * 60_000_000_000)
                guard !Task.isCancelled else { break }
                let pool = downloadedItems.filter { service.isDownloaded($0) }
                guard pool.count >= 2 else { continue }
                let candidates = pool.filter { !isCurrentlyPlaying($0) }
                if let next = candidates.randomElement() {
                    await setAsLiveDesktop(next)
                }
            }
        }
    }

    func importLocalVideos() {
        let panel = NSOpenPanel()
        panel.title = "選擇本機 4K 動態影片"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, .movie]

        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let urls = panel.urls
        Task {
            actionStatus = .applying("正在匯入本機影片...")
            var importedCount = 0
            for url in urls {
                if let item = try? await service.importLocalVideo(from: url) {
                    recordDownloaded(item)
                    importedCount += 1
                }
            }
            refreshCacheSize()
            if importedCount > 0 {
                selectedTab = .library
                libraryFilter = .downloaded
                actionStatus = .success("已匯入 \(importedCount) 部本機影片至「資料庫」！")
            } else {
                actionStatus = .error("無法匯入選取的影片檔案")
            }
        }
    }

    func jumpToPage(_ page: Int) async {
        let clamped = max(1, page)
        await loadPage(clamped, append: false)
    }

    func clearCache() {
        service.clearCache(keepingActiveURL: liveManager.currentVideoURL)
        refreshCacheSize()
        actionStatus = .success("已清理未使用的快取影片！")
    }

    func loadPage(_ page: Int, append: Bool = false) async {
        guard !isLoadingPage else { return }
        isLoadingPage = true
        pageError = nil

        do {
            let result = try await service.fetchPage(page, category: selectedCategory)
            if append {
                let existingIDs = Set(items.map(\.id))
                let newOnes = result.items.filter { !existingIDs.contains($0.id) }
                items.append(contentsOf: newOnes)
            } else {
                var collected = result.items
                if selectedCategory == .nsfw && collected.filter({ $0.isNSFW }).count < 6 && result.hasNextPage {
                    for extraPage in 2...3 {
                        if let extra = try? await service.fetchPage(extraPage, category: .nsfw) {
                            let existing = Set(collected.map(\.id))
                            collected.append(contentsOf: extra.items.filter { !existing.contains($0.id) })
                        }
                    }
                }
                items = collected
            }
            currentPage = result.currentPage
            hasNextPage = result.hasNextPage
            refreshCacheSize()
            let topVisible = Array(items.prefix(6))
            Task.detached(priority: .utility) {
                await DesktopHutService.shared.prefetchVideoURLs(for: topVisible)
            }
        } catch {
            pageError = error.localizedDescription
        }

        isLoadingPage = false
    }

    func loadNextPageAndAppend() async {
        guard hasNextPage else { return }
        await loadPage(currentPage + 1, append: true)
    }

    func openDetail(for item: WallpaperItem) async {
        detailItem = item
        let localURL = service.localVideoURL(for: item)
        if FileManager.default.fileExists(atPath: localURL.path) {
            previewVideoURL = localURL
            return
        }

        previewVideoURL = nil
        isLoadingPreview = true
        do {
            let remoteURL = try await service.fetchVideoURL(for: item)
            if detailItem?.id == item.id {
                previewVideoURL = remoteURL
            }
        } catch {
            if detailItem?.id == item.id {
                actionStatus = .warning("此桌布無法載入動態串流，可直接下載或瀏覽其他 4K 桌布")
            }
        }
        isLoadingPreview = false
    }

    func isCurrentlyPlaying(_ item: WallpaperItem) -> Bool {
        guard liveManager.isPlaying, let active = liveManager.currentVideoURL else { return false }
        return active.standardizedFileURL == service.localVideoURL(for: item).standardizedFileURL
    }

    func stopCurrentWallpaper() {
        liveManager.stopLiveWallpaper()
        actionStatus = .success("已取消並停止目前的動態桌布")
    }

    func deleteDownloaded(_ item: WallpaperItem) {
        if isCurrentlyPlaying(item) {
            liveManager.stopLiveWallpaper()
        }
        service.removeDownload(for: item)
        downloadedItems.removeAll(where: { $0.id == item.id })
        savePersistedLists()
        refreshCacheSize()
        actionStatus = .success("已刪除「\(item.title)」的本機下載檔案")
    }

    func downloadOnly(_ item: WallpaperItem) async {
        do {
            _ = try await ensureDownloaded(item)
            refreshCacheSize()
            actionStatus = .success("已下載「\(item.title)」！")
        } catch {
            actionStatus = .error(error.localizedDescription)
        }
    }

    func setAsLiveDesktop(_ item: WallpaperItem) async {
        do {
            let videoURL = try await ensureDownloaded(item)
            refreshCacheSize()
            actionStatus = .applying("正在套用動態桌面桌布...")
            liveManager.startLiveWallpaper(videoURL: videoURL, title: item.title)

            let stillURL = try await setter.extractStillFrame(
                from: videoURL,
                outputURL: service.localStillURL(for: item)
            )
            try? setter.setStaticDesktopWallpaper(imageURL: stillURL)
            actionStatus = .success("已將「\(item.title)」設為動態桌面！")
        } catch {
            actionStatus = .error(error.localizedDescription)
        }
    }

    func setAsLockScreen(_ item: WallpaperItem) async {
        do {
            let videoURL = try await ensureDownloaded(item)
            refreshCacheSize()
            actionStatus = .applying("正在擷取 4K 畫面並套用鎖屏桌布...")
            let stillURL = try await setter.extractStillFrame(
                from: videoURL,
                outputURL: service.localStillURL(for: item)
            )
            let result = setter.setLockScreenWallpaper(imageURL: stillURL)
            actionStatus = result.success ? .success(result.message) : .warning(result.message)
        } catch {
            actionStatus = .error(error.localizedDescription)
        }
    }

    func setAsBothDesktopAndLockScreen(_ item: WallpaperItem) async {
        do {
            let videoURL = try await ensureDownloaded(item)
            refreshCacheSize()
            actionStatus = .applying("正在一鍵套用動態桌面與鎖屏桌布...")

            liveManager.startLiveWallpaper(videoURL: videoURL, title: item.title)

            let stillURL = try await setter.extractStillFrame(
                from: videoURL,
                outputURL: service.localStillURL(for: item)
            )
            setter.setBothDesktopAndLockScreenStatic(imageURL: stillURL)
            actionStatus = .success("已一鍵將「\(item.title)」設為所有桌面空間＋鎖屏！")
        } catch {
            actionStatus = .error(error.localizedDescription)
        }
    }

    private func ensureDownloaded(_ item: WallpaperItem) async throws -> URL {
        let localURL = service.localVideoURL(for: item)
        if FileManager.default.fileExists(atPath: localURL.path) {
            recordDownloaded(item)
            return localURL
        }
        actionStatus = .downloading(item.title, 0.0)
        let url = try await service.downloadVideo(for: item) { progress in
            Task { @MainActor in
                self.actionStatus = .downloading(item.title, progress)
            }
        }
        recordDownloaded(item)
        return url
    }

    private func recordDownloaded(_ item: WallpaperItem) {
        if !downloadedItems.contains(where: { $0.id == item.id }) {
            downloadedItems.insert(item, at: 0)
            savePersistedLists()
        }
    }

    private func scheduleToastAutoDismiss() {
        toastDismissTask?.cancel()
        switch actionStatus {
        case .success, .warning, .error:
            toastDismissTask = Task {
                try? await Task.sleep(nanoseconds: 4_500_000_000)
                guard !Task.isCancelled else { return }
                self.actionStatus = .idle
            }
        default:
            break
        }
    }

    private func loadPersistedLists() {
        let decoder = JSONDecoder()
        if let favData = UserDefaults.standard.data(forKey: favoritesKey),
           let decodedFavs = try? decoder.decode([WallpaperItem].self, from: favData) {
            favorites = decodedFavs
        }
        if let dlData = UserDefaults.standard.data(forKey: downloadedKey),
           let decodedDL = try? decoder.decode([WallpaperItem].self, from: dlData) {
            downloadedItems = decodedDL.filter { service.isDownloaded($0) }
        }
    }

    private func savePersistedLists() {
        let encoder = JSONEncoder()
        if let favData = try? encoder.encode(favorites) {
            UserDefaults.standard.set(favData, forKey: favoritesKey)
        }
        if let dlData = try? encoder.encode(downloadedItems) {
            UserDefaults.standard.set(dlData, forKey: downloadedKey)
        }
    }
}
