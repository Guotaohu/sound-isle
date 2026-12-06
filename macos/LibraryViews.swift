import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @ObservedObject var store: PlayerStore
    @Environment(\.colorScheme) var colors
    @State private var dropping = false

    var body: some View {
        VStack(spacing: 0) {
            if store.immersive {
                ImmersiveLyrics(store: store)
            } else {
                HStack(spacing: 0) {
                    sidebar
                    Divider()
                    VStack(spacing: 0) {
                        toolbar
                        Divider()
                        HStack(spacing: 0) {
                            LibraryBrowser(store: store).frame(maxWidth: .infinity, maxHeight: .infinity)
                            if store.lyricsPanel {
                                Divider()
                                LyricsPane(store: store, enlarged: false)
                                    .frame(minWidth: 250, idealWidth: 310, maxWidth: 350)
                                    .background(colors == .dark ? AnyView(VisualGlass(material: .sidebar)) : AnyView(Color(nsColor: .controlBackgroundColor)))
                            }
                        }
                    }
                }
                .artworkPalette(store.current.flatMap { store.artwork(for: $0) }, store: store, animated: false)
            }
            Divider()
            TransportBar(store: store)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 790, minHeight: 515)
        .preferredColorScheme(store.appearance == "light" ? .light : store.appearance == "dark" ? .dark : nil)
        .onExitCommand { if store.immersive { store.immersive = false } }
        .onDrop(of: [UTType.fileURL], isTargeted: $dropping, perform: importDrop)
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .padding(12).allowsHitTesting(false)
            }
        }
        .alert(item: $store.problem) { Alert(title: Text("声屿"), message: Text($0.message), dismissButton: .default(Text("好"))) }
        .sheet(isPresented: $store.lyricsDialog) {
            if let track = store.current { LyricsLookup(store: store, track: track) }
        }
        .sheet(isPresented: $store.queueDialog) { QueueSheet(store: store) }
        .sheet(item: $store.inspected) { TrackDetails(store: store, initial: $0) }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Image(systemName: "waveform").font(.title2).foregroundStyle(Color.accentColor)
                Text("声屿").font(.system(size: 23, weight: .semibold))
            }
            .padding(.horizontal, 12).padding(.bottom, 24)
            ForEach([Shelf.home, .songs, .albums, .artists, .favorites], id: \.self) { item in
                Button { store.navigate(item) } label: {
                    HStack {
                        Image(systemName: item.icon).frame(width: 19)
                        Text(item.label)
                        Spacer()
                    }
                    .foregroundStyle(selected(item) ? .primary : .secondary)
                    .padding(.horizontal, 10).frame(height: 37)
                    .background(selected(item) ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Spacer()
            Text("\(store.tracks.count) 首本地歌曲").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 11)
            Button { store.chooseMusic(folders: true) } label: { Label("导入文件夹", systemImage: "folder.badge.plus") }
                .padding(.horizontal, 5).padding(.top, 5)
        }
        .padding(14).padding(.top, 10).frame(width: 171)
        .background(colors == .dark ? AnyView(VisualGlass(material: .sidebar)) : AnyView(Color(nsColor: .controlBackgroundColor)))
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
            TextField("搜索歌曲、歌手、专辑", text: $store.query)
                .textFieldStyle(.roundedBorder).frame(minWidth: 140, idealWidth: 220, maxWidth: 260)
            AppearanceMenu(store: store)
            Button { store.chooseMusic() } label: { Label("导入音乐", systemImage: "plus") }
                .keyboardShortcut("o")
        }
        .padding(.horizontal, 18)
        .frame(height: 52)
        .background(VisualGlass(material: .headerView))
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
        group.notify(queue: .main) { store.importMusic(files.urls) }
        return true
    }
}

private final class DroppedFiles: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [URL] = []
    func add(_ url: URL) { lock.lock(); values.append(url); lock.unlock() }
    var urls: [URL] { lock.lock(); defer { lock.unlock() }; return values }
}

struct AppearanceMenu: View {
    @ObservedObject var store: PlayerStore
    var body: some View {
        Menu {
            Picker("外观", selection: $store.appearance) {
                Text("跟随系统").tag("system")
                Text("浅色").tag("light")
                Text("深色").tag("dark")
            }
        } label: { Image(systemName: "circle.lefthalf.filled").accessibilityLabel("外观") }
        .menuStyle(.borderlessButton).fixedSize().help("浅色 / 深色")
    }
}

