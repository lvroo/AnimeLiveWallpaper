import AppKit
import SwiftUI

@main
struct AnimeLiveWallpaperApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("AnimeLive") {
            ContentView()
        }
        .windowStyle(.hiddenTitleBar)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem?
    private let launchedInBackground = CommandLine.arguments.contains("--background")

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            let manager = LiveWallpaperManager.shared
            NSApp.setActivationPolicy(manager.showDockIcon ? .regular : .accessory)
            if manager.showMenuBarIcon {
                setupMenuBarItem()
            }
            manager.ensureLoginAgentSynced()
            manager.restoreIfNeeded()

            // Attach NSWindowDelegate so yellow minimize button hides cleanly
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.attachMainWindowDelegate()
                if self.launchedInBackground {
                    self.hideMainWindow()
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didHideNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                // Keep main window hidden, but unhide app without activation so WallpaperBackgroundWindow stays visible & playing!
                self?.hideMainWindow()
                NSApp.unhideWithoutActivation()
                LiveWallpaperManager.shared.ensurePlaybackActive()
            }
        }

        NotificationCenter.default.addObserver(
            forName: .menuBarVisibilityChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                if LiveWallpaperManager.shared.showMenuBarIcon {
                    self?.setupMenuBarItem()
                } else {
                    self?.removeMenuBarItem()
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    @objc private func hideMainWindowAction() {
        hideMainWindow()
        Task { @MainActor in
            LiveWallpaperManager.shared.ensurePlaybackActive()
        }
    }

    private var appMainWindow: NSWindow? {
        NSApp.windows.first(where: { !($0 is WallpaperBackgroundWindow) && $0.level == .normal })
    }

    private func attachMainWindowDelegate() {
        for window in NSApp.windows where !(window is WallpaperBackgroundWindow) && window.level == .normal {
            window.delegate = self
            if let miniBtn = window.standardWindowButton(.miniaturizeButton) {
                miniBtn.target = self
                miniBtn.action = #selector(hideMainWindowAction)
            }
        }
    }

    private func hideMainWindow() {
        for window in NSApp.windows where !(window is WallpaperBackgroundWindow) && window.level == .normal {
            window.orderOut(nil)
        }
    }

    private func setupMenuBarItem() {
        guard statusItem == nil else { return }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "sparkles.tv", accessibilityDescription: "AnimeLive")
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "開啟主視窗", action: #selector(showMainWindow), keyEquivalent: "o"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "播放 / 暫停動態桌布", action: #selector(togglePlay), keyEquivalent: "p"))
        menu.addItem(NSMenuItem(title: "靜音 / 取消靜音", action: #selector(toggleMute), keyEquivalent: "m"))
        menu.addItem(NSMenuItem(title: "停止動態桌布", action: #selector(stopLive), keyEquivalent: "s"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "結束程式", action: #selector(quitApp), keyEquivalent: "q"))

        menu.items.forEach { $0.target = self }
        statusItem?.menu = menu
    }

    private func removeMenuBarItem() {
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    @objc private func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        attachMainWindowDelegate()
        if let window = appMainWindow {
            window.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func togglePlay() {
        Task { @MainActor in
            LiveWallpaperManager.shared.togglePlayPause()
        }
    }

    @objc private func toggleMute() {
        Task { @MainActor in
            LiveWallpaperManager.shared.isMuted.toggle()
        }
    }

    @objc private func stopLive() {
        Task { @MainActor in
            LiveWallpaperManager.shared.stopLiveWallpaper()
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
