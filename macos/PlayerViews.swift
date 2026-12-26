import AVKit
import SwiftUI

/// Reads the space it is given and lays the control bar out for it.
struct AdaptiveTransportBar: View {
    @ObservedObject var store: PlayerStore
    var body: some View {
        GeometryReader { area in
            TransportBar(store: store, width: area.size.width)
                .frame(width: area.size.width, height: area.size.height, alignment: .bottom)
        }
    }
}

/// The same bar, but only as tall as itself, so the space above it stays clickable.
struct RevealedTransportBar: View {
    @ObservedObject var store: PlayerStore
    var width: CGFloat
    var body: some View {
        TransportBar(store: store, width: width)
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct TransportBar: View {
    @ObservedObject var store: PlayerStore
    var width: CGFloat = 1100

    private var roomy: Bool { width >= 860 }
    private var narrow: Bool { width < 640 }

    var body: some View {
        HStack(spacing: narrow ? 12 : 18) {
            nowPlaying.frame(width: narrow ? 46 : (roomy ? 220 : 160), alignment: .leading)
            VStack(spacing: 5) {
                buttons
                ProgressRow(store: store, playback: store.clock)
            }
            .frame(width: narrow ? max(200, width - 200) : (roomy ? 330 : 280))
            HStack(spacing: 14) {
                playerButton(store.lyricsPanel ? "quote.bubble.fill" : "quote.bubble", "歌词侧栏") {
                    store.immersive = false
                    store.lyricsPanel.toggle()
                }
                playerButton(store.immersive ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                             store.immersive ? "收起沉浸歌词" : "沉浸歌词") { store.immersive.toggle() }
                playerButton("list.bullet", "播放队列") { store.queueDialog = true }
                if roomy {
                    AirPlayButton().frame(width: 18, height: 20).help("选择播放设备（AirPlay）")
                    HStack(spacing: 6) {
                        // Click to mute / unmute. A fixed-width slot, so the buttons to the left never shift
                        // when the icon changes between the speaker and the crossed-out speaker.
                        Button { store.toggleMute() } label: {
                            Image(systemName: store.volume > 0 ? "speaker.wave.2.fill" : "speaker.slash.fill")
                                .font(.system(size: 11))
                                .frame(width: 18, height: 20, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressGlyphStyle())
                        .foregroundStyle(.secondary)
                        .help(store.volume > 0 ? "静音" : "取消静音")
                        .accessibilityLabel(store.volume > 0 ? "静音" : "取消静音")
                        ThinSlider(value: $store.volume, range: 0...1).frame(width: 70).accessibilityLabel("音量")
                    }
                }
            }
            .frame(width: roomy ? 220 : (narrow ? 70 : 90), alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .frame(height: 64)
        .barGlass()
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
    }

    private var nowPlaying: some View {
        HStack(spacing: 10) {
            Button { store.immersive.toggle() } label: {
                Cover(image: store.thumbnail(store.current.flatMap { store.artwork(for: $0) }, side: 96), radius: 6).frame(width: 40)
            }
            .buttonStyle(.plain)
            .help(store.immersive ? "收起沉浸歌词" : "展开沉浸歌词")
            .accessibilityLabel(store.immersive ? "收起沉浸歌词" : "展开沉浸歌词")
            if let song = store.current, !narrow {
                VStack(alignment: .leading, spacing: 3) {
                    Button(song.title) { store.inspected = song }.lineLimit(1).font(.system(size: 12.5, weight: .semibold))
                    Button(song.artist) { store.navigate(.artist(song.artistID)) }.lineLimit(1).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }.buttonStyle(.plain)
                Spacer(minLength: 4)
                if roomy {
                    playerButton(song.favorite ? "heart.fill" : "heart", "收藏") { store.favorite(song.id) }
                        .foregroundColor(song.favorite ? Theme.accent : nil)
                }
            } else if store.current == nil, !narrow {
                Text("尚未选择歌曲").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    /// Plain glyphs like Apple Music: no circles, the play button is just bigger.
    private var buttons: some View {
        HStack(spacing: narrow ? 16 : 24) {
            glyph("shuffle", "随机播放", size: 12.5, tint: store.shuffling ? Theme.accent : .secondary) { store.toggleShuffle() }
            glyph("backward.fill", "上一首", size: 16, tint: .primary) { store.advance(-1) }
            Button { store.togglePlayback() } label: {
                Group {
                    if store.loadingAudio { ProgressView().controlSize(.small) }
                    else { Image(systemName: store.playing ? "pause.fill" : "play.fill").font(.system(size: 22)) }
                }
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressGlyphStyle())
            .foregroundColor(.primary)
            .accessibilityLabel(store.playing ? "暂停" : "播放").help(store.playing ? "暂停（空格）" : "播放（空格）")
            .disabled(store.current == nil)
            glyph("forward.fill", "下一首", size: 16, tint: .primary) { store.advance(1) }
            glyph(store.repeatMode.icon, store.repeatMode.name, size: 12.5, tint: store.repeatMode == .off ? .secondary : Theme.accent) { store.nextRepeat() }
        }
    }

    private func glyph(_ icon: String, _ label: String, size: CGFloat, tint: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size)).frame(width: 22, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(PressGlyphStyle())
        .foregroundColor(tint)
        .help(label).accessibilityLabel(label)
    }

    private func playerButton(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 13)).frame(width: 18, height: 20).contentShape(Rectangle()) }
            .buttonStyle(PressGlyphStyle()).foregroundColor(.secondary).help(label).accessibilityLabel(label)
    }
}

/// The system AirPlay / output picker: speakers, headphones, HomePod, Apple TV.
struct AirPlayButton: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.isRoutePickerButtonBordered = false
        picker.setRoutePickerButtonColor(.secondaryLabelColor, for: .normal)
        picker.setRoutePickerButtonColor(.labelColor, for: .normalHighlighted)
        picker.setRoutePickerButtonColor(.white, for: .active)
        return picker
    }
    func updateNSView(_ view: AVRoutePickerView, context: Context) {}
}

/// Time and progress bar: the only part of the control bar that redraws while the music plays.
private struct ProgressRow: View {
    @ObservedObject var store: PlayerStore
    @ObservedObject var playback: PlaybackClock
    @State private var seeking = false
    @State private var position: Double = 0

    var body: some View {
        HStack(spacing: 8) {
            Text(clock(seeking ? position : playback.position)).frame(width: 34, alignment: .trailing)
            ThinSlider(value: Binding(get: { seeking ? position : playback.position }, set: { position = $0 }),
                       range: 0...max(0.1, store.duration),
                       onEditing: { active in
                           if active { position = playback.position; seeking = true }
                           else { store.seek(position); seeking = false }
                       })
                .disabled(store.duration <= 0)
                .accessibilityLabel("播放进度")
            Text(clock(store.duration)).frame(width: 34, alignment: .leading)
        }
        .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(.secondary)
    }
}

/// Glyph buttons that dim and shrink a little when pressed.
struct PressGlyphStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// A thin track like Apple Music; it grows and shows a knob while the pointer is over it.
struct ThinSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var onEditing: (Bool) -> Void = { _ in }
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        GeometryReader { area in
            let span = max(range.upperBound - range.lowerBound, 0.0001)
            let fraction = CGFloat(min(max((value - range.lowerBound) / span, 0), 1))
            let active = (hovering || dragging) && enabled
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16)).frame(height: active ? 5 : 3)
                Capsule().fill(Color.white.opacity(active ? 0.95 : 0.7))
                    .frame(width: max(0, area.size.width * fraction), height: active ? 5 : 3)
                Circle().fill(Color.white).frame(width: 11, height: 11)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .offset(x: area.size.width * fraction - 5.5)
                    .opacity(active ? 1 : 0)
            }
            .frame(width: area.size.width, height: area.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    guard enabled else { return }
                    if !dragging { dragging = true; onEditing(true) }
                    value = range.lowerBound + Double(min(max(drag.location.x / max(area.size.width, 1), 0), 1)) * span
                }
                .onEnded { _ in
                    guard dragging else { return }
                    onEditing(false)
                    dragging = false
                })
        }
        .frame(height: 14)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering || dragging)
    }
}

