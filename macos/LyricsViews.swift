import SwiftUI

struct LyricsPane: View {
    @ObservedObject var store: PlayerStore
    var enlarged: Bool
    var displaySize: CGFloat? = nil
    @Environment(\.accessibilityReduceMotion) var motionOff
    @State private var following = true
    @State private var motionReady = false
    @State private var timing = false
    @State private var scrollY: CGFloat = 0
    @State private var frames: [Int: CGRect] = [:]
    @State private var contentHeight: CGFloat = 0
    @State private var manual = false

    @AppStorage(Preference.sideLyricSize) private var sideSize = 20.0
    @AppStorage(Preference.immersiveLyricSize) private var immersiveSize = 34.0
    private var lyricSize: CGFloat { displaySize ?? CGFloat(enlarged ? immersiveSize : sideSize) }
    private func lineColor(_ index: Int) -> Color {
        guard let active = store.activeLine else { return .white.opacity(enlarged ? 0.42 : 0.5) }
        if index == active { return .white }
        return .white.opacity(index < active ? (enlarged ? 0.32 : 0.3) : (enlarged ? 0.42 : 0.5))
    }
    private var adjusted: Bool { abs(store.currentLyrics?.adjustment ?? 0) >= 0.05 }

    var body: some View {
        VStack(spacing: 0) {
            if displaySize == nil { header }
            if store.current == nil {
                blank("先选择一首歌曲", "music.note")
            } else if let lyrics = store.currentLyrics {
                if lyrics.lines.isEmpty {
                    ScrollView(.vertical, showsIndicators: false) {
                        Text(lyrics.plain).font(.system(size: displaySize ?? (enlarged ? 26 : 15), weight: enlarged ? .semibold : .regular))
                            .foregroundStyle(.primary).lineSpacing(enlarged ? 12 : 8).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(enlarged ? 28 : 18)
                    }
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
        .onChange(of: store.currentID) { _ in following = true; timing = false }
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
                Button { timing.toggle() } label: { Image(systemName: "timer") }
                    .foregroundColor(adjusted ? Color.accentColor : nil)
                    .help("调整歌词时间").accessibilityLabel("调整歌词时间")
                    .popover(isPresented: $timing, arrowEdge: .bottom) { LyricTimingPanel(store: store) }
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
        // In the side panel the header lines up with the toolbar row at the top of the window.
        .padding(.top, enlarged ? 0 : 9)
    }

    // MARK: Smooth lyric scrolling
    //
    // The lyrics are not a ScrollView. Every line is laid out once; the whole column is moved with an
    // animated offset (GPU transform), so the change to the next line glides instead of jumping.
    // Lines further down start moving a few milliseconds later, giving the soft, elastic feel of Apple Music.
    // Scrolling with the trackpad moves the same offset by hand.

    private func lineLabel(_ line: LyricLine, _ index: Int) -> some View {
        Text(line.text)
            .font(.system(size: lyricSize, weight: enlarged ? .bold : .semibold))
            .lineSpacing(enlarged ? 8 : 7)
            .multilineTextAlignment(.leading)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func column<Content: View>(_ lyrics: Lyrics, height: CGFloat, @ViewBuilder row: @escaping (Int, LyricLine) -> Content) -> some View {
        VStack(alignment: .leading, spacing: enlarged ? 30 : 21) {
            ForEach(lyrics.lines.indices, id: \.self) { i in
                if !lyrics.lines[i].text.isEmpty { row(i, lyrics.lines[i]) }
            }
        }
        .padding(.horizontal, enlarged ? 25 : 22)
        .padding(.top, height * 0.37)
        .padding(.bottom, height * 0.6)
        // Full natural height: long lines wrap onto a second line instead of ending in "…".
        .fixedSize(horizontal: false, vertical: true)
    }

    private func lineAnimation(_ index: Int) -> Animation? {
        if manual { return nil }
        if motionOff { return .easeInOut(duration: 0.2) }
        let active = store.activeLine ?? 0
        let delay = index >= active ? min(Double(index - active) * 0.035, 0.28) : 0
        return .spring(response: 0.62, dampingFraction: 0.95).delay(delay)
    }

    private func scrollingLyrics(_ lyrics: Lyrics) -> some View {
        GeometryReader { bounds in
            let height = bounds.size.height
            ZStack(alignment: .topLeading) {
                // Invisible copy used only to measure where each line sits.
                column(lyrics, height: height) { i, line in
                    lineLabel(line, i)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: LineFrames.self, value: [i: g.frame(in: .named("lyrics-\(enlarged)"))])
                        })
                }
                .background(GeometryReader { g in
                    Color.clear.preference(key: LyricsHeight.self, value: g.size.height)
                })
                .hidden()
                .allowsHitTesting(false)

                // The lines you see, all moved by the same offset.
                column(lyrics, height: height) { i, line in
                    let active = store.activeLine == i
                    Button {
                        follow()
                        store.seek(max(0, line.time + lyrics.adjustment))
                    } label: {
                        lineLabel(line, i)
                            .foregroundColor(lineColor(i))
                            .scaleEffect(active && enlarged ? 1.03 : 1, anchor: .leading)
                            .shadow(color: active ? .white.opacity(enlarged ? 0.18 : 0.12) : .clear, radius: 12)
                            .animation(motionOff ? nil : .easeInOut(duration: 0.5), value: active)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(y: -scrollY)
                    .animation(lineAnimation(i), value: scrollY)
                }
            }
            .frame(width: bounds.size.width, height: height, alignment: .topLeading)
            .coordinateSpace(name: "lyrics-\(enlarged)")
            .clipped()
            // Lines fade in and out at the top and bottom edges instead of being cut off.
            .mask(LinearGradient(stops: [
                .init(color: .clear, location: 0), .init(color: .black, location: enlarged ? 0.07 : 0.1),
                .init(color: .black, location: enlarged ? 0.9 : 0.86), .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom))
            .contentShape(Rectangle())
            .onPreferenceChange(LineFrames.self) { value in
                frames = value
                if following { glide(height, animate: false) }
            }
            .onPreferenceChange(LyricsHeight.self) { contentHeight = $0 }
            .overlay(alignment: .bottom) {
                if !following {
                    Button { follow(); glide(height) } label: {
                        Label("回到当前歌词", systemImage: "arrow.uturn.down")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
                            .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)
                    // Stay above the control bar when it slides up in immersive mode.
                    .padding(.bottom, enlarged && store.immersiveBar ? Layout.barClearance + 4 : 22)
                    .animation(.easeOut(duration: 0.3), value: store.immersiveBar)
                    .transition(.opacity)
                }
            }
            .background(ScrollObserver { event in
                // Scroll by hand: follow the fingers 1:1, no animation.
                let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 14
                guard delta != 0 else { return }
                manual = true
                following = false
                let limit = max(0, contentHeight - height * 0.75)
                scrollY = min(max(scrollY - delta, 0), limit)
                if enlarged && store.immersiveBar { withAnimation(.easeIn(duration: 0.2)) { store.immersiveBar = false } }
            })
            .onChange(of: store.activeLine) { _ in if following { glide(height) } }
            .onChange(of: store.currentID) { _ in
                // Forget the old song's line positions; the new ones arrive with the next layout.
                follow()
                frames = [:]
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) { scrollY = 0 }
            }
            .onAppear { follow(); glide(height, animate: false) }
            .onChange(of: lyrics.adjustment) { _ in if following { glide(height) } }
            .onChange(of: height) { _ in if following { glide(height, animate: false) } }
            .onChange(of: frames.count) { _ in if following { glide(height, animate: false) } }
        }
    }

    private func follow() {
        manual = false
        following = true
    }

    /// Move the column so the current line sits a little above the middle.
    private func glide(_ height: CGFloat, animate: Bool = true) {
        // Blank lines (breaks, the end marker) have no frame: stay on the last sung line above them.
        let active = store.activeLine ?? -1
        let anchor = frames.keys.filter { $0 <= active }.max() ?? frames.keys.min()
        guard let key = anchor, let frame = frames[key] else { return }
        let target = max(0, frame.midY - height * 0.37)
        guard abs(target - scrollY) > 0.5 else { return }
        if animate && motionReady {
            scrollY = target
        } else {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { scrollY = target }
        }
    }

    private func blank(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 9) {
            Image(systemName: symbol).font(.system(size: 24, weight: .light))
            Text(title).font(.headline)
        }.foregroundStyle(.secondary).frame(maxWidth: .infinity)
    }
}

/// Small panel behind the timer icon: move the lyrics earlier or later for this song.
struct LyricTimingPanel: View {
    @ObservedObject var store: PlayerStore

