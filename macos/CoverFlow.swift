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

    var body: some View { Spin(spin: store.spin, image: image) }

    /// Same speed as before (40° a second while playing), but the disc now has weight:
    /// it slows to a stop when the music pauses and speeds up again when it plays.
    private struct Spin: View {
        @ObservedObject var spin: EasedClock
        let image: NSImage?
        var body: some View {
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !spin.moving)) { context in
                CompactDisc(image: image, angle: (spin.value(at: context.date) * 40).truncatingRemainder(dividingBy: 360))
            }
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
    var flipped = false

    static func == (a: CoverFlowStrip, b: CoverFlowStrip) -> Bool {
        guard a.index == b.index, a.playingAlbum == b.playingAlbum, a.coverWidth == b.coverWidth,
              a.flipped == b.flipped, a.albums.count == b.albums.count else { return false }
        return a.visible.allSatisfy { i in
            a.albums[i].id == b.albums[i].id && a.albums[i].tracks == b.albums[i].tracks
        }
    }

    private var visible: Range<Int> {
        let centre = max(0, min(index, albums.count - 1))
        return max(0, centre - 3)..<min(albums.count, centre + 4)
    }

    var body: some View {
        let index = max(0, min(self.index, albums.count - 1))
        let centreIsPlaying = !albums.isEmpty && playingAlbum == albums[index].id
        let discShift: CGFloat = centreIsPlaying && !flipped ? coverWidth * 0.24 : 0
        ZStack {
            ForEach(visible, id: \.self) { position in
                let offset = position - index
                let album = albums[position]
                let side = CGFloat(offset.signum())
                let x: CGFloat = offset == 0 ? -discShift
                    : CGFloat(offset) * coverWidth * 0.34 + side * coverWidth * 0.46 + (offset > 0 ? discShift * 1.3 : -discShift)
                item(album, centre: offset == 0, showDisc: offset == 0 && centreIsPlaying && !flipped, turn: Double(side))
                    .rotation3DEffect(.degrees(Double(side) * -55), axis: (x: 0, y: 1, z: 0), anchor: .center, perspective: 0.7)
                    .scaleEffect(offset == 0 ? 1 : 0.84)
                    .offset(x: x)
                    .opacity(offset == 0 ? 1 : [0, 0.9, 0.6, 0.3][min(abs(offset), 3)])
                    .zIndex(Double(10 - abs(offset)))
                    .onTapGesture {
                        store.cancelFlowSpin()
                        if offset != 0 { store.flowIndex = position }
                        else if flipped { store.flowFlipped = false }
                        else if centreIsPlaying { store.togglePlayback() }
                        else { store.playAlbum(album) }
                    }
                    .contextMenu {
                        if offset == 0 {
                            Button(flipped ? "翻回正面" : "翻到背面") { store.flowFlipped.toggle() }
                        }
                    }
                    .help(offset == 0 ? (flipped ? "翻回正面" : centreIsPlaying ? "播放 / 暂停" : "播放《\(album.name)》") : album.name)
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
                if album.id == playingAlbum {
                    SpinningDisc(store: store, image: image)
                        .frame(width: coverWidth * 0.94)
                        .offset(x: showDisc ? coverWidth * 0.5 : 0)
                        .opacity(showDisc ? 1 : 0)
                        .allowsHitTesting(false)
                }
                FlipCard(angle: centre && flipped ? 180 : 0) {
                    FlowArt(image: image, turn: turn)
                } back: {
                    AlbumBack(album: album, image: image, width: coverWidth)
                }
                    .frame(width: coverWidth, height: coverWidth)
                    .shadow(color: .black.opacity(centre ? 0.5 : 0.4), radius: centre ? 20 : 12, y: centre ? 14 : 8)
            }
            // Reflection on a glossy floor
            FlipCard(angle: centre && flipped ? 180 : 0) {
                FlowArt(image: image, turn: turn)
            } back: {
                AlbumBack(album: album, image: image, width: coverWidth)
            }
                .frame(width: coverWidth, height: coverWidth)
                .scaleEffect(x: 1, y: -1)
                .frame(height: coverWidth * 0.4, alignment: .top)
                .clipped()
                .mask(LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.05), .clear], startPoint: .top, endPoint: .bottom))
                .drawingGroup()
                .allowsHitTesting(false)
        }
    }
}

/// Turns a card over around its vertical axis like a real jewel case. The angle is animated; the face
/// shown switches exactly when the card is edge-on, so the two sides never show through each other.
struct FlipCard<Front: View, Back: View>: View, Animatable {
    var angle: Double
    @ViewBuilder var front: () -> Front
    @ViewBuilder var back: () -> Back

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        let showingBack = angle.truncatingRemainder(dividingBy: 360) > 90
        ZStack {
            if showingBack {
                back().rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
            } else {
                front()
            }
        }
        .drawingGroup()
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
    }
}

/// The back of the case: the track list and the year, printed like a CD inlay.
struct AlbumBack: View {
    let album: Album
    let image: NSImage?
    let width: CGFloat