extension View {
    /// Floating bar: Liquid Glass on macOS 26, dark frosted glass before that.
    @ViewBuilder
    func barGlass() -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular.tint(Color.black.opacity(0.25)), in: shape)
                .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        } else {
            self.background(ZStack { VisualGlass(material: .hudWindow); Color.black.opacity(0.3) }.clipShape(shape))
                .overlay(shape.strokeBorder(Color.white.opacity(0.09)))
                .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        }
        #else
        self.background(ZStack { VisualGlass(material: .hudWindow); Color.black.opacity(0.3) }.clipShape(shape))
            .overlay(shape.strokeBorder(Color.white.opacity(0.09)))
            .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        #endif
    }
}

struct QueueSheet: View {
    @ObservedObject var store: PlayerStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        let upcoming = store.upcoming
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("播放队列").font(.title2.weight(.semibold))
                Spacer()
                if !upcoming.isEmpty {
                    Button("清空接下来") { store.clearUpcoming() }.buttonStyle(PillButtonStyle())
                }
                Button("完成") { dismiss() }.buttonStyle(PillButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
            }
            if let song = store.current {
                Text("正在播放").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                row(song, current: true)
            }
            Text(upcoming.isEmpty ? "接下来" : "接下来 · \(upcoming.count) 首")
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 6)
            if upcoming.isEmpty {
                Text("这首播完就结束了。\n在歌曲上点右键或「…」，选「下一首播放」或「添加到播放队列」。")
                    .foregroundStyle(.secondary).lineSpacing(5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                List {
                    ForEach(upcoming) { song in row(song, current: false) }
                        .onMove { store.moveUpcoming(from: $0, to: $1) }
                }
                .listStyle(.plain)
                Text("拖动可以调整顺序，双击立即播放。").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(width: 540, height: 540)
    }

    private func row(_ song: Track, current: Bool) -> some View {
        HStack(spacing: 11) {
            Cover(image: store.thumbnail(store.artwork(for: song), side: 80), radius: 5).frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).fontWeight(current ? .semibold : .regular).lineLimit(1)
                Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if current && store.playing { Image(systemName: "waveform").foregroundStyle(.secondary) }
            Text(clock(song.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            if !current {
                Button { store.removeFromQueue(song.id) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help("从队列中移除")
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if !current { store.play(song.id) } }
        .contextMenu {
            if !current {
                Button("立即播放") { store.play(song.id) }
                Button("从队列中移除") { store.removeFromQueue(song.id) }
            }
        }
    }
}

struct TrackDetails: View {
    @ObservedObject var store: PlayerStore
    let initial: Track
    @Environment(\.dismiss) var dismiss
    @State private var confirmRemoval = false
    var song: Track { store.track(initial.id) ?? initial }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 13) {
                Cover(image: store.thumbnail(store.artwork(for: song), side: 160), radius: 8).frame(width: 68)
                VStack(alignment: .leading) {
                    Text(song.title).font(.title2.weight(.semibold))
                    Text(song.artist + " · " + song.album).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider()
            VStack(alignment: .leading, spacing: 9) {
                field("格式", song.format + " · " + song.codec)
                field("时长", clock(song.duration))
                if let rate = song.sampleRate { field("采样率", "\(rate) Hz") }
                if let bits = song.bitDepth { field("位深", "\(bits) bit") }
                if let channels = song.channels { field("声道", String(channels)) }
                if let bitRate = song.bitRate { field("码率", "\(bitRate / 1000) kbps") }
                if let genre = song.genre { field("流派", genre) }
                if let year = song.year { field("发行日期", year) }
                field("位置", song.path)
            }
            HStack {
                Button("导入歌词") { store.attachLyrics(to: song.id) }
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([song.url]) }
                Spacer()
                Button("移出音乐库", role: .destructive) { confirmRemoval = true }
                Button("完成") { dismiss() }
            }
        }
        .padding(19).frame(width: 530)
        .confirmationDialog("移出音乐库？", isPresented: $confirmRemoval) {
            Button("移出", role: .destructive) { store.remove(song.id); dismiss() }
        } message: { Text("电脑上的原始音乐文件会保留。") }
    }

    private func field(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary).frame(width: 65, alignment: .leading)
            Text(value).textSelection(.enabled).lineLimit(4)
        }
    }
}

