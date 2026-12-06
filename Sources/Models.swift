import Foundation

enum MainTab: String, CaseIterable, Identifiable {
    case home = "首頁"
    case explore = "探索"
    case uhd4K = "4K 精選"
    case library = "資料庫"

    var id: String { rawValue }
}

enum WallpaperCategory: String, CaseIterable, Identifiable {
    case anime = "動漫"
    case remastered4K = "4K 重製"
    case nature = "自然"
    case animals = "Animals"
    case cars = "汽車"
    case sciFi = "科幻"
    case moviesTV = "影視"
    case abstract = "抽象"
    case games = "遊戲"
    case lofi = "Lofi"
    case tech = "科技"
    case animation3D = "3D 動畫"
    case pixelArt = "像素"
    case uhd4K = "4K UHD"
    case nsfw = "NSFW 專區"

    var id: String { rawValue }

    var baseURLString: String {
        switch self {
        case .anime: return "https://www.desktophut.com/category/anime-live-wallpapers"
        case .remastered4K: return "https://www.desktophut.com/category/remastered-4k-wallpapers"
        case .nature: return "https://www.desktophut.com/category/nature-live-wallpapers"
        case .animals: return "https://www.desktophut.com/category/animals-live-wallpapers"
        case .cars: return "https://www.desktophut.com/category/cars-motorcycles-live-wallpapers"
        case .sciFi: return "https://www.desktophut.com/category/sci-fi-fantasy-live-wallpapers"
        case .moviesTV: return "https://www.desktophut.com/category/movies-and-tv-live-wallpapers"
        case .abstract: return "https://www.desktophut.com/category/abstract-live-wallpapers"
        case .games: return "https://www.desktophut.com/category/games-live-wallpapers"
        case .lofi: return "https://www.desktophut.com/category/Lofi"
        case .tech: return "https://www.desktophut.com/category/tech-live-wallpapers"
        case .animation3D: return "https://www.desktophut.com/category/3d-animation-live-wallpapers"
        case .pixelArt: return "https://www.desktophut.com/category/pixel-art-live-wallpapers"
        case .uhd4K: return "https://www.desktophut.com/search/3840x2160"
        case .nsfw: return "https://www.desktophut.com/search/3840x2160"
        }
    }
}

struct WallpaperItem: Identifiable, Hashable, Codable {
    let id: String
    let title: String
    let pageURL: URL
    let thumbnailURL: URL
    let resolution: String?
    var videoURL: URL?

    var is4K: Bool {
        guard let res = resolution?.lowercased() else { return false }
        return res.contains("3840") || res.contains("4096") || res.contains("4k") || res.contains("2160")
    }

    var isNSFW: Bool {
        title.localizedCaseInsensitiveContains("nsfw")
            || thumbnailURL.absoluteString.localizedCaseInsensitiveContains("nsfw")
            || pageURL.absoluteString.localizedCaseInsensitiveContains("nsfw")
    }
}

enum ResolutionFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case only4K = "僅 4K"

    var id: String { rawValue }
}

enum LibraryFilter: String, CaseIterable, Identifiable {
    case downloaded = "已下載"
    case favorites = "我的最愛"

    var id: String { rawValue }
}

enum WallpaperActionStatus: Equatable {
    case idle
    case fetchingVideoURL(String)
    case downloading(String, Double)
    case applying(String)
    case success(String)
    case warning(String)
    case error(String)

    var message: String {
        switch self {
        case .idle: return ""
        case .fetchingVideoURL(let title): return "正在解析影片連結：\(title)..."
        case .downloading(let title, let progress):
            let pct = Int(progress * 100)
            return "正在下載 \(title) (\(pct)%)..."
        case .applying(let msg): return msg
        case .success(let msg): return msg
        case .warning(let msg): return msg
        case .error(let msg): return msg
        }
    }
}
