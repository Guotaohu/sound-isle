import SwiftUI

struct TransportBar: View {
    @ObservedObject var store: PlayerStore
    @Environment(\.colorScheme) var colors
    @State private var seeking = false
    @State private var position: Double = 0

    var body: some View {
        HStack(spacing: 16) {
            nowPlaying.frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 7) {
                buttons
                HStack(spacing: 8) {
                    Text(clock(seeking ? position : store.position)).frame(width: 35, alignment: .trailing)
                    Slider(value: Binding(get: { seeking ? position : store.position }, set: {
                        if seeking { position = $0 } else { store.seek($0) }
                    }), in: 0...max(0.1, store.duration), onEditingChanged: { active in
                        if active { position = store.position }
                        else if seeking { store.seek(position) }
                        seeking = active
                    }).accessibilityLabel("播放进度").disabled(store.duration <= 0)
                    Text(clock(store.duration)).frame(width: 35, alignment: .leading)
                }
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .frame(minWidth: 200, maxWidth: 540)
            }
            HStack(spacing: 10) {
                playerButton(store.lyricsPanel ? "quote.bubble.fill" : "quote.bubble", "歌词侧栏") {
                    store.immersive = false
                    store.lyricsPanel.toggle()
                }
                playerButton(store.immersive ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                             store.immersive ? "收起沉浸歌词" : "沉浸歌词") { store.immersive.toggle() }
                playerButton("list.bullet", "播放队列") { store.queueDialog = true }
                Image(systemName: store.volume > 0 ? "speaker.wave.2" : "speaker.slash")
                Slider(value: $store.volume, in: 0...1).frame(width: 62).accessibilityLabel("音量")
            }.frame(minWidth: 172, maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 18).frame(height: 76)
        .background(
            ZStack {
                VisualGlass(material: .hudWindow)
                Color.black.opacity(0.42)
            }
            .ignoresSafeArea()
        )
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
    }

    private var nowPlaying: some View {
        HStack(spacing: 9) {
            Button { store.immersive.toggle() } label: {
                Cover(image: store.image(store.current.flatMap { store.artwork(for: $0) }), radius: 7).frame(width: 46)
            }
            .buttonStyle(.plain)
            .help(store.immersive ? "收起沉浸歌词" : "展开沉浸歌词")
            .accessibilityLabel(store.immersive ? "收起沉浸歌词" : "展开沉浸歌词")
            if let song = store.current {
                VStack(alignment: .leading, spacing: 4) {
                    Button(song.title) { store.inspected = song }.lineLimit(1).font(.system(size: 13, weight: .semibold))
                    Button(song.artist) { store.navigate(.artist(song.artistID)) }.lineLimit(1).font(.caption).foregroundStyle(.secondary)
                }.buttonStyle(.plain)
                playerButton(song.favorite ? "heart.fill" : "heart", "收藏") { store.favorite(song.id) }
            } else {
                Text("尚未选择歌曲").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 13) {
            playerButton("shuffle", "随机播放") { store.toggleShuffle() }.foregroundColor(store.shuffling ? .accentColor : nil)
            playerButton("backward.end.fill", "上一首") { store.advance(-1) }
            Button { store.togglePlayback() } label: {
                if store.loadingAudio { ProgressView().controlSize(.small).frame(width: 29, height: 29) }
                else {
                    Image(systemName: store.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Theme.ink)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Theme.accent))
                        .shadow(color: Theme.accent.opacity(0.3), radius: 8, y: 2)
                }
            }.buttonStyle(.plain)
                .accessibilityLabel(store.playing ? "暂停" : "播放").disabled(store.current == nil)
            playerButton("forward.end.fill", "下一首") { store.advance(1) }
            playerButton(store.repeatMode.icon, store.repeatMode.name) { store.nextRepeat() }
                .foregroundColor(store.repeatMode == .off ? nil : .accentColor)
        }
    }

    private func playerButton(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 18, height: 20) }
            .buttonStyle(.borderless).help(label).accessibilityLabel(label)
    }
}

struct QueueSheet: View {
    @ObservedObject var store: PlayerStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("播放队列").font(.title2); Spacer(); Button("完成") { dismiss() } }
            List(store.queue.compactMap(store.track)) { song in
                Button {
                    if store.currentID != song.id || !store.playing { store.play(song.id) }
                } label: {
                    HStack {
                        Image(systemName: store.currentID == song.id ? "waveform" : "music.note")
                        VStack(alignment: .leading) {
                            Text(song.title)
                            Text(song.artist).foregroundStyle(.secondary).font(.caption)
                        }
                        Spacer()
                        Text(clock(song.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.padding(17).frame(width: 490, height: 430)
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
                Cover(image: store.image(store.artwork(for: song)), radius: 8).frame(width: 68)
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
            List(matches) { item in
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
            Text("仅将搜索词发送给 LRCLIB。").foregroundStyle(.secondary).font(.caption)
        }
        .padding(18).frame(width: 540, height: 430)
        .onAppear { search() }.onDisappear { request?.cancel() }
    }

    private func search() {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        request?.cancel()
        waiting = true
        problem = nil
        matches = []
        request = Task {
            do {
                let found = try await MusicServices.shared.searchLyrics(term)
                guard !Task.isCancelled else { return }
                func score(_ item: LyricMatch) -> Double {
                    var total = item.syncedLyrics?.isEmpty == false ? 8.0 : 0
                    if folded(item.trackName) == folded(track.title) { total += 12 }
                    if folded(item.artistName) == folded(track.artist) { total += 8 }
                    if let duration = item.duration, track.duration > 0 { total += max(0, 7 - abs(duration - track.duration)) }
                    return total
                }
                matches = found.sorted { score($0) > score($1) }
                if matches.isEmpty { problem = "没有匹配的歌词，可以换个关键词。" }
            } catch {
                guard !Task.isCancelled else { return }
                problem = error.localizedDescription
            }
            waiting = false
        }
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