struct LibraryBrowser: View {
    @ObservedObject var store: PlayerStore
    @State private var wiki: WikiSelection?
    private let columns = [GridItem(.adaptive(minimum: 113, maximum: 220), spacing: 16)]

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Color.clear.frame(height: 0).id("top")
                    screen
                }
                .padding(.horizontal, 22).padding(.bottom, 25).padding(.top, 9)
                .frame(maxWidth: 1240, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .onChange(of: store.shelf) { _ in reader.scrollTo("top") }
        }
        .background(.regularMaterial)
        .sheet(item: $wiki) { WikiLookup(store: store, selection: $0) }
    }

    @ViewBuilder private var screen: some View {
        let term = folded(store.query)
        if !term.isEmpty {
            let matching = store.tracks.filter { $0.searchText.contains(term) }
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
                    Picker("专辑显示方式", selection: $store.coverFlow) {
                        Label("网格", systemImage: "square.grid.2x2").tag(false)
                        Label("封面流", systemImage: "rectangle.on.rectangle.angled").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 146)
                }
                if store.coverFlow, !store.albums.isEmpty { AlbumFlow(store: store, albums: store.albums) }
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
                Cover(image: store.image(album.artwork), radius: 11).frame(width: 125)
                VStack(alignment: .leading, spacing: 10) {
                    Label("最近导入", systemImage: "opticaldisc").font(.caption).foregroundStyle(.secondary)
                    Text(album.name).font(.system(size: 33, weight: .semibold)).lineLimit(2)
                    Text(album.artist).foregroundStyle(.secondary)
                    HStack {
                        Button { playAlbum(album) } label: { Label("播放专辑", systemImage: "play.fill") }.buttonStyle(.borderedProminent)
                        Button("查看专辑") { store.navigate(.album(album.id)) }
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
                    Button { store.chooseMusic() } label: { Label("导入音乐", systemImage: "plus") }.buttonStyle(.borderedProminent)
                    Button("导入文件夹") { store.chooseMusic(folders: true) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(25)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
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
                        Cover(image: store.image(album.artwork))
                        Text(album.name).font(.headline).lineLimit(1)
                        Text(album.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }.buttonStyle(.plain)
                    .contextMenu { Button("播放专辑") { playAlbum(album) } }
            }
        }
    }

    private var artistGrid: some View {
        LazyVGrid(columns: columns, spacing: 17) {
            ForEach(store.artists) { artist in
                Button { store.navigate(.artist(artist.id)) } label: {
                    VStack(spacing: 7) {
                        Cover(image: store.image(artist.artwork), radius: 160)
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

    private func songs(_ songs: [Track]) -> some View {
        LazyVStack(alignment: .leading, spacing: 1) {
            if songs.isEmpty { blank("这里还没有歌曲") }
            ForEach(songs) { song in
                SongRow(store: store, song: song, list: songs)
                Divider().opacity(0.45)
            }
        }
    }

    private func blank(_ content: String) -> some View {
        Text(content).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120)
    }

    private func albumDetail(_ album: Album) -> some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 20) {
                Cover(image: store.image(album.artwork)).frame(width: 136)
                VStack(alignment: .leading, spacing: 9) {
                    heading(album.name, "专辑")
                    Button(album.artist) {
                        if let artist = store.artists.first(where: { $0.id == folded(album.artist) }) {
                            store.navigate(.artist(artist.id))
                        }
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                    Button("播放专辑") { playAlbum(album) }.buttonStyle(.borderedProminent)
                }
                Spacer()
            }
            Text("专辑资料").font(.headline)
            profileCard(key: "album:" + album.id, query: album.name + " " + album.artist, info: [
                ("收录曲目", "\(album.tracks.count) 首"), ("总时长", clock(album.seconds)),
                ("发行年份", album.year ?? ""), ("流派", album.tracks.compactMap(\.genre).first ?? ""),
                ("唱片公司", album.tracks.compactMap(\.label).first ?? ""),
            ])
            songs(album.tracks)
        }
    }

    private func artistDetail(_ artist: Artist) -> some View {
        let albums = store.albums.filter { album in album.tracks.contains { $0.artistID == artist.id } }
        return VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 20) {
                Cover(image: store.image(artist.artwork), radius: 110).frame(width: 125)
                VStack(alignment: .leading, spacing: 9) {
                    heading(artist.name, "歌手")
                    if let first = artist.tracks.first {
                        Button("播放全部") { store.play(first.id, in: artist.tracks) }.buttonStyle(.borderedProminent)
                    }
                }
                Spacer()
            }
            Text("歌手资料").font(.headline)
            profileCard(key: "artist:" + artist.id, query: artist.name,
                        info: [("收录专辑", "\(albums.count) 张"), ("收录歌曲", "\(artist.tracks.count) 首")])
            albumGrid(albums)
            songs(artist.tracks)
        }
    }

    private func profileCard(key: String, query: String, info: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(info.filter { !$0.1.isEmpty }.map(ProfileField.init)) { field in
                HStack {
                    Text(field.id).foregroundStyle(.secondary).frame(width: 92, alignment: .leading)
                    Text(field.value).textSelection(.enabled)
                }
            }
            if let profile = store.profiles[key] {
                Text(profile.extract).lineSpacing(5).textSelection(.enabled)
                Link("维基百科 · \(profile.title)", destination: profile.link).font(.caption)
            }
            Button("联网查找简介") { wiki = WikiSelection(id: key, term: query) }.controlSize(.small)
        }
        .padding(13).frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 9))
    }
}

