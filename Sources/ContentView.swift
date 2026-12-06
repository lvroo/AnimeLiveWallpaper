import ImageIO
import AVKit
import SwiftUI

// MARK: - In-Memory Image Cache for Silky Smooth Scrolling

final class ImageMemoryCache {
    static let shared = ImageMemoryCache()
    private let cache = NSCache<NSURL, NSImage>()

    private init() {
        cache.countLimit = 250
    }

    func image(for url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    func store(_ image: NSImage, for url: URL) {
        cache.setObject(image, forKey: url as NSURL)
    }
}

struct CachedImageView: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Color.white.opacity(0.05)
                    .overlay(ProgressView().controlSize(.small))
            }
        }
        .task(id: url) {
            if let cached = ImageMemoryCache.shared.image(for: url) {
                self.image = cached
                return
            }
            if url.isFileURL {
                if let localImg = NSImage(contentsOf: url) {
                    ImageMemoryCache.shared.store(localImg, for: url)
                    self.image = localImg
                }
                return
            }
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                let cgDecoded: CGImage? = await Task.detached(priority: .userInitiated) {
                    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
                    return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
                }.value
                if let cgDecoded {
                    let nsImg = NSImage(cgImage: cgDecoded, size: NSSize(width: cgDecoded.width, height: cgDecoded.height))
                    ImageMemoryCache.shared.store(nsImg, for: url)
                    self.image = nsImg
                }
            } catch {
                // Keep placeholder on error
            }
        }
    }
}

// MARK: - Main ContentView

struct ContentView: View {
    @StateObject private var vm = WallpaperViewModel()
    @ObservedObject private var liveManager = LiveWallpaperManager.shared

    @State private var showLivePopover = false
    @State private var showSettingsSheet = false
    @State private var showPageJumpPopover = false
    @State private var pageInputText = "1"
    @AppStorage("cardMinWidth") private var cardMinWidth: Double = 260

    private var adaptiveColumns: [GridItem] {
        [GridItem(.adaptive(minimum: cardMinWidth, maximum: cardMinWidth + 80), spacing: 16)]
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Ambient dark gradient backdrop
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.09, blue: 0.14),
                    Color(red: 0.06, green: 0.06, blue: 0.08),
                    Color(red: 0.05, green: 0.05, blue: 0.07)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // Main Tab Content
            Group {
                switch vm.selectedTab {
                case .home:
                    homeTabView
                case .explore:
                    exploreTabView
                case .uhd4K:
                    exploreTabView
                case .library:
                    libraryTabView
                }
            }

            // Floating Top Navigation Bar
            floatingTopBar
                .padding(.top, 14)
                .padding(.horizontal, 24)

