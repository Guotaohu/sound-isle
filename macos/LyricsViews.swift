import SwiftUI

struct LyricsPane: View {
    @ObservedObject var store: PlayerStore
    var enlarged: Bool
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var motionOff
    @State private var following = true
    @State private var motionReady = false

    private var lyricSize: CGFloat { enlarged ? 31 : 18 }
    private var soft: Color { enlarged && scheme == .dark ? .white.opacity(0.69) : .secondary }

    var body: some View {
        VStack(spacing: 0) {
            header
            if store.current == nil {
                blank("先选择一首歌曲", "music.note")
            } else if let lyrics = store.currentLyrics {
                if lyrics.lines.isEmpty {
                    ScrollView { Text(lyrics.plain).font(.system(size: enlarged ? 24 : 15))
                        .foregroundStyle(.primary).lineSpacing(8).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(enlarged ? 28 : 18) }
                } else { scrollingLyrics(lyrics) }
            } else {
                VStack(spacing: 16) {
                    blank("这首歌还没有歌词", "quote.bubble")
                    HStack {
                        Button("导入 LRC") { store.attachLyrics() }
                        Button("联网搜索") { store.lyricsDialog = true }
                    }
                    Spacer()
                }
                .padding(.top, 36)
            }
        }
        .onChange(of: store.currentID) { _ in following = true }
        .onAppear { motionReady = true }
    }

    private var header: some View {
        HStack(spacing: 10) {
            if !enlarged { Label("歌词", systemImage: "quote.bubble").font(.headline) }
            Spacer()
            Button { store.attachLyrics() } label: { Image(systemName: "doc.badge.plus") }
                .help("导入歌词").accessibilityLabel("导入歌词").disabled(store.current == nil)
            Button { store.lyricsDialog = true } label: { Image(systemName: "globe") }
                .help("联网搜索歌词").accessibilityLabel("联网搜索歌词").disabled(store.current == nil)
            if let lyrics = store.currentLyrics, !lyrics.lines.isEmpty {
                Menu {
                    Button("提前 0.2 秒") { store.adjustLyrics(-0.2) }
                    Button("延后 0.2 秒") { store.adjustLyrics(0.2) }
                    if lyrics.adjustment != 0 {
                        Button("恢复原始时间") { store.resetLyricsAdjustment() }
                    }
                } label: { Image(systemName: "clock") }
                .menuStyle(.borderlessButton).fixedSize().help("歌词时间微调")
            }
            if !enlarged {
                Button { store.immersive = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .help("展开沉浸歌词").accessibilityLabel("展开沉浸歌词")
                Button { store.lyricsPanel = false } label: { Image(systemName: "xmark") }
                    .help("关闭歌词").accessibilityLabel("关闭歌词")
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, enlarged ? 22 : 14)
        .frame(height: 44)
    }

    private func scrollingLyrics(_ lyrics: Lyrics) -> some View {
        GeometryReader { bounds in
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: enlarged ? 23 : 15) {
                        ForEach(lyrics.lines.indices, id: \.self) { i in
                            let line = lyrics.lines[i]
                            if !line.text.isEmpty {
                                Button {
                                    following = true
                                    store.seek(max(0, line.time + lyrics.adjustment))
                                } label: {
                                    Text(line.text)
                                        .font(.system(size: lyricSize, weight: enlarged ? .semibold : .medium))
                                        .foregroundColor(store.activeLine == i ? .primary : soft)
                                        .lineSpacing(enlarged ? 7 : 4)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(i)
                            }
                        }
                    }
                    .padding(.horizontal, enlarged ? 25 : 17)
                    .padding(.top, bounds.size.height * 0.21)
                    .padding(.bottom, bounds.size.height * 0.6)
                }
                .overlay(alignment: .bottomTrailing) {
                    if !following {
                        Button("回到当前歌词") { following = true; scroll(reader) }
                            .padding(12)
                    }
                }
                .background(ScrollObserver { following = false })
                .onChange(of: store.activeLine) { _ in if following { scroll(reader) } }
                .onChange(of: store.currentID) { _ in scroll(reader, animate: false) }
                .onAppear { scroll(reader, animate: false) }
            }
        }
    }

    private func scroll(_ reader: ScrollViewProxy, animate: Bool = true) {
        let index = store.activeLine ?? 0
        withAnimation(animate && motionReady && !motionOff ? .easeInOut(duration: 0.25) : nil) {
            reader.scrollTo(index, anchor: UnitPoint(x: 0, y: 0.39))
        }
    }

    private func blank(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 9) {
            Image(systemName: symbol).font(.system(size: 24, weight: .light))
            Text(title).font(.headline)
        }.foregroundStyle(.secondary).frame(maxWidth: .infinity)
    }
}

private struct ScrollObserver: NSViewRepresentable {
    var onScroll: () -> Void
    final class MonitorView: NSView {
        var monitor: Any?
        var onScroll: () -> Void = {}
        override func viewDidMoveToWindow() {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, self.window === event.window,
                      self.bounds.contains(self.convert(event.locationInWindow, from: nil)) else { return event }
                if event.momentumPhase == [] { self.onScroll() }
                return event
            }
        }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
    func makeNSView(context: Context) -> MonitorView { MonitorView() }
    func updateNSView(_ view: MonitorView, context: Context) { view.onScroll = onScroll }
}

struct ImmersiveLyrics: View {
    @ObservedObject var store: PlayerStore
    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Button { store.immersive = false } label: { Label("返回音乐库", systemImage: "chevron.left") }
                Spacer()
                Text("沉浸歌词").font(.headline)
                Spacer()
                AppearanceMenu(store: store)
                Button { NSApp.keyWindow?.toggleFullScreen(nil) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .help("全屏").accessibilityLabel("全屏")
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 22)
            .frame(height: 50)

            GeometryReader { bounds in
                HStack(spacing: 38) {
                    VStack(spacing: 16) {
                        Cover(image: store.image(store.current.flatMap { store.artwork(for: $0) }), radius: 21)
                            .frame(width: min(460, bounds.size.width * 0.32, bounds.size.height * 0.72))
                            .shadow(color: .black.opacity(0.29), radius: 28, y: 13)
                        if let song = store.current {
                            Text(song.title).font(.system(size: 31, weight: .semibold)).lineLimit(2)
                            HStack(spacing: 7) {
                                Button(song.artist) { store.navigate(.artist(song.artistID)) }
                                Text("·")
                                Button(song.album) { store.navigate(.album(song.albumID)) }
                            }.foregroundStyle(.secondary).buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)

                    LyricsPane(store: store, enlarged: true)
                        .frame(width: min(730, max(240, bounds.size.width * 0.53)))
                }
                .padding(.horizontal, bounds.size.width < 850 ? 18 : 32)
                .padding(.bottom, 12)
            }
        }
        .artworkPalette(store.current.flatMap { store.artwork(for: $0) }, store: store)
    }
}