struct LyricsLookup: View {
    @ObservedObject var store: PlayerStore
    let track: Track
    @Environment(\.dismiss) var dismiss
    @State private var query: String
    @State private var matches: [LyricMatch] = []
    @State private var netease: [NeteaseSong] = []
    @State private var loadingNetease: Int?
    @State private var selection: Task<Void, Never>?
    @State private var problem: String?
    @State private var waiting = false
    @State private var request: Task<Void, Never>?

    init(store: PlayerStore, track: Track) {
        self.store = store
        self.track = track
        _query = State(initialValue: [track.title, track.artist == "未知歌手" ? "" : track.artist].joined(separator: " "))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("联网搜索歌词").font(.title2); Spacer(); Button("关闭") { dismiss() } }
            HStack {
                TextField("歌曲与歌手", text: $query).textFieldStyle(.roundedBorder).onSubmit { search() }
                Button("搜索") { search() }.disabled(waiting)
            }
            if waiting { ProgressView().controlSize(.small) }
            if let problem { Text(problem).foregroundStyle(.secondary) }
            List {
                if MusicServices.domesticFirst && !netease.isEmpty {
                    Section("网易云音乐") { ForEach(netease) { neteaseRow($0) } }
                }
                if !matches.isEmpty {
                    Section("LRCLIB") { ForEach(matches) { lrclibRow($0) } }
                }
                if !MusicServices.domesticFirst && !netease.isEmpty {
                    Section("网易云音乐") { ForEach(netease) { neteaseRow($0) } }
                }
            }
            Text("仅将搜索词发送给 LRCLIB 和网易云音乐。").foregroundStyle(.secondary).font(.caption)
        }
        .padding(18).frame(width: 540, height: 470)
        .onAppear { search() }.onDisappear { request?.cancel(); selection?.cancel() }
    }

    private func neteaseRow(_ song: NeteaseSong) -> some View {
        Button {
            selection?.cancel()
            loadingNetease = song.id
            selection = Task {
                let lyrics = try? await MusicServices.shared.neteaseLyrics(id: song.id)
                guard !Task.isCancelled else { return }
                loadingNetease = nil
                if let lyrics { store.setLyrics(lyrics, for: track.id); dismiss() }
                else { problem = "这首歌在网易云音乐上没有歌词。" }
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.name)
                    Text([song.artistName, song.album?.name ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .foregroundStyle(.secondary).font(.caption)
                }
                Spacer()
                if loadingNetease == song.id { ProgressView().controlSize(.small) }
                if let seconds = song.seconds { Text(clock(seconds)).font(.caption.monospacedDigit()) }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func lrclibRow(_ item: LyricMatch) -> some View {
                Button {
                    if let lyrics = item.lyrics { store.setLyrics(lyrics, for: track.id); dismiss() }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.trackName)
                            Text([item.artistName, item.albumName ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                .foregroundStyle(.secondary).font(.caption)
                        }
                        Spacer()
                        Text(item.syncedLyrics?.isEmpty == false ? "逐行歌词" : "文本")
                            .foregroundStyle(.secondary).font(.caption)
                        if let duration = item.duration { Text(clock(duration)).font(.caption.monospacedDigit()) }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
    }

    private func search() {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        request?.cancel()
        selection?.cancel()
        loadingNetease = nil
        waiting = true
        problem = nil
        matches = []
        netease = []
        request = Task { @MainActor in
            async let first = fetchNetease(term)
            async let second = fetchLRCLIB(term)
            let (neteaseOK, lrclibOK) = await (first, second)
            guard !Task.isCancelled else { return }
            if matches.isEmpty && netease.isEmpty {
                problem = neteaseOK || lrclibOK ? "没有匹配的歌词，可以换个关键词。" : "暂时无法连接歌词服务。"
            }
            waiting = false
        }
    }

    @MainActor private func fetchNetease(_ term: String) async -> Bool {
        guard let found = try? await MusicServices.shared.neteaseSearch(term), !Task.isCancelled else { return false }
        netease = found
        return true
    }

    @MainActor private func fetchLRCLIB(_ term: String) async -> Bool {
        guard let found = try? await MusicServices.shared.searchLyrics(term), !Task.isCancelled else { return false }
        func score(_ item: LyricMatch) -> Double {
            var total = item.syncedLyrics?.isEmpty == false ? 8.0 : 0
            if identity(item.trackName) == identity(track.title) { total += 12 }
            if identity(item.artistName) == identity(track.artist) { total += 8 }
            if let duration = item.duration, track.duration > 0 { total += max(0, 7 - abs(duration - track.duration)) }
            return total
        }
        matches = found.sorted { score($0) > score($1) }
        return true
    }
}

struct WikiSelection: Identifiable {
    let id: String
    let term: String
}

struct WikiLookup: View {
    @ObservedObject var store: PlayerStore
    let selection: WikiSelection
    @Environment(\.dismiss) var dismiss
    @State private var query = ""
    @State private var locale = "zh"
    @State private var results: [WikiResult] = []
    @State private var status: String?
    @State private var waiting = false
    @State private var request: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("查找百科简介").font(.title2); Spacer(); Button("关闭") { dismiss() } }
            HStack {
                TextField("搜索词", text: $query).textFieldStyle(.roundedBorder).onSubmit { start() }
                Picker("语言", selection: $locale) { Text("中文").tag("zh"); Text("English").tag("en") }.frame(width: 112)
                Button("搜索") { start() }.disabled(waiting)
            }
            if waiting { ProgressView().controlSize(.small) }
            if let status { Text(status).foregroundStyle(.secondary) }
            List(results) { result in
                Button(result.title) { pick(result) }.buttonStyle(.plain).disabled(waiting)
            }
        }
        .padding(18).frame(width: 520, height: 390)
        .onAppear { query = selection.term }
        .onDisappear { request?.cancel() }
    }

    private func start() {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let query = query
        let locale = locale
        run {
            results = try await MusicServices.shared.searchWiki(query, locale: locale)
            if results.isEmpty { status = "没有找到条目，可尝试切换语言。" }
        }
    }

    private func pick(_ result: WikiResult) {
        let locale = locale
        run {
            let profile = try await MusicServices.shared.wikiProfile(result, locale: locale)
            try Task.checkCancellation()
            store.setProfile(profile, for: selection.id)
            dismiss()
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        request?.cancel()
        status = nil
        waiting = true
        request = Task {
            do { try await action() }
            catch { if !Task.isCancelled { status = error.localizedDescription } }
            if !Task.isCancelled { waiting = false }
        }
    }
}
