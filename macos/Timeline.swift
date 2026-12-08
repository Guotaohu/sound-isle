import AppKit
import SwiftUI

/// Albums along a line of years: drag sideways from the nineties to now. Each year carries its covers;
/// decades get a quiet heading. Albums without a year wait at the end.
struct YearTimeline: View {
    @ObservedObject var store: PlayerStore
    private let cover: CGFloat = 118
    private let column: CGFloat = 142

    private struct Year: Identifiable {
        let id: Int          // the year, or Int.max for "unknown"
        let albums: [Album]
        var decade: Int? { id == .max ? nil : id / 10 * 10 }
    }

    var body: some View {
        let years = grouped()
        ScrollView(.horizontal, showsIndicators: false) {
            // Lazy: only the years in view are drawn, however many albums there are.
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(years.indices, id: \.self) { i in
                    let year = years[i]
                    let newDecade = i == 0 || years[i - 1].decade != year.decade
                    yearColumn(year, newDecade: newDecade)
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 12)
        }
        .padding(.top, 6)
    }

    private func grouped() -> [Year] {
        let byYear = Dictionary(grouping: store.albums) { $0.releaseYear ?? .max }
        return byYear.keys.sorted().map { key in
            Year(id: key, albums: byYear[key]!.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
        }
    }

    private func yearColumn(_ year: Year, newDecade: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Decade heading, only where a new decade begins.
            Text(newDecade ? (year.decade.map { "\($0) 年代" } ?? "年份未知") : " ")
                .font(.system(size: 12, weight: .semibold)).tracking(1)
                .foregroundStyle(.secondary)
                .frame(height: 18, alignment: .leading)
            Text(year.id == .max ? "—" : String(year.id))
                .font(.system(size: 30, weight: .light, design: .serif).monospacedDigit())
                .foregroundColor(.white.opacity(0.9))
                .padding(.top, 2)
            // The line of time, with a dot for this year.
            ZStack(alignment: .leading) {
                Rectangle().fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.08)],
                                                startPoint: .leading, endPoint: .trailing))
                    .frame(height: 1)
                Circle().fill(Color.white.opacity(0.85)).frame(width: 7, height: 7)
                    .shadow(color: .white.opacity(0.5), radius: 4)
                    .offset(x: 1)
            }
            .frame(width: column, height: 12)
            .padding(.vertical, 10)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(year.albums) { album in TimelineCover(store: store, album: album, size: cover) }
            }
        }
        .frame(width: column, alignment: .leading)
    }
}

private struct TimelineCover: View {
    @ObservedObject var store: PlayerStore
    let album: Album
    let size: CGFloat
    @State private var hovering = false

    var body: some View {
        let playing = store.currentAlbum?.id == album.id
        Button { store.navigate(.album(album.id)) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Cover(image: store.thumbnail(album.artwork, side: Int(size * 2)), radius: 7)
                    .frame(width: size)
                    .shadow(color: .black.opacity(hovering ? 0.45 : 0.25), radius: hovering ? 14 : 6, y: hovering ? 8 : 3)
                    .overlay(alignment: .bottomTrailing) {
                        if playing {
                            Image(systemName: store.playing ? "waveform" : "pause.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(6).background(Circle().fill(Color.black.opacity(0.55)))
                                .padding(6)
                        }
                    }
                Text(album.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(album.artist).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: size, alignment: .leading)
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