            // Floating Bottom Action Status Toast
            if vm.actionStatus != .idle {
                VStack {
                    Spacer()
                    floatingStatusToast
                        .padding(.bottom, 18)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .preferredColorScheme(
            liveManager.appearance == .dark ? .dark : (liveManager.appearance == .light ? .light : nil)
        )
        .frame(minWidth: 1060, minHeight: 720)
        .overlay {
            if let item = vm.detailItem {
                FullScreenWallpaperPreview(
                    item: item,
                    previewVideoURL: vm.previewVideoURL,
                    isLoadingPreview: vm.isLoadingPreview,
                    isFavorite: vm.isFavorite(item),
                    isDownloaded: DesktopHutService.shared.isDownloaded(item),
                    isCurrentlyPlaying: vm.isCurrentlyPlaying(item),
                    actionStatus: vm.actionStatus,
                    onToggleFavorite: { vm.toggleFavorite(item) },
                    onApplyBoth: { Task { await vm.setAsBothDesktopAndLockScreen(item) } },
                    onApplyDesktop: { Task { await vm.setAsLiveDesktop(item) } },
                    onApplyLock: { Task { await vm.setAsLockScreen(item) } },
                    onStopActive: { vm.stopCurrentWallpaper() },
                    onDownloadOrDelete: {
                        if DesktopHutService.shared.isDownloaded(item) {
                            vm.deleteDownloaded(item)
                        } else {
                            Task { await vm.downloadOnly(item) }
                        }
                    },
                    onClose: { vm.detailItem = nil }
                )
                .transition(.opacity)
                .zIndex(200)
            }
        }
        .task {
            await vm.loadInitialHome()
        }
    }

    // MARK: - Floating Top Bar

    private var floatingTopBar: some View {
        HStack(spacing: 16) {
            topBarBrand
            Spacer()
            topBarCenterPills
            Spacer()
            topBarTrailingButtons
        }
    }

    private var topBarBrand: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.42, green: 0.35, blue: 0.95), Color(red: 0.25, green: 0.55, blue: 0.98)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 32, height: 32)
                Image(systemName: "sparkles.tv.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("AnimeLive")
                    .font(.system(size: 14, weight: .bold))
                Text("4K 動態桌布引擎")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 58)
    }

    private var topBarCenterPills: some View {
        HStack(spacing: 4) {
            ForEach(MainTab.allCases) { tab in
                topTabButton(for: tab)
            }
        }
        .padding(4)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
        )
    }

    private func topTabButton(for tab: MainTab) -> some View {
        let isSelected = vm.selectedTab == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                vm.selectedTab = tab
            }
            _ = Task { await vm.switchTab(tab) }
        } label: {
            Text(tab.rawValue)
                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? .white : .white.opacity(0.72))
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(isSelected ? Color.white.opacity(0.18) : Color.clear)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var topBarTrailingButtons: some View {
        HStack(spacing: 8) {
            if vm.isSearchVisible {
                topSearchField
            } else {
                CircleGlassButton(icon: "magnifyingglass", helpText: "搜尋桌布") {
                    withAnimation(.easeOut(duration: 0.18)) {
                        vm.isSearchVisible = true
                        if vm.selectedTab == .home {
                            Task { await vm.switchTab(.explore) }
                        }
                    }
                }
            }

            CircleGlassButton(icon: "plus", helpText: "匯入本機 MP4 / MOV 影片") {
                vm.importLocalVideos()
            }

            CircleGlassButton(
                icon: liveManager.isPlaying ? "sparkles" : "play.circle",
                accent: liveManager.isPlaying ? .green : nil,
                helpText: "目前動態桌布控制"
            ) {
                showLivePopover.toggle()
            }
            .popover(isPresented: $showLivePopover, arrowEdge: .bottom) {
                liveControlPopover
            }

            CircleGlassButton(icon: "gearshape", helpText: "設定與快取") {
                vm.refreshCacheSize()
                showSettingsSheet = true
            }
            .sheet(isPresented: $showSettingsSheet) {
                SettingsView(vm: vm)
            }
        }
    }

    private var topSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("搜尋桌布...", text: $vm.searchText)
                .textFieldStyle(.plain)
                .font(.caption)
                .frame(width: 130)
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    vm.searchText = ""
                    vm.isSearchVisible = false
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().stroke(Color.white.opacity(0.15), lineWidth: 1))
        )
    }

    // MARK: - Tab 1: Home (Hero + Carousels)

    private var homeTabView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if let hero = vm.heroItem {
                    heroBannerSection(hero)
                } else if vm.isLoadingPage {
                    RoundedRectangle(cornerRadius: 0)
                        .fill(Color.white.opacity(0.03))
                        .frame(height: 430)
                        .overlay(ProgressView("正在載入精選 4K 動漫桌布..."))
                }

                // Thumbnail Switcher Strip (curated 16:9 4K Hero Pool + Shuffle button)
                if !vm.heroPool.isEmpty || !vm.homeItems.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach((vm.heroPool.isEmpty ? Array(vm.homeItems.prefix(8)) : vm.heroPool).prefix(8)) { item in
                                Button {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        vm.heroItem = item
                                    }
                                } label: {
                                    CachedImageView(url: item.thumbnailURL)
                                        .frame(width: 112, height: 64)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .stroke(
                                                    vm.heroItem?.id == item.id ? Color.white : Color.white.opacity(0.15),
                                                    lineWidth: vm.heroItem?.id == item.id ? 2.5 : 1
                                                )
                                        )
                                        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                                }
                                .buttonStyle(.plain)
                            }

                            Button {
                                Task { await vm.shuffleHeroSelection() }
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .font(.system(size: 16, weight: .semibold))
                                    Text("換一批")
                                        .font(.caption2.weight(.medium))
                                }
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 76, height: 64)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(.ultraThinMaterial)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .stroke(Color.white.opacity(0.15), lineWidth: 1)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .help("隨機切換另一批 4K 精選動態桌布")
                        }
                        .padding(.horizontal, 28)
                    }
                    .padding(.top, -10)
                }

                // Carousel 1: Latest Anime Live Wallpapers
                homeCarouselSection(
                    title: "最新動漫動態背景圖片",
                    subtitle: "來自 DesktopHut 的高畫質動漫精選",
                    items: Array(vm.homeItems.prefix(12)),
                    onSeeAll: {
                        Task {
                            vm.selectedCategory = .anime
                            await vm.switchTab(.explore)
                        }
                    }
                )

                // Carousel 2: 4K UHD Collection
                if !vm.home4KItems.isEmpty {
                    homeCarouselSection(
                        title: "4K 超高清精選",
                        subtitle: "3840×2160 原生高解析度動態桌布",
                        items: Array(vm.home4KItems.prefix(12)),
                        onSeeAll: {
                            Task { await vm.switchTab(.uhd4K) }
                        }
                    )
                }
            }
            .padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: .top)
    }

    private func heroBannerSection(_ hero: WallpaperItem) -> some View {
        ZStack(alignment: .bottomLeading) {
            HeroLiveBackdrop(item: hero, isActive: vm.detailItem == nil)
                .frame(height: 440)
                .frame(maxWidth: .infinity)
                .clipped()

            // Cinematic gradient overlays
            LinearGradient(
                colors: [.black.opacity(0.45), .clear, Color(red: 0.06, green: 0.06, blue: 0.08)],
                startPoint: .top,
                endPoint: .bottom
            )

            LinearGradient(
                colors: [.black.opacity(0.75), .clear],
                startPoint: .leading,
                endPoint: .center
            )

            VStack(alignment: .leading, spacing: 10) {
                Text("精選")
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.ultraThinMaterial))
                    .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1))

                Text(hero.title)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.5), radius: 8, y: 2)

                HStack(spacing: 8) {
                    Text("動漫")
                    if let res = hero.resolution {
                        Text("· \(res)")
                    } else {
                        Text("· 4K Live")
                    }
                    Text("· MP4")
                    Text("60 FPS")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.4), lineWidth: 1))
                }
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))

                HStack(spacing: 10) {
                    Button {
                        Task { await vm.openDetail(for: hero) }
                    } label: {
                        HStack(spacing: 6) {
                            Text("檢視背景圖片")
                            Image(systemName: "arrow.up.right")
                                .font(.caption.bold())
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(.ultraThinMaterial))
                        .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        vm.toggleFavorite(hero)
                    } label: {
                        Image(systemName: vm.isFavorite(hero) ? "heart.fill" : "heart")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(vm.isFavorite(hero) ? .pink : .white)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(.ultraThinMaterial))
                            .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
        }
    }

    private func homeCarouselSection(
        title: String,
        subtitle: String,
        items: [WallpaperItem],
        onSeeAll: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.title3.bold())
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button(action: onSeeAll) {
                    HStack(spacing: 4) {
                        Text("查看全部")
                        Image(systemName: "chevron.right")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 28)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(items) { item in
                        MuroWallpaperCard(
                            item: item,
                            isFavorite: vm.isFavorite(item),
                            isDownloaded: DesktopHutService.shared.isDownloaded(item),
                                isPlaying: vm.isCurrentlyPlaying(item),
                            onTap: { Task { await vm.openDetail(for: item) } },
                            onToggleFavorite: { vm.toggleFavorite(item) },
                            onDownload: { Task { await vm.downloadOnly(item) } },
                                onDeleteDownload: { vm.deleteDownloaded(item) },
                                onApplyBoth: { Task { await vm.setAsBothDesktopAndLockScreen(item) } }
                        )
                        .frame(width: 310, height: 178)
                    }
                }
                .padding(.horizontal, 28)
            }
        }
    }

    // MARK: - Tab 2 & 3: Explore / 4K Grid

    private var exploreTabView: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 68)

            // Centered Frosted Category Pill Bar (matching Screenshot 2!)
            if vm.selectedTab == .explore {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(WallpaperCategory.allCases) { category in
                            Button {
                                Task { await vm.selectCategory(category) }
                            } label: {
                                Text(category.rawValue)
                                    .font(.system(size: 12.5, weight: vm.selectedCategory == category ? .semibold : .medium))
                                    .foregroundStyle(vm.selectedCategory == category ? .white : .white.opacity(0.72))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 7)
                                    .background(
                                        Capsule()
                                            .fill(vm.selectedCategory == category ? Color.white.opacity(0.22) : Color.clear)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                    .background(
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .overlay(Capsule().stroke(Color.white.opacity(0.1), lineWidth: 1))
                    )
                    .padding(.horizontal, 24)
                }
                .padding(.top, 12)
            }

            // Subheader: Count on left, Zoom Slider + Resolution dropdown on right
            HStack(spacing: 12) {
                Text("\(vm.filteredExploreItems.count) 張背景圖片 · 第 \(vm.currentPage) 頁")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                cardZoomControl

                Menu {
                    ForEach(ResolutionFilter.allCases) { filter in
                        Button(filter.rawValue) {
                            vm.resolutionFilter = filter
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("解析度")
                            .foregroundStyle(.secondary)
                        Text(vm.resolutionFilter.rawValue)
                            .fontWeight(.semibold)
                        Image(systemName: "chevron.down")
                            .font(.caption2)
                    }
                    .font(.caption)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(.horizontal, 28)
            .padding(.top, 18)
            .padding(.bottom, 12)

            if let error = vm.pageError {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                    Text(error)
                        .foregroundStyle(.secondary)
                    Button("重試") {
                        Task { await vm.loadPage(vm.currentPage) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if vm.isLoadingPage && vm.items.isEmpty {
                ProgressView("正在載入桌布...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: adaptiveColumns, spacing: 16) {
                        ForEach(vm.filteredExploreItems) { item in
                            MuroWallpaperCard(
                                item: item,
                                isFavorite: vm.isFavorite(item),
                                isDownloaded: DesktopHutService.shared.isDownloaded(item),
                                isPlaying: vm.isCurrentlyPlaying(item),
                                onTap: { Task { await vm.openDetail(for: item) } },
                                onToggleFavorite: { vm.toggleFavorite(item) },
                                onDownload: { Task { await vm.downloadOnly(item) } },
                                onDeleteDownload: { vm.deleteDownloaded(item) },
                                onApplyBoth: { Task { await vm.setAsBothDesktopAndLockScreen(item) } }
                            )
                            .aspectRatio(16 / 9, contentMode: .fit)
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.bottom, 18)

                    // Sleek Pagination Footer
                    paginationFooter
                        .padding(.bottom, 32)
                }
            }
        }
    }

    private var cardZoomControl: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.grid.4x3.fill")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Slider(value: $cardMinWidth, in: 155...360, step: 5)
                .frame(width: 105)
                .tint(.purple)
            Image(systemName: "square.grid.2x2.fill")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
        )
        .help("向左拖曳縮小桌布以顯示更多項目")
    }

    private var paginationFooter: some View {
        HStack(spacing: 12) {
            Button {
                Task { await vm.loadPage(max(1, vm.currentPage - 1)) }
            } label: {
                Label("上一頁", systemImage: "chevron.left")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(.ultraThinMaterial))
            }
            .buttonStyle(.plain)
            .disabled(vm.currentPage <= 1 || vm.isLoadingPage)

            Button {
                pageInputText = "\(vm.currentPage)"
                showPageJumpPopover = true
            } label: {
                Text("第 \(vm.currentPage) 頁")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("點擊直接跳轉至指定頁碼")
            .popover(isPresented: $showPageJumpPopover, arrowEdge: .top) {
                VStack(spacing: 10) {
                    Text("跳轉至頁碼")
                        .font(.caption.bold())
                    HStack(spacing: 8) {
                        TextField("頁碼", text: $pageInputText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 70)
                            .onSubmit {
                                if let p = Int(pageInputText) {
                                    showPageJumpPopover = false
                                    Task { await vm.jumpToPage(p) }
                                }
                            }
                        Button("前往") {
                            if let p = Int(pageInputText) {
                                showPageJumpPopover = false
                                Task { await vm.jumpToPage(p) }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(14)
            }

            Button {
                Task { await vm.loadPage(vm.currentPage + 1) }
            } label: {
                HStack(spacing: 4) {
                    Text("下一頁")
                    Image(systemName: "chevron.right")
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(.ultraThinMaterial))
            }
            .buttonStyle(.plain)
            .disabled(!vm.hasNextPage || vm.isLoadingPage)

            Button {
                Task { await vm.loadNextPageAndAppend() }
            } label: {
                Label("載入更多桌布", systemImage: "plus")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        Capsule().fill(
                            LinearGradient(colors: [Color.purple, Color.blue], startPoint: .leading, endPoint: .trailing)
                        )
                    )
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(!vm.hasNextPage || vm.isLoadingPage)
        }
        .padding(.top, 8)
    }

    // MARK: - Tab 4: Library (Downloaded & Favorites)

    private var libraryTabView: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 68)

            HStack(spacing: 10) {
                ForEach(LibraryFilter.allCases) { filter in
                    Button {
                        vm.libraryFilter = filter
                    } label: {
                        Text(filter.rawValue)
                            .font(.system(size: 13, weight: vm.libraryFilter == filter ? .semibold : .medium))
                            .foregroundStyle(vm.libraryFilter == filter ? .white : .white.opacity(0.7))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .background(
                                Capsule().fill(vm.libraryFilter == filter ? Color.white.opacity(0.22) : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                cardZoomControl

                Text("已使用快取：\(vm.cacheSizeText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 28)
            .padding(.top, 14)
            .padding(.bottom, 16)

            if vm.filteredLibraryItems.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: vm.libraryFilter == .downloaded ? "arrow.down.circle" : "heart")
                        .font(.system(size: 42))
                        .foregroundStyle(.secondary)
                    Text(vm.libraryFilter == .downloaded ? "尚未下載任何 4K 桌布" : "尚未加入任何最愛桌布")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: adaptiveColumns, spacing: 16) {
                        ForEach(vm.filteredLibraryItems) { item in
                            MuroWallpaperCard(
                                item: item,
                                isFavorite: vm.isFavorite(item),
                                isDownloaded: DesktopHutService.shared.isDownloaded(item),
                                isPlaying: vm.isCurrentlyPlaying(item),
                                onTap: { Task { await vm.openDetail(for: item) } },
                                onToggleFavorite: { vm.toggleFavorite(item) },
                                onDownload: { Task { await vm.downloadOnly(item) } },
                                onDeleteDownload: { vm.deleteDownloaded(item) },
                                onApplyBoth: { Task { await vm.setAsBothDesktopAndLockScreen(item) } }
                            )
                            .aspectRatio(16 / 9, contentMode: .fit)
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.bottom, 30)
                }
            }
        }
    }

    // MARK: - Popovers & Toast

    private var liveControlPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle()
                    .fill(liveManager.isPlaying ? Color.green : Color.gray)
                    .frame(width: 8, height: 8)
                Text(liveManager.isPlaying ? "動態桌布播放中" : "目前待機中")
                    .font(.subheadline.bold())
            }

            if let title = liveManager.currentTitle {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                Button(liveManager.isPlaying ? "暫停" : "播放") {
                    liveManager.togglePlayPause()
                }
                .buttonStyle(.borderedProminent)
                .disabled(liveManager.currentVideoURL == nil)

                Button(liveManager.isMuted ? "取消靜音" : "靜音") {
                    liveManager.isMuted.toggle()
                }
                .buttonStyle(.bordered)
                .disabled(liveManager.currentVideoURL == nil)

                Button("停止", role: .destructive) {
                    liveManager.stopLiveWallpaper()
                }
                .buttonStyle(.bordered)
                .disabled(liveManager.currentVideoURL == nil)
            }

            if !liveManager.isMuted {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.fill").font(.caption2)
                    Slider(value: $liveManager.volume, in: 0...1)
                }
            }
        }
        .padding(16)
        .frame(width: 270)
    }

    private var settingsPopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("設定與快取")
                .font(.headline)

            Toggle("啟動時自動恢復上次動態桌布", isOn: $liveManager.autoRestoreOnLaunch)
                .toggleStyle(.switch)
                .font(.subheadline)

            Divider()

            HStack {
                Text("快取空間")
                    .font(.subheadline)
                Spacer()
                Text(vm.cacheSizeText)
                    .font(.subheadline.monospacedDigit().bold())
            }

            HStack(spacing: 8) {
                Button("開啟快取資料夾") {
                    NSWorkspace.shared.open(DesktopHutService.shared.cacheDirectory)
                }
                .buttonStyle(.bordered)

                Button("清理未使用快取", role: .destructive) {
                    vm.clearCache()
                }
                .buttonStyle(.bordered)
            }

            Divider()

            Button("開啟 macOS 系統背景圖片設定") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.link)
        }
        .padding(16)
        .frame(width: 300)
    }

    private var floatingStatusToast: some View {
        HStack(spacing: 10) {
            if case .downloading(_, let progress) = vm.actionStatus {
                ProgressView(value: progress)
                    .frame(width: 90)
                    .tint(.purple)
            } else if case .fetchingVideoURL = vm.actionStatus {
                ProgressView().controlSize(.small)
            } else if case .applying = vm.actionStatus {
                ProgressView().controlSize(.small)
            } else if case .success = vm.actionStatus {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            } else if case .warning = vm.actionStatus {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            } else if case .error = vm.actionStatus {
                Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
            }

            Text(vm.actionStatus.message)
                .font(.caption.weight(.medium))
                .lineLimit(1)

            Button {
                vm.actionStatus = .idle
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().stroke(Color.white.opacity(0.15), lineWidth: 1))
        )
        .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
    }
}

