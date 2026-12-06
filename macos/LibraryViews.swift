import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum Layout {
    /// Space kept free at the bottom for the floating control bar.
    static let barClearance: CGFloat = 96
}

struct RootView: View {
    @ObservedObject var store: PlayerStore
    @Environment(\.colorScheme) var colors
    @Environment(\.accessibilityReduceMotion) var motionOff
    @State private var dropping = false

    var body: some View {
        ZStack {
            ZStack(alignment: .bottom) {
                HStack(spacing: 10) {
                    sidebar
                    VStack(spacing: 0) {
                        toolbar
                        HStack(spacing: 10) {
                            LibraryBrowser(store: store).frame(maxWidth: .infinity, maxHeight: .infinity)
                            if store.lyricsPanel {
                                LyricsPane(store: store, enlarged: false)
                                    .frame(minWidth: 260, idealWidth: 320, maxWidth: 360)
                                    .glass(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                    .padding(.bottom, Layout.barClearance)
                                    .transition(.move(edge: .trailing).combined(with: .opacity))
                            }
                        }
                        .animation(motionOff ? nil : .easeInOut(duration: 0.28), value: store.lyricsPanel)
                    }
                }
                .padding([.leading, .trailing, .top], 10)
                .artworkPalette(store.current.flatMap { store.artwork(for: $0) }, store: store, animated: false)
                // Floating glass control bar; the music library scrolls underneath it.
                TransportBar(store: store)
            }
            // The library steps back a little while immersive lyrics cover it.
            .scaleEffect(store.immersive ? 0.955 : 1)
            .opacity(store.immersive ? 0.35 : 1)
            .allowsHitTesting(!store.immersive)
            .accessibilityHidden(store.immersive)

            if store.immersive {
                ImmersiveLyrics(store: store)
                    .overlay(alignment: .bottom) { immersiveBar }
                    .tint(Theme.accent)
                    .shadow(color: .black.opacity(0.45), radius: 30, y: -6)
                    .transition(.move(edge: .bottom))
                    .zIndex(1)
            }
        }
        .animation(motionOff ? .easeInOut(duration: 0.18) : .spring(response: 0.58, dampingFraction: 0.9), value: store.immersive)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(Theme.accent)
        .accentColor(Theme.accent)
        .frame(minWidth: 790, minHeight: 515)
        .preferredColorScheme(.dark)
        .onExitCommand { if store.immersive { store.immersive = false } }
        .onChange(of: store.immersive) { _ in store.immersiveBar = false }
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

    /// In immersive mode the control bar stays hidden. Moving the mouse to the bottom edge slides it up.
    private var immersiveBar: some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .frame(height: 30)
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside && !store.immersiveBar { withAnimation(.easeOut(duration: 0.28)) { store.immersiveBar = true } }
                }
            if store.immersiveBar {
                TransportBar(store: store)
                .onHover { inside in
                    if !inside { withAnimation(.easeIn(duration: 0.25)) { store.immersiveBar = false } }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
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
                    .background(selected(item) ? Color.white.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Spacer()
            Text("\(store.tracks.count) 首本地歌曲").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 11)
            Button { store.chooseMusic(folders: true) } label: { Label("导入文件夹", systemImage: "folder.badge.plus") }
                .buttonStyle(PillButtonStyle())
                .padding(.top, 6)
        }
        .padding(12).padding(.top, 8).frame(width: 178)
        .frame(maxHeight: .infinity, alignment: .top)
        .glass(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.bottom, Layout.barClearance)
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
            .padding(.horizontal, 12).frame(height: 32)
            .frame(minWidth: 150, idealWidth: 230, maxWidth: 270)
            .glass(Capsule())
            Button { store.chooseMusic() } label: { Label("导入音乐", systemImage: "plus") }
                .buttonStyle(PillButtonStyle(prominent: true))
                .keyboardShortcut("o")
        }
        .padding(.horizontal, 12)
        .frame(height: 50)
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

struct LibraryBrowser: View {
    @ObservedObject var store: PlayerStore
    @State private var wiki: WikiSelection?
    @State private var contentWidth: CGFloat = 900
    private let columns = [GridItem(.adaptive(minimum: 113, maximum: 220), spacing: 16)]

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
        .background(GeometryReader { area in
            Color.clear
                .onAppear { contentWidth = area.size.width }
                .onChange(of: area.size.width) { contentWidth = $0 }
        })
        .background(Color.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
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
                .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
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
                        Cover(image: store.image(store.artistImage(artist)), radius: 160)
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

    private func songs(_ songs: [Track]) -> some View {
        LazyVStack(alignment: .leading, spacing: 1) {
            if songs.isEmpty { blank("这里还没有歌曲") }
            ForEach(songs) { song in
                SongRow(store: store, song: song, list: songs)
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
                Cover(image: store.image(album.artwork)).frame(width: 136)
                VStack(alignment: .leading, spacing: 9) {
                    heading(album.name, "专辑")
                    Button(album.artist) {
                        if let artist = store.artists.first(where: { $0.id == folded(album.artist) }) {
                            store.navigate(.artist(artist.id))
                        }
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                    Button { playAlbum(album) } label: { Label("播放专辑", systemImage: "play.fill") }
                        .buttonStyle(PillButtonStyle(prominent: true))
                }
                Spacer()
            }
            Text("专辑资料").font(.headline)
            profileCard(key: "album:" + album.id, query: album.name + " " + album.artist, title: album.name,
                        subtitle: album.artist, kind: "专辑", picture: album.artwork, info: [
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
                Cover(image: store.image(store.artistImage(artist)), radius: 110).frame(width: 125)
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
            Text("歌手资料").font(.headline)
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

    /// Two-column profile: the encyclopedia text on the left, picture and facts on the right.
    private func profileCard(key: String, query: String, title: String, subtitle: String?, kind: String,
                             picture: String?, info: [(String, String)]) -> some View {
        let fields = info.filter { !$0.1.isEmpty }.map(ProfileField.init)
        let profile = store.profiles[key]
        let wide = contentWidth > 760
        let image = store.image(picture)

        let side = VStack(alignment: .leading, spacing: 14) {
            Cover(image: image, radius: 16)
                .frame(width: wide ? 240 : 112)
                .shadow(color: .black.opacity(0.38), radius: 18, y: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 19, weight: .bold)).lineLimit(2)
                if let subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
            }
            VStack(spacing: 0) {
                ForEach(fields) { field in
                    Divider().opacity(0.6)
                    HStack(alignment: .firstTextBaseline) {
                        Text(field.id).font(.callout).foregroundStyle(.secondary)
                        Spacer(minLength: 12)
                        Text(field.value).font(.callout.weight(.semibold).monospacedDigit())
                            .multilineTextAlignment(.trailing).lineLimit(2).textSelection(.enabled)
                    }
                    .padding(.vertical, 9)
                }
                Divider().opacity(0.6)
            }
        }
        .frame(width: wide ? 240 : nil, alignment: .leading)

        let main = VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Text(kind + "简介").font(.system(size: 13, weight: .bold)).foregroundColor(.accentColor)
                Rectangle().fill(Color.accentColor.opacity(0.5)).frame(width: 34, height: 1)
            }
            if let profile {
                ProfileText(text: profile.extract)
                HStack(spacing: 14) {
                    Link("维基百科 · \(profile.title)", destination: profile.link)
                    Link("CC BY-SA 4.0", destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!)
                }
                .font(.caption)
                .padding(.top, 4)
            } else {
                Text("还没有\(kind)简介。可以从维基百科联网查找，找到后会保存在这里。")
                    .font(.system(size: 15)).foregroundStyle(.secondary).lineSpacing(6)
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Button { wiki = WikiSelection(id: key, term: query) } label: {
                    Label(profile == nil ? "联网查找简介" : "更换联网资料", systemImage: "globe")
                }
                if profile != nil { Button("移除简介") { store.removeProfile(key) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            Text("\u{201C}").font(.custom("Georgia-Bold", size: 170)).foregroundColor(Color.accentColor.opacity(0.09))
                .offset(x: 6, y: -52).allowsHitTesting(false).accessibilityHidden(true)
        }

        return Group {
            if wide {
                HStack(alignment: .top, spacing: 38) { main; side }
            } else {
                VStack(alignment: .leading, spacing: 22) { side; main }
            }
        }
        .padding(wide ? 32 : 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ProfileBackdrop(image: image))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.08)))
        .shadow(color: .black.opacity(0.25), radius: 24, y: 12)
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
            LinearGradient(colors: [Color(white: 0.15), Color(white: 0.10)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let wash = CoverWash.make(image) {
                Image(nsImage: wash).resizable().interpolation(.high)
                    .saturation(1.4).blur(radius: 55).opacity(0.5)
                    .mask(LinearGradient(colors: [.clear, .black.opacity(0.4), .black], startPoint: .leading, endPoint: .trailing))
            }
            Image(nsImage: Grain.image).resizable(resizingMode: .tile).blendMode(.overlay).opacity(0.06)
        }
    }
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
                    Cover(image: store.image(store.artwork(for: song)), radius: 6).frame(width: 34)
                    Text(song.title).fontWeight(selected ? .semibold : .regular)
                        .foregroundColor(selected ? Theme.accent : .primary).lineLimit(1)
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
        .padding(.horizontal, 9).frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.white.opacity(selected ? 0.075 : hovering ? 0.045 : 0)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.white.opacity(selected ? 0.07 : 0), lineWidth: 1))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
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
