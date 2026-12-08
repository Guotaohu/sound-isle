import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum Layout {
    /// Space kept free at the bottom for the floating control bar.
    static let barClearance: CGFloat = 96
    /// Smallest window that still shows sidebar, library, lyrics and control bar properly.
    static let minWindow = CGSize(width: 1000, height: 640)
    static let lyricsWidth: CGFloat = 320
}

/// One-pixel separator line.
struct Hairline: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(Color.white.opacity(0.06))
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
            .ignoresSafeArea()
    }
}

struct RootView: View {
    @ObservedObject var store: PlayerStore
    @Environment(\.colorScheme) var colors
    @Environment(\.accessibilityReduceMotion) var motionOff
    @State private var dropping = false
    /// Room kept for the lyrics panel; slides together with the panel.
    @State private var libraryInset: CGFloat = 0
    /// The toolbar is light, so it moves together with the sliding panel (it is pushed, not jumped).
    @State private var toolbarInset: CGFloat = 0
    /// Width of the middle column (changes only when the window is resized).
    @State private var middleWidth: CGFloat = 900

    var body: some View {
        ZStack {
            ZStack {
                HStack(spacing: 0) {
                    sidebar
                    Hairline(vertical: true)
                    VStack(spacing: 0) {
                        toolbar.frame(minWidth: 0).padding(.trailing, toolbarInset)
                        LibraryBrowser(store: store)
                            // The width the library is heading for. Grids pick their columns and the cover flow its
                            // size from this, not from the width of each animation frame, so while the lyrics panel
                            // pushes the page aside nothing reflows or jumps: it just glides.
                            .environment(\.plannedWidth, max(320, middleWidth - (store.lyricsPanel ? Layout.lyricsWidth + 1 : 0)))
                            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                            // Floating control bar over the library only, so it never covers the lyrics.
                            .overlay { AdaptiveTransportBar(store: store) }
                            .padding(.trailing, libraryInset)
                    }
                    // The lyrics panel runs the full height of the window, from the very top to the bottom,
                    // so there is no notch where the toolbar ends.
                    .overlay(alignment: .trailing) {
                        if store.lyricsPanel {
                            HStack(spacing: 0) {
                                Hairline(vertical: true)
                                LyricsPane(store: store, enlarged: false)
                                    .frame(width: Layout.lyricsWidth)
                                    .frame(maxHeight: .infinity)
                                    .clipped()
                            }
                            .background(ZStack { VisualGlass(material: .sidebar); Color.black.opacity(0.5) }.ignoresSafeArea())
                            .transition(.move(edge: .trailing))
                        }
                    }
                    .animation(motionOff ? nil : .easeInOut(duration: 0.3), value: store.lyricsPanel)
                        .onAppear {
                            libraryInset = store.lyricsPanel ? Layout.lyricsWidth + 1 : 0
                            toolbarInset = libraryInset
                        }
                        .onChange(of: store.lyricsPanel) { open in
                            // The whole middle (toolbar and library) is pushed aside by the panel in one movement,
                            // on the same curve as the panel itself, so the two always meet at the edge.
                            withAnimation(motionOff ? nil : .easeInOut(duration: 0.3)) {
                                toolbarInset = open ? Layout.lyricsWidth + 1 : 0
                                libraryInset = toolbarInset
                            }
                        }
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .background(GeometryReader { area in
                        Color.clear
                            .onAppear { middleWidth = area.size.width }
                            .onChange(of: area.size.width) { middleWidth = $0 }
                    })
                }
                // Everything starts at the very top of the window; the title bar has no text now.
                .ignoresSafeArea(.container, edges: .top)
                // Dark colours taken from the cover of the song that is playing.
                .background(
                    Color(red: 0.06, green: 0.055, blue: 0.05)
                        .overlay(Color.clear.artworkPalette(store.current.flatMap { store.artwork(for: $0) }, store: store, animated: false))
                        .ignoresSafeArea()
                )
            }
            // The library dims while a full-window view slides over it.
            .overlay(Color.black.opacity(store.immersive || store.flowStage ? 0.55 : 0).ignoresSafeArea().allowsHitTesting(false))
            .allowsHitTesting(!store.immersive && !store.flowStage)
            .accessibilityHidden(store.immersive || store.flowStage)

            if store.flowStage {
                AlbumFlowStage(store: store)
                    .overlay(alignment: .bottom) { revealBar }
                    .transition(.move(edge: .bottom))
                    .zIndex(1)
            }
            if store.immersive {
                ImmersiveLyrics(store: store)
                    .overlay(alignment: .bottom) { revealBar }
                    .transition(.move(edge: .bottom))
                    .zIndex(2)
            }
        }
        .animation(motionOff ? .easeInOut(duration: 0.18) : .spring(response: 0.58, dampingFraction: 0.9), value: store.immersive)
        .animation(motionOff ? .easeInOut(duration: 0.18) : .spring(response: 0.58, dampingFraction: 0.9), value: store.flowStage)
        .tint(Theme.accent)
        .accentColor(Theme.accent)
        .frame(minWidth: Layout.minWindow.width, minHeight: Layout.minWindow.height)
        .preferredColorScheme(.dark)
        .onExitCommand {
            if store.immersive { store.immersive = false } else if store.flowStage { store.flowStage = false }
        }
        .onChange(of: store.immersive) { _ in store.immersiveBar = false }
        .onChange(of: store.flowStage) { _ in store.immersiveBar = false }
        .onDrop(of: [UTType.fileURL], isTargeted: $dropping, perform: importDrop)
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .padding(12).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .top) {
            if let notice = store.notice {
                Label(notice, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.1)))
                    .shadow(color: .black.opacity(0.3), radius: 12, y: 5)
                    .padding(.top, 14)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: store.notice)
        .alert(item: $store.problem) { Alert(title: Text("声屿"), message: Text($0.message), dismissButton: .default(Text("好"))) }
        .sheet(isPresented: $store.lyricsDialog) {
            if let track = store.current { LyricsLookup(store: store, track: track) }
        }
        .sheet(isPresented: $store.queueDialog) { QueueSheet(store: store) }
        .sheet(item: $store.inspected) { TrackDetails(store: store, initial: $0) }
    }

    /// Full-window views hide the control bar. Moving the mouse to the bottom edge slides it up.
    private var revealBar: some View {
        GeometryReader { area in
            revealBarBody(width: area.size.width)
                .frame(width: area.size.width, height: area.size.height, alignment: .bottom)
        }
    }

    private func revealBarBody(width: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .frame(height: 30)
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside && !store.immersiveBar { withAnimation(.easeOut(duration: 0.28)) { store.immersiveBar = true } }
                }
            if store.immersiveBar {
                RevealedTransportBar(store: store, width: width)
                .onHover { inside in
                    if !inside { withAnimation(.easeIn(duration: 0.25)) { store.immersiveBar = false } }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image(systemName: "waveform").font(.title2).foregroundStyle(Theme.accent)
                Text("声屿").font(.system(size: 23, weight: .semibold))
            }
            .padding(.horizontal, 12).padding(.top, 34).padding(.bottom, 22)
            ForEach([Shelf.home, .songs, .albums, .artists, .favorites], id: \.self) { item in
                Button { store.navigate(item) } label: {
                    HStack {
                        Image(systemName: item.icon).frame(width: 19)
                        Text(item.label)
                        Spacer()
                    }
                    .foregroundStyle(selected(item) ? .primary : .secondary)
                    .padding(.horizontal, 10).frame(height: 36)
                    .background(selected(item) ? Color.white.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Spacer()
            Text("\(store.tracks.count) 首本地歌曲").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 11)
            if !store.offline.isEmpty {
                Label("\(store.offline.count) 首在未连接的磁盘上", systemImage: "externaldrive.badge.xmark")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 11)
                    .help("插上 U 盘或移动硬盘后就能播放，不需要重新导入")
            }
            Button { store.chooseMusic(folders: true) } label: { Label("导入文件夹", systemImage: "folder.badge.plus") }
                .buttonStyle(PillButtonStyle())
                .padding(.top, 6)
        }
        .padding(12)
        .padding(.bottom, 18)
        .frame(width: 184)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(WindowDragArea())
        .background(SidebarTint(store: store).ignoresSafeArea())
    }

    private func selected(_ item: Shelf) -> Bool {
        if store.shelf == item { return true }
        switch (store.shelf, item) { case (.album, .albums), (.artist, .artists): return true; default: return false }
    }

    private var toolbar: some View {
        HStack(spacing: 11) {
            Text(store.shelf.label).font(.headline)
            Spacer()
            if let progress = store.importing {
                ProgressView().controlSize(.small)
                Text(progress).foregroundStyle(.secondary).font(.caption).lineLimit(1)
            }
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索歌曲、歌手、专辑", text: $store.query).textFieldStyle(.plain)
                if !store.query.isEmpty {
                    Button { store.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).help("清除搜索")
                }
            }
            .padding(.horizontal, 12).frame(height: 30)
            .frame(minWidth: 150, idealWidth: 230, maxWidth: 270)
            .background(Capsule().fill(Color.white.opacity(0.07)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.08)))
            Button { store.chooseMusic() } label: { Label("导入音乐", systemImage: "plus") }
                .buttonStyle(PillButtonStyle(prominent: true))
                .keyboardShortcut("o")
        }
        .padding(.horizontal, 20)
        .frame(height: 50)
        .padding(.top, 6)
        .background(WindowDragArea())
    }

    private func importDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        let group = DispatchGroup()
        let files = DroppedFiles()
        for item in providers {
            group.enter()
            item.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                if let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL { files.add(url) }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            // A song dragged out of 声屿 and dropped back in is already in the library: nothing to say.
            let known = Set(store.tracks.map(\.path))
            // Songs cut out of an album file for dragging live in the cache: they are already in the library too.
            let urls = files.urls.filter { !$0.path.contains("/Caches/Sound Isle/Songs/") }
            if urls.isEmpty || urls.allSatisfy({ known.contains($0.path) }) { return }
            store.importMusic(urls)
        }
        return true
    }
}