// MARK: - Muro-Style Card & Buttons

struct CircleGlassButton: View {
    let icon: String
    var accent: Color? = nil
    let helpText: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accent ?? .white)
                .frame(width: 34, height: 34)
                .background(
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}

struct MuroWallpaperCard: View {
    let item: WallpaperItem
    let isFavorite: Bool
    let isDownloaded: Bool
    let isPlaying: Bool
    let onTap: () -> Void
    let onToggleFavorite: () -> Void
    let onDownload: () -> Void
    let onDeleteDownload: () -> Void
    let onApplyBoth: () -> Void

    @State private var isHovering = false
    @State private var hoverVideoURL: URL?
    @State private var hoverTask: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            CachedImageView(url: item.thumbnailURL)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

            if isHovering, let videoURL = hoverVideoURL {
                CleanLoopingVideoView(url: videoURL)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            LinearGradient(
                colors: [.clear, .black.opacity(0.78)],
                startPoint: .center,
                endPoint: .bottom
            )

            // Top-right favorite button on hover or when favorited
            VStack {
                HStack(spacing: 6) {
                    if item.is4K {
                        Text("4K")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.black.opacity(0.55)))
                            .foregroundStyle(.white)
                    }
                    if isPlaying {
                        HStack(spacing: 4) {
                            Circle().fill(Color.green).frame(width: 6, height: 6)
                            Text("使用中")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.green.opacity(0.25)))
                        .overlay(Capsule().stroke(Color.green.opacity(0.6), lineWidth: 1))
                        .foregroundStyle(.white)
                    }
                    Spacer()
                    if isHovering || isFavorite {
                        Button(action: onToggleFavorite) {
                            Image(systemName: isFavorite ? "heart.fill" : "heart")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(isFavorite ? .pink : .white)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Color.black.opacity(0.5)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer()
            }
            .padding(10)

            // Bottom-left Title & Bottom-right Download Icon
            HStack(alignment: .center, spacing: 8) {
                Text(item.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Spacer()

                if isDownloaded {
                    HStack(spacing: 8) {
                        Button(action: onApplyBoth) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color.purple.opacity(0.85)))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("一鍵套用為桌面＋鎖屏")

                        Button(action: onDeleteDownload) {
                            Image(systemName: "trash.circle.fill")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.red.opacity(0.9))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("取消並刪除已下載檔案")
                    }
                } else {
                    Button(action: onDownload) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("下載 4K MP4")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(isHovering ? 0.35 : 0.1), lineWidth: 1)
        )
        .shadow(color: .black.opacity(isHovering ? 0.5 : 0.3), radius: isHovering ? 12 : 6, y: 4)
        .scaleEffect(isHovering ? 1.015 : 1.0)
        .animation(.easeOut(duration: 0.15), value: isHovering)
        .onHover { hovering in
            isHovering = hovering
            hoverTask?.cancel()
            if hovering {
                if let fastURL = DesktopHutService.shared.cachedVideoURL(for: item) {
                    hoverVideoURL = fastURL
                } else {
                    hoverTask = Task {
                        try? await Task.sleep(nanoseconds: 90_000_000)
                        guard !Task.isCancelled else { return }
                        if let url = try? await DesktopHutService.shared.fetchVideoURL(for: item),
                           !Task.isCancelled {
                            await MainActor.run {
                                if isHovering { hoverVideoURL = url }
                            }
                        }
                    }
                }
            } else {
                hoverVideoURL = nil
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture(perform: onTap)
    }
}

// MARK: - Full-Bleed Preview + Floating Bottom Dock + Target/Display Popover

enum ApplyTargetScope: String, CaseIterable, Identifiable {
    case all = "全部"
    case desktop = "桌面"
    case lockScreen = "鎖定畫面"