    var body: some View {
        let value = store.currentLyrics?.adjustment ?? 0
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("歌词时间").font(.headline)
                Spacer()
                Text(describe(value)).font(.callout.monospacedDigit()).foregroundColor(.accentColor)
            }
            HStack(spacing: 6) {
                step("早 0.5 秒", -0.5)
                step("早 0.1", -0.1)
                step("晚 0.1", 0.1)
                step("晚 0.5 秒", 0.5)
            }
            Button("恢复原来的时间") { store.resetLyricsAdjustment() }
                .buttonStyle(.borderless)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity)
                .disabled(abs(value) < 0.05)
        }
        .padding(15)
        .frame(width: 310)
    }

    private func describe(_ value: Double) -> String {
        if abs(value) < 0.05 { return "未调整" }
        return (value < 0 ? "提前 " : "延后 ") + String(format: "%.1f 秒", abs(value))
    }

    private func step(_ title: String, _ delta: Double) -> some View {
        Button { store.adjustLyrics(delta) } label: {
            Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .help(delta < 0 ? "歌词提前 \(String(format: "%.1f", -delta)) 秒" : "歌词延后 \(String(format: "%.1f", delta)) 秒")
    }
}

private struct LineFrames: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

private struct LyricsHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Passes trackpad and mouse-wheel scrolling over this view to SwiftUI.
private struct ScrollObserver: NSViewRepresentable {
    var onScroll: (NSEvent) -> Void
    final class MonitorView: NSView {
        var monitor: Any?
        var onScroll: (NSEvent) -> Void = { _ in }
        override func viewDidMoveToWindow() {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, self.window === event.window,
                      self.bounds.contains(self.convert(event.locationInWindow, from: nil)) else { return event }
                self.onScroll(event)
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
    @AppStorage(Preference.flowingBackground) private var flowing = true
    @AppStorage(Preference.pauseDim) private var pauseDim = true

    @State private var bigScreen = false
    @State private var displayWindow: NSWindow?
    @State private var enteredFullScreen = false
    @State private var showTools = true
    @State private var hideTask: Task<Void, Never>?

    private func revealTools() {
        hideTask?.cancel()
        showTools = true
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { showTools = false }
        }
    }