private struct SongRow: View {
    @ObservedObject var store: PlayerStore
    let song: Track
    let list: [Track]
    var selected: Bool { song.id == store.currentID }

    var body: some View {
        HStack(spacing: 9) {
            Button { store.play(song.id, in: list) } label: {
                HStack(spacing: 9) {
                    Image(systemName: selected && store.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 10)).frame(width: 17)
                    Cover(image: store.image(store.artwork(for: song)), radius: 5).frame(width: 31)
                    Text(song.title).fontWeight(selected ? .semibold : .regular).lineLimit(1)
                    Spacer(minLength: 4)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("播放 \(song.title)")
            Button(song.artist) { store.navigate(.artist(song.artistID)) }
                .buttonStyle(.plain).foregroundStyle(.secondary).lineLimit(1).frame(width: 81, alignment: .leading)
            Text(song.format).font(.caption2).foregroundStyle(.secondary).frame(width: 32, alignment: .leading)
            Text(clock(song.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
            Button { store.favorite(song.id) } label: { Image(systemName: song.favorite ? "heart.fill" : "heart") }
                .buttonStyle(.borderless).help("收藏")
            Button { store.inspected = song } label: { Image(systemName: "info.circle") }
                .buttonStyle(.borderless).help("歌曲信息")
        }
        .padding(.horizontal, 7).frame(height: 44)
        .background(selected ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
    }
}

struct AlbumFlow: View {
    @ObservedObject var store: PlayerStore
    let albums: [Album]
    @Environment(\.accessibilityReduceMotion) var motionOff
    @State private var chosen = 0

    private var index: Int { min(chosen, albums.count - 1) }

    var body: some View {
        if albums.indices.contains(index) {
            VStack(spacing: 12) {
                GeometryReader { area in
                    let width = min(area.size.width * 0.49, 255)
                    ZStack {
                        ForEach(albums.indices.filter { abs($0 - index) <= 3 }, id: \.self) { position in
                            let offset = position - index
                            let album = albums[position]
                            Button {
                                if offset == 0 { store.navigate(.album(album.id)) }
                                else { select(position) }
                            } label: {
                                Cover(image: store.image(album.artwork), radius: 11)
                                    .frame(width: width).shadow(color: .black.opacity(0.22), radius: 11, y: 7)
                            }
                            .buttonStyle(.plain)
                            .rotation3DEffect(.degrees(Double(offset.signum()) * -40), axis: (x: 0, y: 1, z: 0))
                            .scaleEffect(offset == 0 ? 1 : 0.82)
                            .offset(x: CGFloat(offset) * width * 0.44 + CGFloat(offset.signum()) * width * 0.13)
                            .opacity(offset == 0 ? 1 : abs(offset) == 1 ? 0.85 : 0.44)
                            .zIndex(Double(4 - abs(offset)))
                            .accessibilityLabel(album.name)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 24).onEnded {
                        if abs($0.translation.width) > abs($0.translation.height) {
                            select(index + ($0.translation.width < 0 ? 1 : -1))
                        }
                    })
                }
                .frame(height: 305)

                HStack {
                    Button { select(index - 1) } label: { Image(systemName: "chevron.left") }.disabled(index == 0)
                    Spacer()
                    VStack(spacing: 5) {
                        Text(albums[index].name).font(.title2).lineLimit(1)
                        Text(albums[index].artist + "  ·  \(index + 1) / \(albums.count)").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { select(index + 1) } label: { Image(systemName: "chevron.right") }.disabled(index + 1 == albums.count)
                }.padding(.horizontal, 21).padding(.bottom, 15)
            }
            .artworkPalette(albums[index].artwork, store: store, animated: false)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .focusable()
            .onMoveCommand { direction in
                if direction == .left { select(index - 1) }
                else if direction == .right { select(index + 1) }
            }
        }
    }

    private func select(_ position: Int) {
        guard albums.indices.contains(position) else { return }
        withAnimation(motionOff ? nil : .spring(response: 0.34, dampingFraction: 0.83)) { chosen = position }
    }
}

private struct ProfileField: Identifiable {
    let id: String
    let value: String
    init(_ pair: (String, String)) { (id, value) = pair }
}
