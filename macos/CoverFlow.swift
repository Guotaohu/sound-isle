import AppKit
import SwiftUI

// MARK: - Cover flow
//
// Albums stand side by side like CD cases. The album in the middle can be played: its disc slides out
// from behind the cover and turns while the music plays. The same strip appears inline in the album
// page and as a full-window stage with the track list and the line of lyrics being sung.

@MainActor private func flowDrag(_ store: PlayerStore) -> some Gesture {
    DragGesture(minimumDistance: 24).onEnded { value in
        guard abs(value.translation.width) > abs(value.translation.height) else { return }
        store.moveFlow(value.translation.width < 0 ? 1 : -1)
    }
}

/// A printed compact disc: cover art on the face, clear plastic hub, centre hole and a rainbow sheen.
struct CompactDisc: View {
    let image: NSImage?
    var angle: Double

    var body: some View {
        GeometryReader { area in
            let size = min(area.size.width, area.size.height)
            ZStack {
                Group {
                    if let image {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        LinearGradient(colors: [Color(white: 0.78), Color(white: 0.42)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
                .frame(width: size, height: size)
                .rotationEffect(.degrees(angle))
                // The light stays still while the disc turns, like on a real CD.
                AngularGradient(colors: [.clear, .cyan.opacity(0.20), .clear, .pink.opacity(0.16), .clear,
                                         .yellow.opacity(0.14), .clear, .white.opacity(0.18), .clear], center: .center)
                    .blendMode(.screen)
                Circle().fill(Color.white.opacity(0.24)).frame(width: size * 0.34, height: size * 0.34)
                Circle().stroke(Color.white.opacity(0.38), lineWidth: 1).frame(width: size * 0.34, height: size * 0.34)
                Circle().stroke(Color.white.opacity(0.2), lineWidth: 1).frame(width: size * 0.22, height: size * 0.22)
                Circle().frame(width: size * 0.105, height: size * 0.105).blendMode(.destinationOut)
            }
            .frame(width: size, height: size)
            .compositingGroup()
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
            .frame(width: area.size.width, height: area.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// An album cover with depth: soft highlight across the top, a fine bright rim, and shading
/// that darkens it as it turns away from you.
struct FlowArt: View {
    let image: NSImage?
    /// -1 … 1: how far the cover is turned (0 = facing you).
    var turn: Double = 0

    var body: some View {
        Cover(image: image, radius: 4)
            .overlay(
                LinearGradient(stops: [
                    .init(color: .white.opacity(0.16), location: 0),
                    .init(color: .white.opacity(0.03), location: 0.35),
                    .init(color: .clear, location: 0.6),
                ], startPoint: .top, endPoint: .bottom)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .allowsHitTesting(false)
            )
            .overlay(
                // Turned covers get darker toward their far edge, like real light falling on them.
                LinearGradient(colors: [.black.opacity(turn < 0 ? 0.55 * abs(turn) : 0), .black.opacity(turn > 0 ? 0.55 * turn : 0)],
                               startPoint: .leading, endPoint: .trailing)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .allowsHitTesting(false)
            )
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
    }
}

/// The disc behind the centre cover. It is the only part that redraws while the music plays,
/// so the covers around it stay still and cheap.
struct SpinningDisc: View {
    let store: PlayerStore
    let image: NSImage?

    var body: some View { Spin(clock: store.clock, image: image) }

    private struct Spin: View {
        @ObservedObject var clock: PlaybackClock
        let image: NSImage?
        var body: some View {
            CompactDisc(image: image, angle: clock.position * 40)
                .animation(.linear(duration: 0.16), value: clock.position)
        }
    }
}

/// The row of covers with mirror reflections. Equatable: it redraws only when the selection,
/// the album playing or the size changes — not on every tick of the playback clock.
struct CoverFlowStrip: View, Equatable {
    let store: PlayerStore
    let albums: [Album]
    let index: Int
    let playingAlbum: String?
    let coverWidth: CGFloat

    static func == (a: CoverFlowStrip, b: CoverFlowStrip) -> Bool {
        a.index == b.index && a.playingAlbum == b.playingAlbum && a.coverWidth == b.coverWidth
            && a.albums.map(\.id) == b.albums.map(\.id)
    }

    var body: some View {
        let index = min(max(self.index, 0), albums.count - 1)
        let centreIsPlaying = playingAlbum == albums[index].id
        let discShift: CGFloat = centreIsPlaying ? coverWidth * 0.24 : 0
        ZStack {
            ForEach(albums.indices.filter { abs($0 - index) <= 3 }, id: \.self) { position in
                let offset = position - index
                let album = albums[position]
                let side = CGFloat(offset.signum())
                let x: CGFloat = offset == 0 ? -discShift
                    : CGFloat(offset) * coverWidth * 0.34 + side * coverWidth * 0.46 + (offset > 0 ? discShift * 1.3 : -discShift)
                item(album, centre: offset == 0, showDisc: offset == 0 && centreIsPlaying, turn: Double(side))
                    .rotation3DEffect(.degrees(Double(side) * -55), axis: (x: 0, y: 1, z: 0), anchor: .center, perspective: 0.7)
                    .scaleEffect(offset == 0 ? 1 : 0.84)
                    .offset(x: x)
                    .opacity(offset == 0 ? 1 : [0, 0.9, 0.6, 0.3][min(abs(offset), 3)])
                    .zIndex(Double(10 - abs(offset)))
                    .onTapGesture {
                        if offset != 0 { store.flowIndex = position }
                        else if centreIsPlaying { store.togglePlayback() }
                        else { store.playAlbum(album) }
                    }
                    .help(offset == 0 ? (centreIsPlaying ? "播放 / 暂停" : "播放《\(album.name)》") : album.name)
                    .accessibilityLabel(album.name)
                    .accessibilityAddTraits(.isButton)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func item(_ album: Album, centre: Bool, showDisc: Bool, turn: Double) -> some View {
        // A small copy of the cover (about 2× its size on screen) keeps each frame cheap to draw.
        let image = store.thumbnail(album.artwork, side: Int(coverWidth * 2))
        return VStack(spacing: 4) {
            ZStack {
                if centre {
                    SpinningDisc(store: store, image: image)
                        .frame(width: coverWidth * 0.94)
                        .offset(x: showDisc ? coverWidth * 0.5 : 0)
                        .opacity(showDisc ? 1 : 0)
                }
                FlowArt(image: image, turn: turn)
                    .frame(width: coverWidth)
                    .drawingGroup()
                    .shadow(color: .black.opacity(centre ? 0.5 : 0.4), radius: centre ? 20 : 12, y: centre ? 14 : 8)
            }
            // Reflection on a glossy floor
            FlowArt(image: image, turn: turn)
                .frame(width: coverWidth)
                .scaleEffect(x: 1, y: -1)
                .frame(height: coverWidth * 0.4, alignment: .top)
                .clipped()
                .mask(LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.05), .clear], startPoint: .top, endPoint: .bottom))
                .drawingGroup()
                .allowsHitTesting(false)
        }
    }
}

/// Album name, details and controls under the strip.
struct FlowCaption: View {
    @ObservedObject var store: PlayerStore
    let album: Album
    var showTracks: Binding<Bool>? = nil

    var body: some View {
        let isCurrent = store.currentAlbum?.id == album.id
        let playingHere = isCurrent && store.playing
        let details = [album.artist, album.year ?? "", "\(album.tracks.count) 首"].filter { !$0.isEmpty }.joined(separator: " · ")
        VStack(spacing: 6) {
            Text(album.name).font(.system(size: 22, weight: .bold)).lineLimit(1)
            Text(details).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 10) {
                Button { store.moveFlow(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(PillButtonStyle()).disabled(store.flowIndex <= 0).help("上一张（←）")
                Button {
                    if isCurrent { store.togglePlayback() } else { store.playAlbum(album) }
                } label: {
                    Label(playingHere ? "暂停" : "播放", systemImage: playingHere ? "pause.fill" : "play.fill")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                if let showTracks {
                    Button { withAnimation(.easeInOut(duration: 0.25)) { showTracks.wrappedValue.toggle() } } label: {
                        Label(showTracks.wrappedValue ? "收起曲目" : "曲目", systemImage: "list.bullet")
                    }
                    .buttonStyle(PillButtonStyle())
                }
                if !store.flowStage {
                    Button { store.flowStage = true } label: { Label("全屏", systemImage: "arrow.up.left.and.arrow.down.right") }
                        .buttonStyle(PillButtonStyle())
                }
                Button("查看专辑") { store.flowStage = false; store.navigate(.album(album.id)) }
                    .buttonStyle(PillButtonStyle())
                Button { store.moveFlow(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(PillButtonStyle()).disabled(store.flowIndex >= store.albums.count - 1).help("下一张（→）")
            }
            .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
    }
}

/// Songs of the selected album.
struct FlowTrackList: View {
    @ObservedObject var store: PlayerStore
    let album: Album

    var body: some View {
        VStack(spacing: 1) {
            ForEach(Array(album.tracks.enumerated()), id: \.element.id) { number, song in
                FlowTrackRow(store: store, album: album, song: song, number: song.trackNumber ?? number + 1)
            }
        }
    }
}

private struct FlowTrackRow: View {
    @ObservedObject var store: PlayerStore
    let album: Album
    let song: Track
    let number: Int
    @State private var hovering = false

    var body: some View {
        let current = store.currentID == song.id
        Button {
            if current { store.togglePlayback() } else { store.playAlbum(album, from: song.id) }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    if current && store.playing {
                        Image(systemName: "waveform").font(.system(size: 12, weight: .semibold))
                    } else if hovering {
                        Image(systemName: "play.fill").font(.system(size: 10))
                    } else {
                        Text("\(number)").font(.system(size: 12, weight: .medium).monospacedDigit())
                    }
                }
                .foregroundColor(current ? .primary : .secondary)
                .frame(width: 20)
                Text(song.title)
                    .font(.system(size: 14, weight: current ? .semibold : .regular))
                    .foregroundColor(.primary.opacity(current ? 1 : 0.86))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(clock(song.duration)).font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(current ? 0.08 : hovering ? 0.045 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .contextMenu { SongActions(store: store, song: song, list: album.tracks) }
    }
}

/// The line being sung, when the playing song belongs to this album. Click it to open immersive lyrics.
struct LyricTicker: View {
    @ObservedObject var store: PlayerStore
    let album: Album

    var body: some View {
        let line: String? = {
            guard store.currentAlbum?.id == album.id, let lyrics = store.currentLyrics,
                  let index = store.activeLine, lyrics.lines.indices.contains(index) else { return nil }
            let text = lyrics.lines[index].text
            return text.isEmpty ? nil : text
        }()
        ZStack {
            if let line {
                Text(line)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .id(line)
                    .transition(.opacity.combined(with: .offset(y: 8)))
            }
        }
        .frame(maxWidth: 640)
        .animation(.easeOut(duration: 0.35), value: line)
        .contentShape(Rectangle())
        .onTapGesture { if line != nil { store.immersive = true } }
        .help("打开沉浸歌词")
    }
}

/// Inline cover flow on the album page. No box of its own: it sits on the page's album colours.
struct AlbumFlow: View {
    @ObservedObject var store: PlayerStore
    let albums: [Album]
    @State private var showTracks = false
    @Environment(\.accessibilityReduceMotion) var motionOff

    var body: some View {
        let album = albums[min(max(store.flowIndex, 0), albums.count - 1)]
        VStack(spacing: 14) {
            GeometryReader { area in
                CoverFlowStrip(store: store, albums: albums, index: store.flowIndex,
                               playingAlbum: store.currentAlbum?.id, coverWidth: min(area.size.width * 0.3, 230))
                    .equatable()
                    .frame(width: area.size.width, height: area.size.height)
            }
            .frame(height: 330)
            .padding(.top, 18)
            .contentShape(Rectangle())
            .gesture(flowDrag(store))
            FlowCaption(store: store, album: album, showTracks: $showTracks)
            if showTracks {
                FlowTrackList(store: store, album: album)
                    .frame(maxWidth: 640)
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(motionOff ? nil : .spring(response: 0.4, dampingFraction: 0.88), value: store.flowIndex)
        .animation(motionOff ? nil : .spring(response: 0.5, dampingFraction: 0.85), value: store.currentAlbum?.id)
        .onAppear { store.focusFlowOnCurrent() }
    }
}

/// Full-window cover flow: big covers, the disc, the album's songs on the right and the current lyric line.
struct AlbumFlowStage: View {
    @ObservedObject var store: PlayerStore
    @Environment(\.accessibilityReduceMotion) var motionOff

    var body: some View {
        let albums = store.albums
        ZStack {
            if let album = store.flowAlbum {
                VStack(spacing: 0) {
                    HStack {
                        Button { store.flowStage = false } label: { Label("返回", systemImage: "chevron.down") }
                            .buttonStyle(PillButtonStyle()).help("收起（Esc）")
                        Spacer()
                        Button { NSApp.keyWindow?.toggleFullScreen(nil) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                            .buttonStyle(PillButtonStyle()).help("全屏")
                    }
                    .padding(.horizontal, 24).frame(height: 54)

                    GeometryReader { area in
                        let listWidth: CGFloat = area.size.width > 980 ? 330 : 0
                        let cover = max(140, min((area.size.width - listWidth) * 0.28, area.size.height * 0.42, 360))
                        HStack(spacing: 0) {
                            VStack(spacing: 18) {
                                Spacer(minLength: 0)
                                CoverFlowStrip(store: store, albums: albums, index: store.flowIndex,
                                               playingAlbum: store.currentAlbum?.id, coverWidth: cover)
                                    .equatable()
                                    .frame(height: cover * 1.36)
                                FlowCaption(store: store, album: album)
                                LyricTicker(store: store, album: album).frame(height: 70)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                            .gesture(flowDrag(store))
                            if listWidth > 0 {
                                // The songs float on the right over a soft shade, no hard panel.
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("曲目").font(.system(size: 15, weight: .semibold))
                                    Text("\(album.tracks.count) 首 · \(clock(album.seconds))")
                                        .font(.system(size: 12)).foregroundStyle(.secondary)
                                        .padding(.bottom, 10)
                                    ScrollView(.vertical, showsIndicators: false) {
                                        FlowTrackList(store: store, album: album).padding(.bottom, 24)
                                    }
                                    .frame(maxHeight: area.size.height * 0.62)
                                }
                                .padding(.horizontal, 22)
                                .frame(width: listWidth)
                                .frame(maxHeight: .infinity)
                                .background(LinearGradient(colors: [.clear, .black.opacity(0.22)], startPoint: .leading, endPoint: .trailing))
                            }
                        }
                    }
                }
                .background(
                    Color(red: 0.06, green: 0.055, blue: 0.05)
                        .overlay(Color.clear.artworkPalette(album.artwork, store: store, animated: false))
                        .ignoresSafeArea()
                )
            } else {
                Color.black.ignoresSafeArea()
            }
        }
        .animation(motionOff ? nil : .spring(response: 0.4, dampingFraction: 0.88), value: store.flowIndex)
        .animation(motionOff ? nil : .spring(response: 0.5, dampingFraction: 0.85), value: store.currentAlbum?.id)
        .onAppear { if store.flowIndex >= albums.count { store.flowIndex = 0 } }
    }
}