    private func leaveDisplay() {
        hideTask?.cancel()
        bigScreen = false
        showTools = true
        if enteredFullScreen, let window = displayWindow, window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
        enteredFullScreen = false
        displayWindow = nil
    }

    private func enterDisplay() {
        guard let window = NSApp.keyWindow else { return }
        displayWindow = window
        enteredFullScreen = !window.styleMask.contains(.fullScreen)
        bigScreen = true
        store.immersiveBar = false
        revealTools()
        if enteredFullScreen { window.toggleFullScreen(nil) }
    }

    var body: some View {
        let hasLyrics = store.currentLyrics != nil
        VStack(spacing: 2) {
            HStack {
                Button { store.immersive = false } label: { Label("返回", systemImage: "chevron.down") }
                    .buttonStyle(PillButtonStyle()).help("收起（Esc）")
                Spacer()
                Button { bigScreen ? leaveDisplay() : enterDisplay() } label: {
                    Label(bigScreen ? "退出大屏" : "大屏模式", systemImage: "tv")
                }
                .buttonStyle(PillButtonStyle())
                if !bigScreen {
                    Button { NSApp.keyWindow?.toggleFullScreen(nil) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                        .buttonStyle(PillButtonStyle()).help("全屏").accessibilityLabel("全屏")
                }
            }
            .padding(.horizontal, 24)
            .frame(height: 54)
            .frame(maxWidth: .infinity)
            .opacity(showTools ? 1 : 0)
            .overlay { if !showTools { Color.clear.contentShape(Rectangle()) } }
            .accessibilityHidden(!showTools)
            .contentShape(Rectangle())
            .onHover { inside in
                guard bigScreen else { return }
                if inside { hideTask?.cancel(); showTools = true }
                else { revealTools() }
            }

            GeometryReader { bounds in
                let scale = min(bounds.size.width / 1440, bounds.size.height / 840)
                let size = min(80, max(36, 48 * scale))
                if hasLyrics {
                    HStack(spacing: 38) {
                        record(width: min(bigScreen ? 820 : 460, bounds.size.width * 0.32, bounds.size.height * 0.68))
                            .frame(maxWidth: .infinity)
                        LyricsPane(store: store, enlarged: true, displaySize: bigScreen ? size : nil)
                            .frame(width: min(bigScreen ? bounds.size.width : 760, max(240, bounds.size.width * 0.54)))
                    }
                    .padding(.horizontal, bounds.size.width < 850 ? 18 : 32)
                    .padding(.bottom, 12)
                } else {
                    // No lyrics: the cover sits in the middle on its own.
                    VStack(spacing: 22) {
                        record(width: min(bigScreen ? 900 : 500, bounds.size.width * 0.5, bounds.size.height * 0.62))
                        if store.current != nil && !bigScreen {
                            HStack(spacing: 10) {
                                Button { store.lyricsDialog = true } label: { Label("联网搜索歌词", systemImage: "globe") }
                                    .buttonStyle(PillButtonStyle())
                                Button { store.attachLyrics() } label: { Label("导入歌词", systemImage: "doc.badge.plus") }
                                    .buttonStyle(PillButtonStyle())
                            }
                        }
                    }
                    .frame(width: bounds.size.width, height: bounds.size.height)
                    .padding(.bottom, 20)
                }
            }
        }
        .foregroundColor(.white)
        .artworkPalette(store.current.flatMap { store.artwork(for: $0) }, store: store, animated: flowing,
                        pace: store.pace, dimmed: pauseDim && store.current != nil && !store.playing && !store.loadingAudio)
        .animation(.easeInOut(duration: 0.35), value: hasLyrics)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { note in
            guard bigScreen, let window = note.object as? NSWindow, window === displayWindow else { return }
            enteredFullScreen = false
            leaveDisplay()
        }
        .onDisappear { if bigScreen { leaveDisplay() } }
    }

    private func record(width: CGFloat) -> some View {
        VStack(spacing: 16) {
            Button { store.immersive = false } label: {
                Cover(image: store.image(store.current.flatMap { store.artwork(for: $0) }), radius: 21)
                    .frame(width: width)
                    .shadow(color: .black.opacity(0.4), radius: 30, y: 14)
            }
            .buttonStyle(.plain)
            .help("收起沉浸歌词")
            .accessibilityLabel("收起沉浸歌词")
            if let song = store.current {
                Text(song.title).font(.system(size: bigScreen ? min(60, max(32, width * 0.09)) : 31, weight: .bold)).lineLimit(2)
                HStack(spacing: 7) {
                    Button(song.artist) { store.navigate(.artist(song.artistID)) }
                    Text("·")
                    Button(song.album) { store.navigate(.album(song.albumID)) }
                }.foregroundStyle(.secondary).buttonStyle(.plain)
                .font(bigScreen ? .system(size: min(38, max(20, width * 0.055))) : .body)
                .lineLimit(1)
            }
        }
        .multilineTextAlignment(.center)
    }
}