    var id: String { rawValue }
}

struct FullScreenWallpaperPreview: View {
    let item: WallpaperItem
    let previewVideoURL: URL?
    let isLoadingPreview: Bool
    let isFavorite: Bool
    let isDownloaded: Bool
    let isCurrentlyPlaying: Bool
    let actionStatus: WallpaperActionStatus
    let onToggleFavorite: () -> Void
    let onApplyBoth: () -> Void
    let onApplyDesktop: () -> Void
    let onApplyLock: () -> Void
    let onStopActive: () -> Void
    let onDownloadOrDelete: () -> Void
    let onClose: () -> Void

    @State private var showApplyPopover = false
    @State private var targetScope: ApplyTargetScope = .all
    @State private var previewFPS: Int = 60
    @State private var isPreviewPaused: Bool = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color.black

                // Constrain background media strictly to geo.size so it never pushes ZStack wider than window
                CachedImageView(url: item.thumbnailURL)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .allowsHitTesting(false)

                if let previewVideoURL, !isPreviewPaused {
                    CleanLoopingVideoView(url: previewVideoURL)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .allowsHitTesting(false)
                }

            // Subtle bottom gradient for dock readability
            LinearGradient(
                colors: [.clear, .black.opacity(0.65)],
                startPoint: .center,
                endPoint: .bottom
            )
            .frame(height: 180)
            .allowsHitTesting(false)

