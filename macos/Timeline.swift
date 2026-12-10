import AppKit
import SwiftUI

/// Albums along a line of years, read like lines of text: the line runs left to right and wraps onto the
/// next row when the width is full, so the page grows downward and fills the window instead of scrolling
/// sideways. Each year gets a dot on the line and its number above; decades get a quiet heading where
/// they begin. Albums without a year wait at the end.
struct YearTimeline: View {
    @ObservedObject var store: PlayerStore
    @Environment(\.plannedWidth) private var plannedWidth
    private let spacing: CGFloat = 22

    /// One album in its place on the line, with what it starts: a new year, a new decade.
    private struct Stop: Identifiable {
        let album: Album
        let year: Int            // the year, or Int.max for "unknown"
        let startsYear: Bool
        let startsDecade: Bool
        var id: Album.ID { album.id }
        var decade: Int? { year == .max ? nil : year / 10 * 10 }
    }

    /// A fixed column count for the width the page is heading to, as in the album grid, so the rows
    /// don't reflow halfway through the lyrics panel animation. Covers a little larger than the grid's.
    private var count: Int {
        let usable = min(plannedWidth, 1240) - 44
        return max(2, Int((usable + spacing) / (140 + spacing)))
    }

    var body: some View {
        let stops = line()
        let count = count
        // Lazy: only the rows in view are drawn, however many albums there are.
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 60, maximum: 240), spacing: spacing, alignment: .top),
                                 count: count),
                  alignment: .leading, spacing: 34) {
            ForEach(stops.indices, id: \.self) { i in
                let column = i % count
                cell(stops[i],
                     continues: column < count - 1 && i < stops.count - 1,
                     continued: column > 0)
            }
        }
        .padding(.top, 10)
    }

    private func line() -> [Stop] {
        let byYear = Dictionary(grouping: store.albums) { $0.releaseYear ?? .max }
        var stops: [Stop] = []
        for year in byYear.keys.sorted() {
            let albums = byYear[year]!.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            let decade: Int? = year == .max ? nil : year / 10 * 10
            let newDecade = stops.last.map { $0.decade != decade } ?? true
            for (n, album) in albums.enumerated() {
                stops.append(Stop(album: album, year: year, startsYear: n == 0, startsDecade: n == 0 && newDecade))
            }
        }
        return stops
    }

    private func cell(_ stop: Stop, continues: Bool, continued: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Decade heading, only where a new decade begins. Verbatim, so 1990 is never written "1.990".
            Text(verbatim: stop.startsDecade ? (stop.decade.map { "\($0) 年代" } ?? "年份未知") : " ")
                .font(.system(size: 11, weight: .semibold)).tracking(1.2)
                .foregroundStyle(.secondary)
                .frame(height: 16, alignment: .leading)
            Text(verbatim: stop.startsYear ? (stop.year == .max ? "—" : String(stop.year)) : " ")
                .font(.system(size: 28, weight: .light, design: .serif).monospacedDigit())
                .foregroundColor(.white.opacity(0.9))
                .frame(height: 36, alignment: .leading)
            rail(dot: stop.startsYear, continues: continues, continued: continued)
                .padding(.top, 6).padding(.bottom, 14)
            TimelineCover(store: store, album: stop.album)
        }
    }

    /// The line of time under the year: a dot where a year begins; the line reaches across the gap to the
    /// next album in the row, and fades out where the row ends so the wrap reads as a pause, not a cut.
    private func rail(dot: Bool, continues: Bool, continued: Bool) -> some View {
        ZStack(alignment: .leading) {
            Rectangle()
                .fill(LinearGradient(colors: [.white.opacity(continued || dot ? 0.2 : 0.12),
                                              .white.opacity(continues ? 0.2 : 0)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 1)
                .padding(.trailing, continues ? -spacing : 0)
            if dot {
                Circle().fill(Color.white.opacity(0.88)).frame(width: 7, height: 7)
                    .shadow(color: .white.opacity(0.5), radius: 4)
            }
        }
        .frame(height: 9)
    }
}

private struct TimelineCover: View {
    @ObservedObject var store: PlayerStore
    let album: Album
    @State private var hovering = false

    var body: some View {
        let playing = store.currentAlbum?.id == album.id
        Button { store.navigate(.album(album.id)) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Cover(image: store.thumbnail(album.artwork, side: 480), radius: 8)
                    .shadow(color: .black.opacity(hovering ? 0.45 : 0.25), radius: hovering ? 14 : 6, y: hovering ? 8 : 3)
                    .overlay(alignment: .bottomTrailing) {
                        if playing {
                            Image(systemName: store.playing ? "waveform" : "pause.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(6).background(Circle().fill(Color.black.opacity(0.55)))
                                .padding(6)
                        }
                    }
                Text(album.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).padding(.top, 3)
                Text(album.artist).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            .offset(y: hovering ? -3 : 0)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hovering)
        .contextMenu {
            Button("播放专辑") { store.playAlbum(album) }
            Button("下一首播放") { store.playNext(album.tracks.map(\.id)) }
            Button("添加到播放队列") { store.addToQueue(album.tracks.map(\.id)) }
        }
        .help(album.name)
    }
}