/// The dark sidebar, with a faint breath of the playing cover's colour that fades from one song to the next.
private struct PlannedWidthKey: EnvironmentKey { static let defaultValue: CGFloat = 900 }

extension EnvironmentValues {
    /// The width the library will have once any running layout animation is over.
    var plannedWidth: CGFloat {
        get { self[PlannedWidthKey.self] }
        set { self[PlannedWidthKey.self] = newValue }
    }
}

private struct SidebarTint: View {
    @ObservedObject var store: PlayerStore
    @AppStorage(Preference.sidebarTint) private var tinted = true

    var body: some View {
        let cover = store.current.flatMap { store.artwork(for: $0) }
        ZStack {
            Color.black.opacity(0.34)
            if tinted, let cover {
                let shade = CoverLook.of(cover, store: store).shades[0]
                LinearGradient(colors: [Color(hue: shade.hue, saturation: 0.35 + shade.saturation * 0.3, brightness: 0.42).opacity(0.16),
                                        Color(hue: shade.hue, saturation: 0.3, brightness: 0.3).opacity(0.06)],
                               startPoint: .top, endPoint: .bottom)
                    .id(cover)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 1.2), value: cover)
        .animation(.easeInOut(duration: 0.4), value: tinted)
        .allowsHitTesting(false)
    }
}