            if isLoadingPreview && previewVideoURL == nil {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("正在載入 4K 動態預覽...")
                        .font(.caption)
                }
                .padding(14)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .allowsHitTesting(false)
            }

            // Floating Bottom Dock (matching Muro screenshot!)
            VStack(alignment: .trailing, spacing: 12) {
                if showApplyPopover {
                    applyTargetPopover
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if actionStatus != .idle {
                    HStack(spacing: 8) {
                        if case .downloading(_, let p) = actionStatus {
                            ProgressView(value: p).frame(width: 100).tint(.purple)
                        }
                        Text(actionStatus.message)
                            .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(.ultraThinMaterial))
                }

                floatingControlBar
            }
            .frame(maxWidth: max(400, geo.size.width - 56))
            .padding(.bottom, 26)
            .zIndex(10)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: showApplyPopover)
    }

    private var floatingControlBar: some View {
        HStack(spacing: 14) {
            // Back button (<)
            Button(action: onClose) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Color.white.opacity(0.14)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape, modifiers: [])
            .help("返回")

            // Title & metadata
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(item.resolution ?? "4K Live")
                    if isDownloaded {
                        Text("· 已快取")
                            .foregroundStyle(.green)
                    } else {
                        Text("· MP4 串流")
                    }
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
            }

            Spacer()

            // Open source link / Share button
            Link(destination: item.pageURL) {
                Image(systemName: "arrowshape.turn.up.right.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.white.opacity(0.14)))
                    .contentShape(Circle())
            }
            .help("開啟原網頁")

            // FPS pill selector (60 | 30)
            HStack(spacing: 2) {
                ForEach([60, 30], id: \.self) { fps in
                    Button {
                        previewFPS = fps
                        LiveWallpaperManager.shared.playbackRate = (fps == 60) ? 1.0 : 0.75
                    } label: {
                        Text("\(fps)")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(previewFPS == fps ? .black : .white.opacity(0.8))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(previewFPS == fps ? Color.white : Color.clear))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Capsule().fill(Color.white.opacity(0.12)))

            // Pause / Delete download pill
            Button {
                if isDownloaded {
                    onDownloadOrDelete()
                } else {
                    isPreviewPaused.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isDownloaded ? "trash" : (isPreviewPaused ? "play.fill" : "pause.circle"))
                        .font(.system(size: 12))
                    Text(isDownloaded ? "移除檔案" : (isPreviewPaused ? "播放" : "暫停"))
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(isDownloaded ? .red : .white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.1))
                        .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            // Favorite heart
            Button(action: onToggleFavorite) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isFavorite ? .red : .white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Color.white.opacity(0.12)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)

            // Primary Apply / Applied Pill Button (opens Target & Display Popover!)
            Button {
                if !isCurrentlyPlaying && !showApplyPopover {
                    showApplyPopover = true
                } else {
                    showApplyPopover.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isCurrentlyPlaying ? "checkmark" : "sparkles")
                        .font(.system(size: 12, weight: .bold))
                    Text(isCurrentlyPlaying ? "已套用" : "套用桌布")
                        .font(.system(size: 13, weight: .bold))
                }
                .foregroundStyle(isCurrentlyPlaying ? .green : .white)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(
                    Capsule()
                        .fill(isCurrentlyPlaying ? Color.green.opacity(0.18) : Color.blue)
                        .overlay(
                            Capsule().stroke(isCurrentlyPlaying ? Color.green.opacity(0.6) : Color.clear, lineWidth: 1.5)
                        )
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
        )
        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
    }

    private var applyTargetPopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Target Segmented Tabs: 全部 | 桌面 | 鎖定畫面
            HStack(spacing: 6) {
                ForEach(ApplyTargetScope.allCases) { scope in
                    Button {
                        targetScope = scope
                    } label: {
                        Text(scope.rawValue)
                            .font(.system(size: 12.5, weight: targetScope == scope ? .bold : .medium))
                            .foregroundStyle(targetScope == scope ? .white : .white.opacity(0.75))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(targetScope == scope ? Color.blue : Color.clear)
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)

            Text("選擇顯示器")
                .font(.caption)
                .foregroundStyle(.secondary)

            // Display Cards (matching green-bordered MacBook card in screenshot!)
            HStack(spacing: 12) {
                ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { _, screen in
                    VStack(spacing: 8) {
                        Image(systemName: "laptopcomputer")
                            .font(.system(size: 20))
                            .foregroundStyle(.white.opacity(0.85))

                        HStack(spacing: 5) {
                            Circle()
                                .fill(isCurrentlyPlaying ? Color.green : Color.gray)
                                .frame(width: 6, height: 6)
                            Text(screen.localizedName)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                        }

                        if isCurrentlyPlaying {
                            Button {
                                onStopActive()
                            } label: {
                                Text("移除")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.red)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.red.opacity(0.18)))
                                    .overlay(Capsule().stroke(Color.red.opacity(0.5), lineWidth: 1))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                switch targetScope {
                                case .all: onApplyBoth()
                                case .desktop: onApplyDesktop()
                                case .lockScreen: onApplyLock()
                                }
                            } label: {
                                Text("套用")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.blue))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(width: 140, height: 102)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(isCurrentlyPlaying ? Color.green.opacity(0.75) : Color.white.opacity(0.14), lineWidth: 1.5)
                            )
                    )
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(0.16), lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
    }
}

