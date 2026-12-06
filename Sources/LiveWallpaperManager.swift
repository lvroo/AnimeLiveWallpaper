import AppKit
import AVFoundation
import Combine
import IOKit.ps
import ServiceManagement

enum AppAppearance: String, CaseIterable, Identifiable {
    case light = "淺色"
    case dark = "深色"
    case system = "跟隨系統"

    var id: String { rawValue }
}

@MainActor
final class LiveWallpaperManager: ObservableObject {
    static let shared = LiveWallpaperManager()

    @Published var isPlaying: Bool = false
    @Published var isPausedByPowerRule: Bool = false
    @Published var isMuted: Bool = true {
        didSet {
            players.forEach { $0.isMuted = isMuted }
            UserDefaults.standard.set(isMuted, forKey: Keys.isMuted)
        }
    }
    @Published var volume: Float = 0.5 {
        didSet {
            players.forEach { $0.volume = volume }
            UserDefaults.standard.set(volume, forKey: Keys.volume)
        }
    }
    @Published var playbackRate: Float = 1.0 {
        didSet {
            if isPlaying && !isPausedByPowerRule {
                players.forEach { $0.rate = playbackRate }
            }
            UserDefaults.standard.set(playbackRate, forKey: Keys.playbackRate)
        }
    }
    @Published var rotationIntervalMinutes: Int {
        didSet {
            UserDefaults.standard.set(rotationIntervalMinutes, forKey: Keys.rotationMinutes)
            NotificationCenter.default.post(name: .rotationIntervalChanged, object: nil)
        }
    }
    @Published var autoRestoreOnLaunch: Bool {
        didSet { UserDefaults.standard.set(autoRestoreOnLaunch, forKey: Keys.autoRestore) }
    }
    @Published var launchAtLogin: Bool {
        didSet {
            UserDefaults.standard.set(launchAtLogin, forKey: Keys.launchAtLogin)
            updateLoginItem(enabled: launchAtLogin)
        }
    }
    @Published var showMenuBarIcon: Bool {
        didSet {
            UserDefaults.standard.set(showMenuBarIcon, forKey: Keys.showMenuBar)
            NotificationCenter.default.post(name: .menuBarVisibilityChanged, object: nil)
        }
    }
    @Published var showDockIcon: Bool {
        didSet {
            UserDefaults.standard.set(showDockIcon, forKey: Keys.showDock)
            NSApp.setActivationPolicy(showDockIcon ? .regular : .accessory)
        }
    }
    @Published var appearance: AppAppearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: Keys.appearance) }
    }
    @Published var pauseOnLowPowerMode: Bool {
        didSet {
            UserDefaults.standard.set(pauseOnLowPowerMode, forKey: Keys.pauseLowPower)
            evaluatePowerRules()
        }
    }
    @Published var pauseBelow20Percent: Bool {
        didSet {
            UserDefaults.standard.set(pauseBelow20Percent, forKey: Keys.pauseBattery20)
            evaluatePowerRules()
        }
    }
    @Published var pauseWhenOccluded: Bool {
        didSet {
            UserDefaults.standard.set(pauseWhenOccluded, forKey: Keys.pauseOccluded)
            evaluatePowerRules()
        }
    }

    @Published var currentVideoURL: URL?
    @Published var currentTitle: String?

    private enum Keys {
        static let lastVideoPath = "lastLiveVideoPath"
        static let lastVideoTitle = "lastLiveVideoTitle"
        static let autoRestore = "autoRestoreLiveWallpaper"
        static let isMuted = "liveWallpaperMuted"
        static let volume = "liveWallpaperVolume"
        static let playbackRate = "liveWallpaperRate"
        static let launchAtLogin = "launchAtLogin"
        static let showMenuBar = "showMenuBarIcon"
        static let showDock = "showDockIcon"
        static let appearance = "appAppearance"
        static let pauseLowPower = "pauseOnLowPowerMode"
        static let pauseBattery20 = "pauseBelow20Percent"
        static let pauseOccluded = "pauseWhenOccluded"
        static let rotationMinutes = "rotationIntervalMinutes"
    }

    private var windows: [NSWindow] = []
    private var players: [AVQueuePlayer] = []
    private var loopers: [AVPlayerLooper] = []
    private var screenObserver: Any?
    private var powerTimer: Timer?
    private var activityToken: NSObjectProtocol?

    private init() {
        let d = UserDefaults.standard
        if d.object(forKey: Keys.autoRestore) == nil { d.set(true, forKey: Keys.autoRestore) }
        if d.object(forKey: Keys.launchAtLogin) == nil { d.set(true, forKey: Keys.launchAtLogin) }
        if d.object(forKey: Keys.isMuted) == nil { d.set(true, forKey: Keys.isMuted) }
        if d.object(forKey: Keys.volume) == nil { d.set(Float(0.5), forKey: Keys.volume) }
        if d.object(forKey: Keys.playbackRate) == nil { d.set(Float(1.0), forKey: Keys.playbackRate) }
        if d.object(forKey: Keys.showMenuBar) == nil { d.set(true, forKey: Keys.showMenuBar) }
        if d.object(forKey: Keys.showDock) == nil { d.set(true, forKey: Keys.showDock) }
        if d.object(forKey: Keys.pauseLowPower) == nil { d.set(true, forKey: Keys.pauseLowPower) }
        if d.object(forKey: Keys.pauseBattery20) == nil { d.set(true, forKey: Keys.pauseBattery20) }

        self.autoRestoreOnLaunch = d.bool(forKey: Keys.autoRestore)
        self.isMuted = d.bool(forKey: Keys.isMuted)
        self.volume = d.float(forKey: Keys.volume)
        self.playbackRate = max(0.25, d.float(forKey: Keys.playbackRate))
        self.launchAtLogin = d.bool(forKey: Keys.launchAtLogin)
        self.showMenuBarIcon = d.bool(forKey: Keys.showMenuBar)
        self.showDockIcon = d.bool(forKey: Keys.showDock)
        self.appearance = AppAppearance(rawValue: d.string(forKey: Keys.appearance) ?? "") ?? .dark
        self.pauseOnLowPowerMode = d.bool(forKey: Keys.pauseLowPower)
        self.pauseBelow20Percent = d.bool(forKey: Keys.pauseBattery20)
        self.pauseWhenOccluded = d.bool(forKey: Keys.pauseOccluded)
        self.rotationIntervalMinutes = d.integer(forKey: Keys.rotationMinutes)

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, let url = self.currentVideoURL, self.isPlaying else { return }
                self.startLiveWallpaper(videoURL: url, title: self.currentTitle)
            }
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.players.forEach { $0.pause() }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying, !self.isPausedByPowerRule else { return }
                self.players.forEach {
                    $0.play()
                    $0.rate = self.playbackRate
                }
            }
        }

        powerTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluatePowerRules()
            }
        }
    }

    func restoreIfNeeded() {
        guard autoRestoreOnLaunch,
              let path = UserDefaults.standard.string(forKey: Keys.lastVideoPath),
              FileManager.default.fileExists(atPath: path) else {
            return
        }
        let title = UserDefaults.standard.string(forKey: Keys.lastVideoTitle)
        startLiveWallpaper(videoURL: URL(fileURLWithPath: path), title: title)
    }

    func startLiveWallpaper(videoURL: URL, title: String? = nil) {
        stopLiveWallpaper(clearSavedState: false)

        currentVideoURL = videoURL
        currentTitle = title

        UserDefaults.standard.set(videoURL.path, forKey: Keys.lastVideoPath)
        UserDefaults.standard.set(title, forKey: Keys.lastVideoTitle)

        let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))

        for screen in NSScreen.screens {
            let window = WallpaperBackgroundWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false,
                screen: screen
            )
            window.level = desktopLevel
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            window.isOpaque = true
            window.backgroundColor = .black
            window.ignoresMouseEvents = true
            window.hasShadow = false
            window.isReleasedWhenClosed = false

            let containerView = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            containerView.wantsLayer = true
            containerView.autoresizingMask = [.width, .height]

            let asset = AVURLAsset(url: videoURL)
            let playerItem = AVPlayerItem(asset: asset)
            let queuePlayer = AVQueuePlayer(playerItem: playerItem)
            queuePlayer.isMuted = isMuted
            queuePlayer.volume = volume
            queuePlayer.actionAtItemEnd = .none

            let looper = AVPlayerLooper(player: queuePlayer, templateItem: playerItem)

            let playerLayer = AVPlayerLayer(player: queuePlayer)
            playerLayer.frame = containerView.bounds
            playerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            playerLayer.videoGravity = .resizeAspectFill

            containerView.layer?.addSublayer(playerLayer)
            window.contentView = containerView
            window.setFrame(screen.frame, display: true)
            window.orderBack(nil)

            queuePlayer.play()
            queuePlayer.rate = playbackRate

            windows.append(window)
            players.append(queuePlayer)
            loopers.append(looper)
        }

        if activityToken == nil {
            activityToken = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep],
                reason: "Playing 4K Live Desktop Wallpaper"
            )
        }
        isPlaying = true
        evaluatePowerRules()
    }

    func ensurePlaybackActive() {
        for w in windows {
            w.orderBack(nil)
        }
        guard isPlaying, !isPausedByPowerRule else { return }
        for p in players {
            if p.timeControlStatus != .playing {
                p.play()
                p.rate = playbackRate
            }
        }
    }

    func togglePlayPause() {
        if isPlaying {
            players.forEach { $0.pause() }
            isPlaying = false
        } else {
            players.forEach {
                $0.play()
                $0.rate = playbackRate
            }
            isPlaying = true
            isPausedByPowerRule = false
        }
    }

    func stopLiveWallpaper(clearSavedState: Bool = true) {
        players.forEach { $0.pause() }
        loopers.forEach { $0.disableLooping() }
        windows.forEach { $0.close() }

        players.removeAll()
        loopers.removeAll()
        windows.removeAll()
        if let token = activityToken {
            ProcessInfo.processInfo.endActivity(token)
            activityToken = nil
        }
        isPlaying = false
        isPausedByPowerRule = false

        if clearSavedState {
            currentVideoURL = nil
            currentTitle = nil
            UserDefaults.standard.removeObject(forKey: Keys.lastVideoPath)
            UserDefaults.standard.removeObject(forKey: Keys.lastVideoTitle)
            WallpaperSetter.shared.restoreOriginalDesktopWallpapers()
        }
    }

    private func evaluatePowerRules() {
        guard !players.isEmpty, isPlaying else { return }

        var shouldPause = false
        if pauseOnLowPowerMode && ProcessInfo.processInfo.isLowPowerModeEnabled {
            shouldPause = true
        }
        if pauseBelow20Percent && isBatteryBelow20OnBatteryPower() {
            shouldPause = true
        }
        if pauseWhenOccluded && isAnotherAppFullscreenOrCovering() {
            shouldPause = true
        }

        if shouldPause && !isPausedByPowerRule {
            players.forEach { $0.pause() }
            isPausedByPowerRule = true
        } else if !shouldPause && isPausedByPowerRule {
            players.forEach {
                $0.play()
                $0.rate = playbackRate
            }
            isPausedByPowerRule = false
        }
    }

    private func isBatteryBelow20OnBatteryPower() -> Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return false
        }
        for ps in list {
            if let info = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any],
               let state = info[kIOPSPowerSourceStateKey] as? String,
               state == kIOPSBatteryPowerValue,
               let current = info[kIOPSCurrentCapacityKey] as? Int,
               let max = info[kIOPSMaxCapacityKey] as? Int, max > 0 {
                let pct = (current * 100) / max
                if pct < 20 { return true }
            }
        }
        return false
    }

    private func isAnotherAppFullscreenOrCovering() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier != Bundle.main.bundleIdentifier else {
            return false
        }
        // Check if frontmost app has a large/fullscreen window
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let mainScreenSize = NSScreen.main?.frame.size ?? .zero
        for w in windowList {
            if let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid == front.processIdentifier,
               let boundsDict = w[kCGWindowBounds as String] as? [String: Any],
               let width = boundsDict["Width"] as? CGFloat,
               let height = boundsDict["Height"] as? CGFloat {
                if width >= mainScreenSize.width * 0.99 && height >= mainScreenSize.height * 0.99 {
                    return true
                }
            }
        }
        return false
    }

    func ensureLoginAgentSynced() {
        updateLoginItem(enabled: launchAtLogin)
    }

    private func updateLoginItem(enabled: Bool) {
        let launchAgentsDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        let plistURL = launchAgentsDir.appendingPathComponent("com.local.AnimeLiveWallpaper.plist")

        if enabled {
            guard let execPath = Bundle.main.executablePath else { return }
            try? FileManager.default.createDirectory(at: launchAgentsDir, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "Label": "com.local.AnimeLiveWallpaper",
                "ProgramArguments": [execPath, "--background"],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: plistURL, options: .atomic)
            }
        } else {
            try? FileManager.default.removeItem(at: plistURL)
        }

        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // LaunchAgent plist handles ad-hoc builds reliably
            }
        }
    }
}

final class WallpaperBackgroundWindow: NSWindow {
    override var canBecomeMain: Bool { false }
    override var canBecomeKey: Bool { false }
}

extension Notification.Name {
    static let menuBarVisibilityChanged = Notification.Name("menuBarVisibilityChanged")
    static let rotationIntervalChanged = Notification.Name("rotationIntervalChanged")
}