private final class DroppedFiles: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [URL] = []
    func add(_ url: URL) { lock.lock(); values.append(url); lock.unlock() }
    var urls: [URL] { lock.lock(); defer { lock.unlock() }; return values }
}

struct LibraryBrowser: View {
    @ObservedObject var store: PlayerStore
    @State private var wiki: WikiSelection?
    @Environment(\.plannedWidth) private var plannedWidth
    @State private var openProfiles: Set<String> = []
    /// A fixed number of columns for the width the page is heading to (see plannedWidth), so a grid never
    /// changes its column count halfway through the lyrics panel animation.
    private var columns: [GridItem] {
        let usable = min(plannedWidth, 1240) - 44
        let count = max(1, Int((usable + 16) / (113 + 16)))
        return Array(repeating: GridItem(.flexible(minimum: 60, maximum: 220), spacing: 16, alignment: .top), count: count)
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Color.clear.frame(height: 0).id("top")
                    screen
                }
                .padding(.horizontal, 22).padding(.bottom, Layout.barClearance + 16).padding(.top, 14)
                .frame(maxWidth: 1240, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .onChange(of: store.shelf) { _ in reader.scrollTo("top") }
        }
        .sheet(item: $wiki) { WikiLookup(store: store, selection: $0) }
    }

    @ViewBuilder private var screen: some View {
        if !folded(store.query).isEmpty {
            let matching = store.search(store.query)
            heading("搜索结果", "\(matching.count) 首歌曲")
            songs(matching)
        } else {
            switch store.shelf {
            case .home: home
            case .songs: heading("歌曲", "\(store.tracks.count) 首"); songs(store.tracks)
            case .favorites: heading("我喜欢", nil); songs(store.tracks.filter(\.favorite))
            case .albums:
                HStack {
                    heading("专辑", "\(store.albums.count) 张")
                    Spacer()
                    Picker("专辑显示方式", selection: Binding(
                        get: { store.albumTimeline ? 2 : (store.coverFlow ? 1 : 0) },
                        set: { value in
                            store.albumTimeline = value == 2
                            store.coverFlow = value == 1
                        })) {
                        Label("网格", systemImage: "square.grid.2x2").tag(0)
                        Label("封面流", systemImage: "rectangle.on.rectangle.angled").tag(1)
                        Label("年代", systemImage: "calendar").tag(2)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 210)
                }
                if store.albumTimeline, !store.albums.isEmpty { YearTimeline(store: store) }
                else if store.coverFlow, !store.albums.isEmpty { AlbumFlow(store: store, albums: store.albums) }
                else { albumGrid(store.albums) }
            case .artists:
                heading("歌手", "\(store.artists.count) 位")
                artistGrid
            case let .album(id):
                if let album = store.albums.first(where: { $0.id == id }) { albumDetail(album) }
                else { blank("这个专辑已经移出音乐库") }
            case let .artist(id):
                if let artist = store.artists.first(where: { $0.id == id }) { artistDetail(artist) }
                else { blank("这个歌手已经移出音乐库") }
            }
        }
    }

    @ViewBuilder private var home: some View {
        if let latest = store.tracks.last, let album = store.albums.first(where: { $0.id == latest.albumID }) {
            HStack(spacing: 22) {
                Cover(image: store.thumbnail(album.artwork, side: 260), radius: 11).frame(width: 125)
                VStack(alignment: .leading, spacing: 10) {
                    Label("最近导入", systemImage: "opticaldisc").font(.caption).foregroundStyle(.secondary)
                    Text(album.name).font(.system(size: 33, weight: .semibold)).lineLimit(2)
                    Text(album.artist).foregroundStyle(.secondary)
                    HStack {
                        Button { playAlbum(album) } label: { Label("播放专辑", systemImage: "play.fill") }
                            .buttonStyle(PillButtonStyle(prominent: true))
                        Button("查看专辑") { store.navigate(.album(album.id)) }.buttonStyle(PillButtonStyle())
                    }
                }
                Spacer()
            }
            .padding(20).artworkPalette(album.artwork, store: store, animated: false)
            .clipShape(RoundedRectangle(cornerRadius: 15))
            heading("专辑", nil)
            albumGrid(Array(store.albums.prefix(8)))
            heading("最近导入", nil)
            songs(Array(store.tracks.suffix(12).reversed()))
        } else {
            VStack(alignment: .leading, spacing: 13) {
                Image(systemName: "waveform").font(.system(size: 28, weight: .light)).foregroundStyle(Color.accentColor)
                Text("你的本地音乐").font(.system(size: 34, weight: .semibold))
                Text("导入歌曲，或把音乐文件和文件夹拖进窗口。").foregroundStyle(.secondary)
                HStack {
                    Button { store.chooseMusic() } label: { Label("导入音乐", systemImage: "plus") }
                        .buttonStyle(PillButtonStyle(prominent: true))
                    Button("导入文件夹") { store.chooseMusic(folders: true) }.buttonStyle(PillButtonStyle())
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(25)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func heading(_ title: String, _ count: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 26, weight: .semibold))
            if let count { Text(count).foregroundStyle(.secondary).font(.callout) }
        }
    }

    private func albumGrid(_ albums: [Album]) -> some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 17) {
            ForEach(albums) { album in
                Button { store.navigate(.album(album.id)) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Cover(image: store.thumbnail(album.artwork, side: 440))
                        Text(album.name).font(.headline).lineLimit(1)
                        Text(album.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }.buttonStyle(.plain)
                    .contextMenu {
                        Button("播放专辑") { playAlbum(album) }
                        Button("下一首播放") { store.playNext(album.tracks.map(\.id)) }
                        Button("添加到播放队列") { store.addToQueue(album.tracks.map(\.id)) }
                    }
            }
        }
    }

    private var artistGrid: some View {
        LazyVGrid(columns: columns, spacing: 17) {
            ForEach(store.artists) { artist in
                Button { store.navigate(.artist(artist.id)) } label: {
                    VStack(spacing: 7) {
                        Cover(image: store.thumbnail(store.artistImage(artist), side: 440), radius: 160)
                            .onAppear { store.wantArtistPhoto(artist) }
                        Text(artist.name).font(.headline).lineLimit(1)
                        Text("\(artist.tracks.count) 首歌曲").font(.caption).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
            }
        }
    }

    private func playAlbum(_ album: Album) {
        if let first = album.tracks.first { store.play(first.id, in: album.tracks) }
    }

    /// `queue`: what plays after a song is chosen (the whole album, when only one disc is listed here).
    private func songs(_ songs: [Track], queue: [Track]? = nil) -> some View {
        LazyVStack(alignment: .leading, spacing: 1) {
            if songs.isEmpty { blank("这里还没有歌曲") }
            ForEach(songs) { song in
                SongRow(store: store, song: song, list: queue ?? songs)
                Divider().opacity(0.18).padding(.horizontal, 10)
            }
        }
    }

    private func blank(_ content: String) -> some View {
        Text(content).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120)
    }

    private func albumDetail(_ album: Album) -> some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 20) {
                Cover(image: store.thumbnail(album.artwork, side: 280)).frame(width: 136)
                VStack(alignment: .leading, spacing: 9) {
                    heading(album.name, "专辑")
                    Button(album.artist) {
                        if let artist = store.artists.first(where: { $0.id == identity(album.artist) }) {
                            store.navigate(.artist(artist.id))
                        }
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                    Button { playAlbum(album) } label: { Label("播放专辑", systemImage: "play.fill") }
                        .buttonStyle(PillButtonStyle(prominent: true))
                }
                Spacer()
            }
            profileCard(key: "album:" + album.id, query: album.name + " " + album.artist, title: album.name,
                        subtitle: album.artist, kind: "专辑", picture: album.artwork, info: [
                ("收录曲目", "\(album.tracks.count) 首"), ("总时长", clock(album.seconds)),
                ("发行年份", album.year ?? ""), ("流派", album.tracks.compactMap(\.genre).first ?? ""),
                ("唱片公司", album.tracks.compactMap(\.label).first ?? ""),
            ])
            if let discs = album.discs {
                ForEach(discs, id: \.number) { disc in
                    DiscHeading(number: disc.number, count: disc.tracks.count)
                    songs(disc.tracks, queue: album.tracks)
                }
            } else {
                songs(album.tracks)
            }
        }
    }

    private func artistDetail(_ artist: Artist) -> some View {
        let albums = store.albums.filter { album in album.tracks.contains { $0.artistID == artist.id } }
        return VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 20) {
                Cover(image: store.thumbnail(store.artistImage(artist), side: 260), radius: 110).frame(width: 125)
                    .onAppear { store.wantArtistPhoto(artist) }
                VStack(alignment: .leading, spacing: 9) {
                    heading(artist.name, "歌手")
                    if let first = artist.tracks.first {
                        Button { store.play(first.id, in: artist.tracks) } label: { Label("播放全部", systemImage: "play.fill") }
                            .buttonStyle(PillButtonStyle(prominent: true))
                    }
                }
                Spacer()
            }
            profileCard(key: "artist:" + artist.id, query: artist.name, title: artist.name, subtitle: nil, kind: "歌手",
                        picture: store.artistImage(artist), info: [
                ("收录专辑", "\(albums.count) 张"), ("收录歌曲", "\(artist.tracks.count) 首"),
                ("总时长", clock(artist.tracks.reduce(0) { $0 + $1.duration })),
                ("流派", artist.tracks.compactMap(\.genre).first ?? ""),
                ("格式", Array(Set(artist.tracks.map(\.format))).sorted().joined(separator: " / ")),
            ])
            albumGrid(albums)
            songs(artist.tracks)
        }
    }

    /// Album or singer details: one quiet row that opens into the full card when wanted.
    private func profileCard(key: String, query: String, title: String, subtitle: String?, kind: String,
                             picture: String?, info: [(String, String)]) -> some View {
        let open = openProfiles.contains(key)
        let intro = store.profiles[key]?.extract.replacingOccurrences(of: "\n", with: " ")
        let summary = intro ?? info.filter { !$0.1.isEmpty }.map(\.1).joined(separator: " · ")
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) {
                    if open { openProfiles.remove(key) } else { openProfiles.insert(key) }
                }
            } label: {
                HStack(spacing: 12) {
                    Text(kind + "资料").font(.system(size: 14, weight: .semibold))
                    // The one-line summary is only needed while the details are folded away.
                    Text(summary).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                        .opacity(open ? 0 : 1)
                    Spacer(minLength: 8)
                    Text(open ? "收起" : "展开").font(.system(size: 12)).foregroundStyle(.secondary)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .padding(.horizontal, 18)
                .frame(height: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                profileCardBody(key: key, query: query, title: title, subtitle: subtitle, kind: kind, picture: picture, info: info)
                    .transition(.opacity)
            }
        }
        // The same block grows in place: its background, rim and corners belong to the whole thing.
        .background(
            ZStack {
                shape.fill(Color.white.opacity(0.045))
                if open { ProfileBackdrop(image: store.thumbnail(picture, side: 400)).transition(.opacity) }
            }
        )
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(open ? 0.07 : 0.03)))
    }

    /// Two-column profile: the encyclopedia text on the left, picture and facts on the right.
    /// The opened details: just the encyclopedia text, its source and the buttons.
    private func profileCardBody(key: String, query: String, title: String, subtitle: String?, kind: String,
                                 picture: String?, info: [(String, String)]) -> some View {
        let profile = store.profiles[key]
        let wide = plannedWidth > 760
        return VStack(alignment: .leading, spacing: 16) {
            if let profile {
                ProfileText(text: profile.extract)
                HStack(spacing: 14) {
                    Link("维基百科 · \(profile.title)", destination: profile.link)
                    Link("CC BY-SA 4.0", destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text("还没有\(kind)简介。可以从维基百科联网查找，找到后会保存在这里。")
                    .font(.system(size: 15)).foregroundStyle(.secondary).lineSpacing(6)
            }
            HStack(spacing: 8) {
                Button { wiki = WikiSelection(id: key, term: query) } label: {
                    Label(profile == nil ? "联网查找简介" : "更换联网资料", systemImage: "globe")
                }
                .buttonStyle(PillButtonStyle())
                if profile != nil {
                    Button("移除简介") { store.removeProfile(key) }.buttonStyle(PillButtonStyle())
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: 760, alignment: .leading)
        .padding(.horizontal, wide ? 28 : 18)
        .padding(.top, 4)
        .padding(.bottom, wide ? 26 : 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Encyclopedia text: long text folds after nine lines; very short text reads like a quote.
private struct ProfileText: View {
    let text: String
    @State private var open = false

    var body: some View {
        let short = text.count <= 90
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.system(size: short ? 22 : 14.5, weight: short ? .semibold : .regular))
                .foregroundColor(.white.opacity(short ? 0.96 : 0.86))
                .lineSpacing(short ? 9 : 8)
                .lineLimit(open || short ? nil : 9)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if text.count > 300 {
                Button(open ? "收起" : "展开全文") { withAnimation(.easeInOut(duration: 0.2)) { open.toggle() } }
                    .buttonStyle(.plain).foregroundColor(.accentColor).font(.callout.weight(.semibold))
            }
        }
    }
}

/// Dark card ground with a soft wash of the picture's colours and a little grain.
private struct ProfileBackdrop: View {
    let image: NSImage?

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color.black.opacity(0.30), Color.black.opacity(0.42)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let wash = CoverWash.make(image) {
                Image(nsImage: wash).resizable().interpolation(.high)
                    .saturation(1.2).blur(radius: 60).opacity(0.32)
                    .mask(LinearGradient(colors: [.clear, .black.opacity(0.4), .black], startPoint: .leading, endPoint: .trailing))
            }
            Image(nsImage: Grain.image).resizable(resizingMode: .tile).blendMode(.overlay).opacity(0.06)
        }
    }
}

/// Actions for one song, shared by the right-click menu and the "…" button.
struct SongActions: View {
    @ObservedObject var store: PlayerStore
    let song: Track
    var list: [Track] = []

    var body: some View {
        Button("播放") { store.play(song.id, in: list.isEmpty ? nil : list) }
        Button("下一首播放") { store.playNext([song.id]) }
        Button("添加到播放队列") { store.addToQueue([song.id]) }
        Divider()
        Button(song.favorite ? "取消收藏" : "收藏") { store.favorite(song.id) }
        Button("前往歌手") { store.navigate(.artist(song.artistID)) }
        Button("前往专辑") { store.navigate(.album(song.albumID)) }
        Divider()
        Button("歌曲信息") { store.inspected = song }
        Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([song.url]) }
    }
}

/// The "…" menu of a song, built on demand and shown under the mouse.
@MainActor
func showSongMenu(store: PlayerStore, song: Track, list: [Track]) {
    let menu = NSMenu()
    func item(_ title: String, _ action: @escaping () -> Void) {
        let entry = ClosureMenuItem(title: title, action: action)
        menu.addItem(entry)
    }
    item("播放") { store.play(song.id, in: list.isEmpty ? nil : list) }
    item("下一首播放") { store.playNext([song.id]) }
    item("添加到播放队列") { store.addToQueue([song.id]) }
    menu.addItem(.separator())
    item(song.favorite ? "取消收藏" : "收藏") { store.favorite(song.id) }
    item("前往歌手") { store.navigate(.artist(song.artistID)) }
    item("前往专辑") { store.navigate(.album(song.albumID)) }
    menu.addItem(.separator())
    item("歌曲信息") { store.inspected = song }
    item("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([song.url]) }
    guard let window = NSApp.keyWindow ?? NSApp.mainWindow, let view = window.contentView else { return }
    let point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
    menu.popUp(positioning: nil, at: point, in: view)
}

final class ClosureMenuItem: NSMenuItem {
    private let run: () -> Void
    init(title: String, action: @escaping () -> Void) {
        run = action
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError("not used") }
    @objc private func fire() { run() }
}

/// What a song carries when it is dragged out of 声屿: the music file.
func songDragItem(_ song: Track) -> NSItemProvider {
    // A song inside a whole-album file: hand over just that song, cut out as its own lossless file.
    if song.start != nil {
        if let ready = Media.exportedSong(song), let provider = NSItemProvider(contentsOf: ready) {
            provider.suggestedName = ready.deletingPathExtension().lastPathComponent
            return provider
        }
        let provider = NSItemProvider()
        provider.suggestedName = (Media.exportName(song) as NSString).deletingPathExtension
        provider.registerFileRepresentation(forTypeIdentifier: "org.xiph.flac", fileOptions: [], visibility: .all) { done in
            let progress = Progress(totalUnitCount: 1)
            DispatchQueue.global(qos: .userInitiated).async {
                do { done(try Media.exportSong(song), false, nil) } catch { done(nil, false, error) }
                progress.completedUnitCount = 1
            }
            return progress
        }
        return provider
    }
    let provider = NSItemProvider(contentsOf: song.url) ?? NSItemProvider()
    provider.suggestedName = song.url.deletingPathExtension().lastPathComponent
    return provider
}

private struct SongRow: View {
    @ObservedObject var store: PlayerStore
    let song: Track
    let list: [Track]
    @State private var hovering = false
    var selected: Bool { song.id == store.currentID }

    var body: some View {
        HStack(spacing: 9) {
            Button { store.play(song.id, in: list) } label: {
                HStack(spacing: 9) {
                    Group {
                        if selected && store.playing {
                            Image(systemName: "waveform").foregroundColor(Theme.accent)
                        } else {
                            Image(systemName: "play.fill").opacity(hovering || selected ? 1 : 0.35)
                        }
                    }
                    .font(.system(size: 11)).frame(width: 17)
                    Cover(image: store.thumbnail(store.artwork(for: song), side: 80), radius: 6).frame(width: 34)
                    Text(song.title).fontWeight(selected ? .semibold : .regular)
                        .foregroundColor(selected ? Theme.accent : .primary).lineLimit(1)
                    if store.offline.contains(song.id) {
                        Image(systemName: "externaldrive.badge.xmark").font(.system(size: 11)).foregroundStyle(.secondary)
                            .help("这首歌在「\(song.volumeName ?? "外接磁盘")」上，磁盘现在没有连接")
                    }
                    Spacer(minLength: 4)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("播放 \(song.title)")
            Button(song.artist) { store.navigate(.artist(song.artistID)) }
                .buttonStyle(.plain).foregroundStyle(.secondary).lineLimit(1).frame(width: 81, alignment: .leading)
            Text(song.format).font(.caption2).foregroundStyle(.secondary).frame(width: 32, alignment: .leading)
            Text(clock(song.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
            Button { store.favorite(song.id) } label: { Image(systemName: song.favorite ? "heart.fill" : "heart") }
                .buttonStyle(.borderless).help("收藏")
            // A plain button that builds the menu only when clicked. (A SwiftUI Menu puts an AppKit pop-up
            // button in every row, which made long lists and the lyrics-panel animation slow.)
            Button { showSongMenu(store: store, song: song, list: list) } label: {
                Image(systemName: "ellipsis").frame(width: 18, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hovering || selected ? 1 : 0.45)
            .help("更多")
        }
        .contextMenu { SongActions(store: store, song: song, list: list) }
        // Drag a song out to Finder, Mail, WeChat…: the music file itself goes along.
        .onDrag { songDragItem(song) }
        .padding(.horizontal, 9).frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.white.opacity(selected ? 0.075 : hovering ? 0.045 : 0)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.white.opacity(selected ? 0.07 : 0), lineWidth: 1))
        .opacity(store.offline.contains(song.id) ? 0.45 : 1)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

private struct ProfileField: Identifiable {
    let id: String
    let value: String
    init(_ pair: (String, String)) { (id, value) = pair }
}