    var body: some View {
        let unit = width / 230
        let room = max(4, Int((width - 74 * unit) / (13.5 * unit)))
        let discs = album.discs
        let lines: [(String, String, String)] = {
            var rows: [(String, String, String)] = []
            for (number, song) in album.tracks.enumerated() {
                if let discs, let first = discs.first(where: { $0.tracks.first?.id == song.id }) {
                    rows.append(("", "CD \(first.number)", ""))
                }
                rows.append(("\(song.trackNumber ?? number + 1)", song.title, clock(song.duration)))
            }
            return rows
        }()
        let shown = lines.count > room ? Array(lines.prefix(room - 1)) : lines
        ZStack {
            // Ground: the cover's colours, deep and blurred, under a dark film.
            Color(white: 0.07)
            if let wash = CoverWash.make(image) {
                Image(nsImage: wash).resizable().interpolation(.high).blur(radius: 18 * unit).opacity(0.55)
            }
            LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.62)], startPoint: .top, endPoint: .bottom)
            Image(nsImage: Grain.image).resizable(resizingMode: .tile).blendMode(.overlay).opacity(0.09)
            VStack(alignment: .leading, spacing: 0) {
                Text(album.name)
                    .font(.system(size: 13 * unit, weight: .semibold, design: .serif))
                    .lineLimit(1)
                Text([album.artist, album.year ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 9 * unit, design: .serif)).foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
                    .padding(.top, 2 * unit)
                Rectangle().fill(Color.white.opacity(0.18)).frame(height: 0.6).padding(.vertical, 7 * unit)
                VStack(alignment: .leading, spacing: 3.5 * unit) {
                    ForEach(shown.indices, id: \.self) { i in
                        let row = shown[i]
                        if row.0.isEmpty {
                            Text(row.1).font(.system(size: 8 * unit, weight: .semibold)).tracking(1.2)
                                .foregroundColor(.white.opacity(0.5)).padding(.top, i == 0 ? 0 : 3 * unit)
                        } else {
                            HStack(spacing: 6 * unit) {
                                Text(row.0).font(.system(size: 8.5 * unit).monospacedDigit())
                                    .foregroundColor(.white.opacity(0.45)).frame(width: 13 * unit, alignment: .trailing)
                                Text(row.1).font(.system(size: 9.5 * unit)).foregroundColor(.white.opacity(0.88)).lineLimit(1)
                                Spacer(minLength: 4 * unit)
                                Text(row.2).font(.system(size: 8.5 * unit).monospacedDigit()).foregroundColor(.white.opacity(0.45))
                            }
                        }
                    }
                    if shown.count < lines.count {
                        Text("另有 \(lines.count - shown.count) 首").font(.system(size: 8.5 * unit))
                            .foregroundColor(.white.opacity(0.45))
                    }
                }
                Spacer(minLength: 0)
                HStack {
                    Text("\(album.tracks.count) 首 · \(clock(album.seconds))")
                    Spacer()
                    Text(album.tracks.compactMap(\.label).first ?? "")
                }
                .font(.system(size: 8 * unit)).foregroundColor(.white.opacity(0.45)).lineLimit(1)
            }
            .padding(13 * unit)
            .foregroundColor(.white)
        }
        .frame(width: width, height: width)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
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
            // Wide windows get labelled buttons; when the space runs out (small window, lyrics panel open)
            // the same buttons become icons, so nothing is ever cut off.
            Group {
                if #available(macOS 13, *) {
                    ViewThatFits(in: .horizontal) {
                        controls(compact: false, isCurrent: isCurrent, playingHere: playingHere)
                        controls(compact: true, isCurrent: isCurrent, playingHere: playingHere)
                    }
                } else {
                    controls(compact: true, isCurrent: isCurrent, playingHere: playingHere)
                }
            }
            .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
    }

    private func controls(compact: Bool, isCurrent: Bool, playingHere: Bool) -> some View {
        HStack(spacing: compact ? 8 : 10) {
            Button { store.moveFlow(-1) } label: { Image(systemName: "chevron.left") }
                .buttonStyle(PillButtonStyle()).disabled(store.flowIndex <= 0 || store.flowSpinning).help("上一张（←）")
            Button { store.spinToRandomAlbum() } label: { Image(systemName: "dice") }
                .buttonStyle(PillButtonStyle()).disabled(store.albums.count < 2 || store.flowSpinning)
                .help("抽一张唱片").accessibilityLabel("抽一张唱片")
            Button {
                if isCurrent { store.togglePlayback() } else { store.playAlbum(album) }
            } label: {
                pill(playingHere ? "暂停" : "播放", playingHere ? "pause.fill" : "play.fill", compact)
            }
            .buttonStyle(PillButtonStyle(prominent: true)).help(playingHere ? "暂停" : "播放")
            if let showTracks {
                Button { withAnimation(.easeInOut(duration: 0.25)) { showTracks.wrappedValue.toggle() } } label: {
                    pill(showTracks.wrappedValue ? "收起曲目" : "曲目", "list.bullet", compact)
                }
                .buttonStyle(PillButtonStyle()).help(showTracks.wrappedValue ? "收起曲目" : "曲目")
            }
            if !store.flowStage {
                Button { store.flowStage = true } label: { pill("全屏", "arrow.up.left.and.arrow.down.right", compact) }
                    .buttonStyle(PillButtonStyle()).help("全屏")
            }
            Button { store.flowStage = false; store.navigate(.album(album.id)) } label: {
                if compact { Image(systemName: "info.circle") } else { Text("查看专辑") }
            }
                .buttonStyle(PillButtonStyle()).help("查看专辑").accessibilityLabel("查看专辑")
            Button { store.flowFlipped.toggle() } label: { Image(systemName: "rotate.3d") }
                .buttonStyle(PillButtonStyle()).disabled(store.flowSpinning)
                .help(store.flowFlipped ? "翻回正面" : "翻到背面").accessibilityLabel(store.flowFlipped ? "翻回正面" : "翻到背面")
            Button { store.moveFlow(1) } label: { Image(systemName: "chevron.right") }
                .buttonStyle(PillButtonStyle()).disabled(store.flowIndex >= store.albums.count - 1 || store.flowSpinning).help("下一张（→）")
        }
    }

    @ViewBuilder private func pill(_ title: String, _ icon: String, _ compact: Bool) -> some View {
        if compact { Image(systemName: icon).accessibilityLabel(title) } else { Label(title, systemImage: icon) }
    }
}

