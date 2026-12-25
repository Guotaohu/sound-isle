import AppKit
import SwiftUI

/// Keys of the settings people can change. Every default matches how 声屿 behaved before settings existed.
enum Preference {
    static let resumeLastTrack = "resumeLastTrack"          // Bool, true
    static let keepPlayingWhenClosed = "keepPlayingWhenClosed" // Bool, true
    static let sideLyricSize = "sideLyricSize"              // Double, 20
    static let immersiveLyricSize = "immersiveLyricSize"    // Double, 34
    static let flowingBackground = "flowingBackground"      // Bool, true
    static let artistPhotosOnline = "artistPhotosOnline"    // Bool, true
    static let discInertia = "discInertia"                  // Bool, true
    static let pauseDim = "pauseDim"                        // Bool, true
    static let sidebarTint = "sidebarTint"                  // Bool, true
    static let menuBarPlayer = "menuBarPlayer"              // Bool, true
    static let albumYearsOnline = "albumYearsOnline"        // Bool, true
    static let autoLyrics = "autoLyrics"                    // Bool, true

    static func flag(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

/// The 设置 window (声屿 → 设置…, ⌘,).
struct SettingsView: View {
    @ObservedObject var store: PlayerStore
    var automaticUpdates: Binding<Bool>?
    var checkForUpdates: (() -> Void)?

    @AppStorage(Preference.resumeLastTrack) private var resume = true
    @AppStorage(Preference.keepPlayingWhenClosed) private var keepPlaying = true
    @AppStorage(Preference.sideLyricSize) private var sideSize = 20.0
    @AppStorage(Preference.immersiveLyricSize) private var immersiveSize = 34.0
    @AppStorage(Preference.flowingBackground) private var flowing = true
    @AppStorage(Preference.artistPhotosOnline) private var photos = true
    @AppStorage(Preference.albumYearsOnline) private var years = true
    @AppStorage("domesticFirst") private var domesticFirst = MusicServices.defaultDomestic
    @AppStorage(Preference.autoLyrics) private var autoLyrics = true
    @AppStorage(Preference.discInertia) private var inertia = true
    @AppStorage(Preference.pauseDim) private var pauseDim = true
    @AppStorage(Preference.sidebarTint) private var sidebarTint = true
    @AppStorage(Preference.menuBarPlayer) private var menuBar = true

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                section("播放") {
                    toggle("打开时回到上次播放的歌曲", $resume)
                    divider
                    toggle("关闭窗口后继续播放", $keepPlaying, note: "关掉后，点窗口的红色按钮会同时暂停音乐")
                    divider
                    toggle("在菜单栏显示迷你播放器", $menuBar, note: "点屏幕顶部菜单栏里的音符图标，就能切歌、看歌词")
                }
                section("歌词") {
                    sizes("侧边歌词字号", $sideSize, [("小", 18), ("中", 20), ("大", 23)])
                    divider
                    sizes("沉浸歌词字号", $immersiveSize, [("小", 30), ("中", 34), ("大", 40)])
                }
                section("外观") {
                    toggle("沉浸歌词的背景缓慢流动", $flowing, note: "关掉后背景保持静止，更省电")
                    divider
                    toggle("暂停时画面沉下去", $pauseDim, note: "暂停后沉浸歌词的背景慢慢变暗、颜色变淡、流动放慢")
                        .onChange(of: pauseDim) { _ in store.motionChanged() }
                    divider
                    toggle("唱片转动有惯性", $inertia, note: "暂停时唱片慢慢停下，播放时慢慢转起来")
                        .onChange(of: inertia) { _ in store.motionChanged() }
                    divider
                    toggle("侧边栏随封面微微变色", $sidebarTint)
                }
                section("联网") {
                    toggle("优先使用国内音乐源", $domesticFirst, note: "优先从网易云音乐查找歌词、专辑年份和歌手照片，未找到时尝试其他来源。默认按设备时区选择。")
                    divider
                    toggle("自动搜索歌词", $autoLyrics, note: "没有歌词的歌，播放时自动从 LRCLIB 和网易云音乐查找并配上；配错了可以手动重新搜索")
                        .onChange(of: autoLyrics) { on in if on { store.findLyricsAutomatically() } }
                    divider
                    toggle("自动获取歌手照片", $photos, note: "从维基百科或网易云音乐查找，只在打开歌手页面时进行")
                    divider
                    toggle("自动补全专辑年份", $years, note: "音乐文件里没写年份的专辑，从 iTunes、MusicBrainz 等来源查找；只记在声屿里，不改动音乐文件")
                        .onChange(of: years) { on in if on { store.retryAlbumYears() } }
                    divider
                    row {
                        label("重新获取歌手照片", note: "照片不对时，可以清除后重新查找")
                        Spacer()
                        Button("清除并重新获取") { store.resetArtistPhotos() }
                    }
                }
                section("更新") {
                    if let automaticUpdates {
                        toggle("自动检查更新", automaticUpdates, note: "每天检查一次，有新版本会提示你")
                        divider
                    }
                    row {
                        label("当前版本 \(version)")
                        Spacer()
                        if let checkForUpdates { Button("立即检查更新") { checkForUpdates() } }
                    }
                }
                section("音乐库") {
                    row {
                        label("音乐库资料位置", note: LibraryDisk.directory.path)
                        Spacer()
                        Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([LibraryDisk.library]) }
                    }
                    divider
                    row {
                        label("\(store.tracks.count) 首歌曲 · \(store.albums.count) 张专辑 · \(store.artists.count) 位歌手",
                              note: "音乐文件本身不会被移动或复制，声屿只记住它们的位置")
                    }
                }
            }
            .padding(24)
        }
        .frame(width: 540, height: 640)
        .background(Color(red: 0.09, green: 0.085, blue: 0.08))
        .preferredColorScheme(.dark)
    }

    // MARK: Pieces

    private var divider: some View { Divider().opacity(0.5).padding(.leading, 16) }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 6)
            VStack(spacing: 0) { content() }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.06)))
        }
    }

    private func row<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 12) { content() }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func label(_ title: String, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 13))
            if let note {
                Text(note).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .lineLimit(2).textSelection(.enabled)
            }
        }
    }

    private func toggle(_ title: String, _ value: Binding<Bool>, note: String? = nil) -> some View {
        row {
            label(title, note: note)
            Spacer()
            Toggle("", isOn: value).toggleStyle(.switch).labelsHidden()
        }
    }

    private func sizes(_ title: String, _ value: Binding<Double>, _ choices: [(String, Double)]) -> some View {
        row {
            label(title)
            Spacer()
            Picker("", selection: value) {
                ForEach(choices.indices, id: \.self) { i in Text(choices[i].0).tag(choices[i].1) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 170)
        }
    }
}