struct HeroLiveBackdrop: View {
    let item: WallpaperItem
    var isActive: Bool = true
    @State private var videoURL: URL?

    var body: some View {
        ZStack {
            CachedImageView(url: item.thumbnailURL)

            if isActive, let videoURL {
                CleanLoopingVideoView(url: videoURL)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .task(id: item.id) {
            videoURL = nil
            if let cached = DesktopHutService.shared.cachedVideoURL(for: item) {
                videoURL = cached
                return
            }
            if let url = try? await DesktopHutService.shared.fetchVideoURL(for: item) {
                withAnimation(.easeIn(duration: 0.3)) {
                    videoURL = url
                }
            }
        }
    }
}

struct VideoPreviewView: View {
    let url: URL

    var body: some View {
        CleanLoopingVideoView(url: url)
    }
}

final class PlayerLayerContainerView: NSView {
    var player: AVQueuePlayer?
    var looper: AVPlayerLooper?
    var playerLayer: AVPlayerLayer?
    var currentURL: URL?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer?.frame = bounds
        CATransaction.commit()
    }

    func configure(url: URL) {
        if currentURL == url, player != nil { return }
        tearDown()
        currentURL = url

        let headers: [String: String] = [
            "Referer": "https://www.desktophut.com/",
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36"
        ]
        let asset = AVURLAsset(url: url, options: [
            AVURLAssetPreferPreciseDurationAndTimingKey: false,
            "AVURLAssetHTTPHeaderFieldsKey": headers
        ])
        let templateItem = AVPlayerItem(asset: asset)
        templateItem.preferredForwardBufferDuration = 1.5
        let queuePlayer = AVQueuePlayer(playerItem: templateItem)
        queuePlayer.isMuted = true
        queuePlayer.automaticallyWaitsToMinimizeStalling = false
        queuePlayer.preventsDisplaySleepDuringVideoPlayback = false
        queuePlayer.actionAtItemEnd = .none

        let playerLooper = AVPlayerLooper(player: queuePlayer, templateItem: templateItem)
        let layer = AVPlayerLayer(player: queuePlayer)
        layer.frame = bounds
        layer.drawsAsynchronously = true
        layer.videoGravity = .resizeAspectFill

        self.layer?.addSublayer(layer)
        self.player = queuePlayer
        self.looper = playerLooper
        self.playerLayer = layer

        queuePlayer.play()
    }

    func tearDown() {
        player?.pause()
        looper?.disableLooping()
        playerLayer?.removeFromSuperlayer()
        player = nil
        looper = nil
        playerLayer = nil
        currentURL = nil
    }
}

struct CleanLoopingVideoView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PlayerLayerContainerView {
        let view = PlayerLayerContainerView(frame: .zero)
        view.configure(url: url)
        return view
    }

    func updateNSView(_ nsView: PlayerLayerContainerView, context: Context) {
        nsView.configure(url: url)
    }

    static func dismantleNSView(_ nsView: PlayerLayerContainerView, coordinator: ()) {
        nsView.tearDown()
    }
}