/// Songs of the selected album.
struct FlowTrackList: View {
    @ObservedObject var store: PlayerStore
    let album: Album

    var body: some View {
        VStack(spacing: 1) {
            if let discs = album.discs {
                ForEach(discs, id: \.number) { disc in
                    DiscHeading(number: disc.number, count: disc.tracks.count)
                    ForEach(Array(disc.tracks.enumerated()), id: \.element.id) { number, song in
                        FlowTrackRow(store: store, album: album, song: song, number: song.trackNumber ?? number + 1)
                    }
                }
            } else {
                ForEach(Array(album.tracks.enumerated()), id: \.element.id) { number, song in
                    FlowTrackRow(store: store, album: album, song: song, number: song.trackNumber ?? number + 1)
                }
            }
        }
    }
}

/// "CD 1 · 12 首" above each disc of a multi-disc album.
struct DiscHeading: View {
    let number: Int
    let count: Int
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "opticaldisc").font(.system(size: 11))
            Text("CD \(number)").font(.system(size: 12, weight: .semibold)).tracking(0.8)
            Text("\(count) 首").font(.system(size: 11)).foregroundStyle(.secondary)
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
        }
        .foregroundColor(.white.opacity(0.7))
        .padding(.horizontal, 14)
        .padding(.top, 14).padding(.bottom, 6)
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
        .onDrag { songDragItem(song) }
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
    @Environment(\.plannedWidth) private var plannedWidth
    @State private var showTracks = false
    @Environment(\.accessibilityReduceMotion) var motionOff

    var body: some View {
        let album = albums[min(max(store.flowIndex, 0), albums.count - 1)]
        VStack(spacing: 14) {
            GeometryReader { area in
                CoverFlowStrip(store: store, albums: albums, index: store.flowIndex,
                               playingAlbum: store.currentAlbum?.id, coverWidth: min((min(plannedWidth, 1240) - 44) * 0.3, 230),
                               flipped: store.flowFlipped)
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
        .animation(motionOff ? .easeInOut(duration: 0.15) : .spring(response: 0.7, dampingFraction: 0.82), value: store.flowFlipped)
        .onAppear { store.focusFlowOnCurrent() }
    }
}

/// Full-window cover flow: big covers, the disc, the album's songs on the right and the current lyric line.
struct AlbumFlowStage: View {
    @ObservedObject var store: PlayerStore
    @Environment(\.accessibilityReduceMotion) var motionOff
    /// The covers, caption, buttons and track list come in together, after the stage itself has begun
    /// to rise, so no single row shows up ahead of the rest.
    @State private var arrived = false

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
                        Group {
                        let cover = max(140, min((area.size.width - listWidth) * 0.28, area.size.height * 0.42, 360))
                        HStack(spacing: 0) {
                            VStack(spacing: 18) {
                                Spacer(minLength: 0)
                                CoverFlowStrip(store: store, albums: albums, index: store.flowIndex,
                                               playingAlbum: store.currentAlbum?.id, coverWidth: cover, flipped: store.flowFlipped)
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
                        .compositingGroup()
                        .opacity(arrived ? 1 : 0)
                        .offset(y: arrived || motionOff ? 0 : 26)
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
        .animation(motionOff ? .easeInOut(duration: 0.15) : .spring(response: 0.7, dampingFraction: 0.82), value: store.flowFlipped)
        .onAppear {
            if store.flowIndex >= albums.count { store.flowIndex = 0 }
            withAnimation(motionOff ? .easeOut(duration: 0.2) : .easeOut(duration: 0.5).delay(0.12)) { arrived = true }
        }
    }
}
