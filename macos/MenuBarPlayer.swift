import AppKit
import SwiftUI

/// The music note in the menu bar. Click it for a small player: cover, the line being sung,
/// previous / play / next, progress, output device, and a way back to the main window.
@MainActor
final class MenuBarPlayer: NSObject, NSPopoverDelegate {
    private let store: PlayerStore
    private let openWindow: () -> Void
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var defaultsObserver: NSObjectProtocol?

    init(store: PlayerStore, openWindow: @escaping () -> Void) {
        self.store = store
        self.openWindow = openWindow
        super.init()
        popover.behavior = .transient
        popover.animates = true
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        apply()
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                                  object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.apply() }
        }
    }

    /// Show or remove the menu bar icon to match the setting.
    private func apply() {
        let wanted = Preference.flag(Preference.menuBarPlayer)
        if wanted, item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            if let button = item.button {
                button.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "声屿")
                button.image?.isTemplate = true
                button.target = self
                button.action = #selector(toggle(_:))
                button.toolTip = "声屿"
            }
            self.item = item
        } else if !wanted, let item {
            popover.performClose(nil)
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        Task { @MainActor in self.popover.contentViewController = nil }
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            // Built when opened and dropped when closed, so nothing redraws in the background.
            let open = openWindow
            popover.contentViewController = NSHostingController(rootView: MiniPlayer(store: store, openWindow: { [weak self] in
                self?.popover.performClose(nil)
                open()
            }))
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}

private struct MiniPlayer: View {
    @ObservedObject var store: PlayerStore
    var openWindow: () -> Void

    var body: some View {
        let song = store.current
        let cover = song.flatMap { store.artwork(for: $0) }
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 13) {
                Cover(image: store.thumbnail(cover, side: 160), radius: 8)
                    .frame(width: 64)
                    .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
                VStack(alignment: .leading, spacing: 3) {
                    Text(song?.title ?? "尚未选择歌曲").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    if let song {
                        Text(song.artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        Text(song.album).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            MiniLyric(store: store)
            MiniProgress(store: store, playback: store.clock)
            HStack(spacing: 0) {
                AirPlayButton().frame(width: 22, height: 22).help("选择播放设备（AirPlay）")
                Spacer()
                HStack(spacing: 26) {
                    glyph("backward.fill", 15, "上一首") { store.advance(-1) }
                    glyph(store.playing ? "pause.fill" : "play.fill", 22, store.playing ? "暂停" : "播放") { store.togglePlayback() }
                        .disabled(song == nil)
                    glyph("forward.fill", 15, "下一首") { store.advance(1) }
                }
                Spacer()
                Button(action: openWindow) {
                    Image(systemName: "macwindow").font(.system(size: 13)).frame(width: 22, height: 22)
                }
                .buttonStyle(PressGlyphStyle()).foregroundColor(.secondary).help("打开声屿")
            }
        }
        .padding(18)
        .frame(width: 320)
        .background(
            Color(red: 0.06, green: 0.055, blue: 0.05)
                .overlay(Color.clear.artworkPalette(cover, store: store, animated: false))
                .overlay(Color.black.opacity(0.25))
        )
        .foregroundColor(.white)
        .preferredColorScheme(.dark)
    }

    private func glyph(_ icon: String, _ size: CGFloat, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size)).frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(PressGlyphStyle())
        .help(label).accessibilityLabel(label)
    }
}

/// The line being sung, fading from one line to the next.
private struct MiniLyric: View {
    @ObservedObject var store: PlayerStore

    var body: some View {
        let line: String? = {
            guard let lyrics = store.currentLyrics, let index = store.activeLine,
                  lyrics.lines.indices.contains(index) else { return nil }
            let text = lyrics.lines[index].text
            return text.isEmpty ? nil : text
        }()
        ZStack(alignment: .leading) {
            Text(line ?? (store.currentLyrics == nil ? "没有歌词" : "♪"))
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white.opacity(line == nil ? 0.4 : 0.92))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .id(line ?? "")
                .transition(.opacity.combined(with: .offset(y: 6)))
        }
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .animation(.easeOut(duration: 0.35), value: line)
    }
}

private struct MiniProgress: View {
    @ObservedObject var store: PlayerStore
    @ObservedObject var playback: PlaybackClock
    @State private var seeking = false
    @State private var position: Double = 0

    var body: some View {
        VStack(spacing: 4) {
            ThinSlider(value: Binding(get: { seeking ? position : playback.position }, set: { position = $0 }),
                       range: 0...max(0.1, store.duration),
                       onEditing: { active in
                           if active { position = playback.position; seeking = true }
                           else { store.seek(position); seeking = false }
                       })
                .disabled(store.duration <= 0)
            HStack {
                Text(clock(seeking ? position : playback.position))
                Spacer()
                Text(clock(store.duration))
            }
            .font(.system(size: 10.5).monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}
