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
            let hosting = NSHostingController(rootView: MiniPlayer(store: store, openWindow: { [weak self] in
                self?.popover.performClose(nil)
                open()
            }))
            // The pop-over takes exactly the height the player needs, no more.
            if #available(macOS 13, *) { hosting.sizingOptions = [.preferredContentSize] }
            popover.contentViewController = hosting
            popover.contentSize = hosting.view.fittingSize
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                // Fixed size on both sides: the cover view is flexible by nature, and in a pop-over that
                // let it stretch the row (big empty gaps) while drawing the picture small.
                Cover(image: store.thumbnail(cover, side: 140), radius: 7)
                    .frame(width: 56, height: 56)
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song?.title ?? "尚未选择歌曲").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    if let song {
                        Text([song.artist, song.album].joined(separator: " · "))
                            .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            // The line being sung gets the full width of the player.
            // Songs without timed lyrics show no lyric row at all.
            if let lyrics = store.currentLyrics, !lyrics.lines.isEmpty {
                MiniLyric(store: store)
            }
            MiniProgress(store: store, playback: store.clock)
            HStack(spacing: 0) {
                AirPlayButton().frame(width: 20, height: 20).help("选择播放设备（AirPlay）")
                Spacer()
                HStack(spacing: 24) {
                    glyph("backward.fill", 14, "上一首") { store.advance(-1) }
                    glyph(store.playing ? "pause.fill" : "play.fill", 20, store.playing ? "暂停" : "播放") { store.togglePlayback() }
                        .disabled(song == nil)
                    glyph("forward.fill", 14, "下一首") { store.advance(1) }
                }
                Spacer()
                Button(action: openWindow) {
                    Image(systemName: "macwindow").font(.system(size: 12.5)).frame(width: 20, height: 20)
                }
                .buttonStyle(PressGlyphStyle()).foregroundColor(.secondary).help("打开声屿")
            }
        }
        .padding(.horizontal, 16).padding(.top, 15).padding(.bottom, 12)
        .frame(width: 300)
        .fixedSize(horizontal: false, vertical: true)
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

/// The line being sung, under the song name: one line, fading from one to the next.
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
            Text(line ?? "♪")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(.white.opacity(line == nil ? 0.4 : 0.9))
                .lineLimit(1)
                // A long line shrinks a little to fit instead of being cut off with "…"; the row keeps one
                // fixed height, so the pop-over never changes size from one line to the next.
                .minimumScaleFactor(0.6)
                .id(line ?? "")
                .transition(.opacity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 20)
        .animation(.easeOut(duration: 0.3), value: line)
    }
}

private struct MiniProgress: View {
    @ObservedObject var store: PlayerStore
    @ObservedObject var playback: PlaybackClock
    @State private var seeking = false
    @State private var position: Double = 0

    var body: some View {
        HStack(spacing: 8) {
            Text(clock(seeking ? position : playback.position)).frame(width: 34, alignment: .leading)
            ThinSlider(value: Binding(get: { seeking ? position : playback.position }, set: { position = $0 }),
                       range: 0...max(0.1, store.duration),
                       onEditing: { active in
                           if active { position = playback.position; seeking = true }
                           else { store.seek(position); seeking = false }
                       })
                .frame(height: 14)
                .disabled(store.duration <= 0)
            Text(clock(store.duration)).frame(width: 34, alignment: .trailing)
        }
        .font(.system(size: 10.5).monospacedDigit())
        .foregroundStyle(.secondary)
    }
}
