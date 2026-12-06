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

/// Very dark ground tinted by the selected album.
struct FlowBackdrop: View {
    let image: NSImage?

    var body: some View {
        ZStack {
            Color(red: 0.06, green: 0.055, blue: 0.05)
            if let wash = CoverWash.make(image) {
                Image(nsImage: wash).resizable().interpolation(.high)
                    .saturation(1.3).blur(radius: 70).opacity(0.55)
            }
            LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [.clear, .black.opacity(0.5)], center: .center, startRadius: 120, endRadius: 950)
            Image(nsImage: Grain.image).resizable(resizingMode: .tile).blendMode(.overlay).opacity(0.06)
        }
        .clipped()
        .allowsHitTesting(false)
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

/// A CD jewel case: hinged spine on the left, booklet behind clear plastic, a glossy sheen and bright edges.
struct JewelCase: View {
    let image: NSImage?
    /// Real jewel cases are a little wider than tall (142 × 125 mm).
    static let aspect: CGFloat = 1.12

    var body: some View {
        GeometryReader { area in
            let width = area.size.width
            let height = area.size.height
            let spine = width - height
            let corner = max(2, width * 0.012)
            ZStack(alignment: .leading) {
                Color(white: 0.07)
                Cover(image: image, radius: 0)
                    .frame(width: height, height: height)
                    .offset(x: spine)
                // Spine with its moulded hinge ridges
                ZStack {
                    LinearGradient(colors: [Color(white: 0.26), Color(white: 0.07), Color(white: 0.16), Color(white: 0.05)],
                                   startPoint: .leading, endPoint: .trailing)
                    HStack(spacing: spine * 0.18) {
                        Rectangle().fill(Color.white.opacity(0.14)).frame(width: 1)
                        Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1)
                    }
                    .padding(.vertical, height * 0.03)
                }
                .frame(width: spine)
                Rectangle().fill(Color.white.opacity(0.3)).frame(width: 1).offset(x: spine)
                Rectangle().fill(Color.black.opacity(0.5)).frame(width: 2).offset(x: spine + 1)
                // Clear plastic front: sheen across the top-left, a faint line along the bottom
                LinearGradient(stops: [
                    .init(color: .white.opacity(0.30), location: 0),
                    .init(color: .white.opacity(0.08), location: 0.32),
                    .init(color: .clear, location: 0.48),
                    .init(color: .clear, location: 0.82),
                    .init(color: .white.opacity(0.07), location: 1),
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
                .allowsHitTesting(false)
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.12), .white.opacity(0.25)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        }
        .aspectRatio(JewelCase.aspect, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// The row of covers with mirror reflections.
struct CoverFlowStrip: View {
    @ObservedObject var store: PlayerStore
    let albums: [Album]
    let coverWidth: CGFloat

    var body: some View {
        let index = min(max(store.flowIndex, 0), albums.count - 1)
        let centreIsPlaying = store.currentAlbum?.id == albums[index].id
        let discShift: CGFloat = centreIsPlaying ? coverWidth * 0.24 : 0
        ZStack {
            ForEach(albums.indices.filter { abs($0 - index) <= 4 }, id: \.self) { position in
                let offset = position - index
                let album = albums[position]
                let side = CGFloat(offset.signum())
                let x: CGFloat = offset == 0 ? -discShift
                    : CGFloat(offset) * coverWidth * 0.34 + side * coverWidth * 0.46 + (offset > 0 ? discShift * 1.3 : -discShift)
                item(album, centre: offset == 0, showDisc: offset == 0 && centreIsPlaying)
                    .rotation3DEffect(.degrees(Double(side) * -50), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                    .scaleEffect(offset == 0 ? 1 : 0.84)
                    .offset(x: x)
                    .opacity(offset == 0 ? 1 : [0, 0.88, 0.62, 0.38, 0.18][min(abs(offset), 4)])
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

    private func item(_ album: Album, centre: Bool, showDisc: Bool) -> some View {
        let image = store.image(album.artwork)
        return VStack(spacing: 4) {
            ZStack {
                if centre {
                    CompactDisc(image: image, angle: store.position * 40)
                        .animation(.linear(duration: 0.16), value: store.position)
                        .frame(width: coverWidth / JewelCase.aspect * 0.95)
                        .offset(x: showDisc ? coverWidth * 0.5 : 0)
                        .opacity(showDisc ? 1 : 0)
                }
                JewelCase(image: image)
                    .frame(width: coverWidth)
                    .shadow(color: .black.opacity(0.5), radius: 16, y: 10)
            }
            // Reflection on a glossy floor
            JewelCase(image: image)
                .frame(width: coverWidth)
                .scaleEffect(x: 1, y: -1)
                .frame(height: coverWidth * 0.28, alignment: .top)
                .clipped()
                .mask(LinearGradient(colors: [.white.opacity(0.32), .clear], startPoint: .top, endPoint: .bottom))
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

/// Songs of the selected album; the one playing is gold.
struct FlowTrackList: View {
    @ObservedObject var store: PlayerStore
    let album: Album

    var body: some View {
        VStack(spacing: 2) {
            ForEach(Array(album.tracks.enumerated()), id: \.element.id) { number, song in
                let current = store.currentID == song.id
                Button {
                    if current { store.togglePlayback() } else { store.playAlbum(album, from: song.id) }
                } label: {
                    HStack(spacing: 12) {
                        Group {
                            if current && store.playing { Image(systemName: "waveform") }
                            else { Text("\(song.trackNumber ?? number + 1)") }
                        }
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundColor(current ? Theme.accent : .secondary)
                        .frame(width: 22, alignment: .trailing)
                        Text(song.title)
                            .font(.system(size: 14, weight: current ? .semibold : .regular))
                            .foregroundColor(current ? Theme.accent : .primary).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(clock(song.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12).frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(current ? 0.07 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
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

/// Inline cover flow on the album page.
struct AlbumFlow: View {
    @ObservedObject var store: PlayerStore
    let albums: [Album]
    @State private var showTracks = false
    @Environment(\.accessibilityReduceMotion) var motionOff

    var body: some View {
        let album = albums[min(max(store.flowIndex, 0), albums.count - 1)]
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 10) {
                GeometryReader { area in
                    CoverFlowStrip(store: store, albums: albums, coverWidth: min(area.size.width * 0.3, 230))
                        .frame(width: area.size.width, height: area.size.height)
                }
                .frame(height: 330)
                .padding(.top, 26)
                FlowCaption(store: store, album: album, showTracks: $showTracks)
                    .padding(.bottom, 22)
            }
            .frame(maxWidth: .infinity)
            .background(FlowBackdrop(image: store.image(album.artwork)))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.06)))
            .contentShape(Rectangle())
            .gesture(flowDrag(store))
            if showTracks {
                FlowTrackList(store: store, album: album).transition(.opacity)
            }
        }
        .animation(motionOff ? nil : .spring(response: 0.42, dampingFraction: 0.86), value: store.flowIndex)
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
                        let listWidth: CGFloat = area.size.width > 980 ? 340 : 0
                        let cover = max(140, min((area.size.width - listWidth) * 0.28, area.size.height * 0.42, 360))
                        HStack(spacing: 0) {
                            VStack(spacing: 18) {
                                Spacer(minLength: 0)
                                CoverFlowStrip(store: store, albums: albums, coverWidth: cover)
                                    .frame(height: cover * 1.36)
                                FlowCaption(store: store, album: album)
                                LyricTicker(store: store, album: album).frame(height: 70)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                            .gesture(flowDrag(store))
                            if listWidth > 0 {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("曲目").font(.headline).padding(.horizontal, 14).padding(.top, 18)
                                    ScrollView(.vertical, showsIndicators: false) {
                                        FlowTrackList(store: store, album: album).padding(.horizontal, 8).padding(.bottom, 24)
                                    }
                                }
                                .frame(width: listWidth)
                                .background(Color.black.opacity(0.22))
                                .overlay(alignment: .leading) { Hairline(vertical: true) }
                            }
                        }
                    }
                }
                .background(FlowBackdrop(image: store.image(album.artwork)).ignoresSafeArea())
            } else {
                Color.black.ignoresSafeArea()
            }
        }
        .animation(motionOff ? nil : .spring(response: 0.42, dampingFraction: 0.86), value: store.flowIndex)
        .animation(motionOff ? nil : .spring(response: 0.5, dampingFraction: 0.85), value: store.currentAlbum?.id)
        .onAppear { if store.flowIndex >= albums.count { store.flowIndex = 0 } }
    }
}
