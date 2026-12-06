import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var liveManager = LiveWallpaperManager.shared
    @ObservedObject var vm: WallpaperViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            // Top bar with close button
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)

            ScrollView {
                VStack(spacing: 22) {
                    // Header Hero (matching Muro Settings screenshot!)
                    VStack(spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [Color(red: 0.42, green: 0.30, blue: 0.92), Color(red: 0.22, green: 0.50, blue: 0.98)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 68, height: 68)
                                .shadow(color: Color.purple.opacity(0.35), radius: 12, y: 4)
                            Image(systemName: "sparkles.tv.fill")
                                .font(.system(size: 30, weight: .semibold))
                                .foregroundStyle(.white)
                        }

                        Text("AnimeLive")
                            .font(.title2.bold())

                        Text("版本 2.0 · Mac Intel 專屬版")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                    .padding(.bottom, 4)

                    // Section 1: 一般 (General)
                    SettingsSection(title: "一般") {
                        SettingsToggleRow(
                            icon: "power",
                            iconColor: .blue,
                            title: "登入時打開",
                            subtitle: "在背景中自動啟動並恢復動態桌布",
                            isOn: $liveManager.launchAtLogin
                        )
                        SettingsDivider()
                        SettingsToggleRow(
                            icon: "menubar.rectangle",
                            iconColor: .purple,
                            title: "在選單列中顯示圖像",
                            subtitle: "從上方選單列快速暫停或切換靜音",
                            isOn: $liveManager.showMenuBarIcon
                        )
                        SettingsDivider()
                        SettingsToggleRow(
                            icon: "dock.rectangle",
                            iconColor: .pink,
                            title: "在 Dock 中顯示圖像",
                            subtitle: "關閉後可常駐於上方選單列",
                            isOn: $liveManager.showDockIcon
                        )
                        SettingsDivider()
                        SettingsRowShell(
                            icon: "circle.lefthalf.filled",
                            iconColor: .gray,
                            title: "外觀",
                            subtitle: "淺色、深色或跟隨系統"
                        ) {
                            Picker("", selection: $liveManager.appearance) {
                                ForEach(AppAppearance.allCases) { mode in
                                    Text(mode.rawValue).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 195)
                        }
                    }

                    // Section 2: 播放 (Playback)
                    SettingsSection(title: "播放") {
                        SettingsRowShell(
                            icon: "speedometer",
                            iconColor: .orange,
                            title: "播放速度",
                            subtitle: "背景影片的播放倍速"
                        ) {
                            Picker("", selection: $liveManager.playbackRate) {
                                Text("0.5x").tag(Float(0.5))
                                Text("1x").tag(Float(1.0))
                                Text("1.25x").tag(Float(1.25))
                                Text("1.5x").tag(Float(1.5))
                            }
                            .frame(width: 90)
                        }
                        SettingsDivider()
                        SettingsToggleRow(
                            icon: "speaker.wave.2.fill",
                            iconColor: .purple,
                            title: "動態背景圖片聲音",
                            subtitle: liveManager.isMuted ? "所有動態背景圖片皆保持靜音" : "已開啟動態影片音效",
                            isOn: Binding(
                                get: { !liveManager.isMuted },
                                set: { liveManager.isMuted = !$0 }
                            )
                        )
                        if !liveManager.isMuted {
                            SettingsDivider()
                            SettingsRowShell(
                                icon: "speaker.fill",
                                iconColor: .indigo,
                                title: "音量大小",
                                subtitle: "調整背景影片音量"
                            ) {
                                Slider(value: $liveManager.volume, in: 0...1)
                                    .frame(width: 150)
                                    .tint(.purple)
                            }
                        }
                        SettingsDivider()
                        SettingsToggleRow(
                            icon: "arrow.uturn.left.circle",
                            iconColor: .teal,
                            title: "啟動時自動恢復",
                            subtitle: "開啟 App 時自動播放上次的動態桌布",
                            isOn: $liveManager.autoRestoreOnLaunch
                        )
                        SettingsDivider()
                        SettingsRowShell(
                            icon: "shuffle",
                            iconColor: .blue,
                            title: "自動輪播已下載桌布",
                            subtitle: "定時從資料庫隨機切換動態桌布（需至少 2 部）"
                        ) {
                            Picker("", selection: $liveManager.rotationIntervalMinutes) {
                                Text("關閉").tag(0)
                                Text("每 5 分鐘").tag(5)
                                Text("每 15 分鐘").tag(15)
                                Text("每 30 分鐘").tag(30)
                                Text("每 1 小時").tag(60)
                            }
                            .frame(width: 115)
                        }
                    }

                    // Section 3: 能源 (Energy)
                    SettingsSection(title: "能源") {
                        SettingsToggleRow(
                            icon: "leaf.fill",
                            iconColor: .green,
                            title: "低耗電模式時自動暫停",
                            subtitle: "節省電力時停在當下畫面",
                            isOn: $liveManager.pauseOnLowPowerMode
                        )
                        SettingsDivider()
                        SettingsToggleRow(
                            icon: "battery.25",
                            iconColor: .red,
                            title: "電量低於 20% 時自動暫停",
                            subtitle: "接上電源後自動恢復播放",
                            isOn: $liveManager.pauseBelow20Percent
                        )
                        SettingsDivider()
                        SettingsToggleRow(
                            icon: "macwindow.on.rectangle",
                            iconColor: .mint,
                            title: "被全螢幕 App 遮住時自動暫停",
                            subtitle: "使用全螢幕程式時降低 CPU 與 GPU 用量",
                            isOn: $liveManager.pauseWhenOccluded
                        )
                    }

                    // Section 4: 顯示器 (Displays)
                    SettingsSection(title: "顯示器") {
                        ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { index, screen in
                            if index > 0 { SettingsDivider() }
                            let w = Int(screen.frame.width * screen.backingScaleFactor)
                            let h = Int(screen.frame.height * screen.backingScaleFactor)
                            SettingsRowShell(
                                icon: "laptopcomputer",
                                iconColor: .cyan,
                                title: screen.localizedName,
                                subtitle: index == 0 ? "主要顯示器" : "延伸顯示器"
                            ) {
                                Text("\(w) × \(h)")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    // Section 5: 儲存空間 (Storage)
                    SettingsSection(title: "儲存空間") {
                        SettingsRowShell(
                            icon: "internaldrive",
                            iconColor: .gray,
                            title: "資料庫與快取",
                            subtitle: "保留正在使用的背景圖片"
                        ) {
                            HStack(spacing: 10) {
                                Text(vm.cacheSizeText)
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Button("清除") {
                                    vm.clearCache()
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        SettingsDivider()
                        SettingsRowShell(
                            icon: "folder.fill",
                            iconColor: .yellow,
                            title: "下載項目檔案夾",
                            subtitle: "位於本機 Application Support 資料夾中"
                        ) {
                            Button("開啟") {
                                NSWorkspace.shared.open(DesktopHutService.shared.cacheDirectory)
                            }
                            .buttonStyle(.bordered)
                        }
                        SettingsDivider()
                        SettingsRowShell(
                            icon: "gearshape.fill",
                            iconColor: .blue,
                            title: "macOS 系統背景圖片",
                            subtitle: "開啟系統鎖屏與螢幕保護程式設定"
                        ) {
                            Button("前往設定") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
            }
        }
        .frame(width: 560, height: 680)
        .background(Color(red: 0.11, green: 0.11, blue: 0.13))
    }
}

// MARK: - Settings UI Components

private struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                content
            }
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.055))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    )
            )
        }
    }
}

private struct SettingsDivider: View {
    var body: some View {
        Divider()
            .opacity(0.25)
            .padding(.leading, 52)
    }
}

private struct SettingsRowShell<Trailing: View>: View {
    let icon: String
    let iconColor: Color
    let title: String
    let subtitle: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(iconColor.opacity(0.18))
                    .frame(width: 30, height: 30)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(iconColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

private struct SettingsToggleRow: View {
    let icon: String
    let iconColor: Color
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        SettingsRowShell(icon: icon, iconColor: iconColor, title: title, subtitle: subtitle) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }
}
