import AppKit
import AVFoundation
import Combine
import ImageIO
import MediaPlayer

enum RepeatMode: Int, CaseIterable {
    case off, queue, track
    var icon: String { self == .track ? "repeat.1" : "repeat" }
    var name: String {
        switch self { case .off: return "关闭循环"; case .queue: return "循环队列"; case .track: return "单曲循环" }
    }
}

enum Shelf: Hashable {
    case home, songs, albums, artists, favorites, album(String), artist(String)

    var label: String {
        switch self {
        case .home: return "首页"; case .songs: return "歌曲"; case .albums, .album: return "专辑"
        case .artists, .artist: return "歌手"; case .favorites: return "我喜欢"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"; case .songs: return "music.note"; case .albums, .album: return "square.stack"
        case .artists, .artist: return "person"; case .favorites: return "heart"
        }
    }
}

@MainActor
final class PlaybackClock: ObservableObject {
    @Published var position: Double = 0
}

@MainActor
final class PlayerStore: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var tracks: [Track] = [] { didSet { updateActiveLine() } }
    @Published private(set) var albums: [Album] = []
    @Published private(set) var artists: [Artist] = []
    @Published private(set) var currentID: UUID? = nil {
        didSet {
            updateActiveLine()
            if currentID != oldValue { DispatchQueue.main.async { [weak self] in self?.findLyricsAutomatically() } }
        }
    }
    @Published private(set) var queue: [UUID] = []
    @Published private(set) var playing = false { didSet { if playing != oldValue { motionChanged() } } }
    @Published private(set) var loadingAudio = false
    /// The playback time lives in its own small object. It changes about seven times a second while
    /// music plays; only the time label, the progress bar and the spinning disc watch it, so the
    /// library, lists and covers are no longer redrawn on every tick.
    let clock = PlaybackClock()
    /// Turning discs: speed up when the music starts, slow down to a stop when it pauses.
    let spin = EasedClock()
    /// Pace of the flowing immersive background: slower while paused.
    let pace = EasedClock(rate: 1)
    /// The album selected in the cover flow is turned over to show its back.
    @Published var flowFlipped = false
    /// The cover flow is spinning to a random album.
    @Published private(set) var flowSpinning = false
    private var spinTask: Task<Void, Never>?
    @Published var albumTimeline = UserDefaults.standard.bool(forKey: "albumTimeline") {
        didSet { UserDefaults.standard.set(albumTimeline, forKey: "albumTimeline") }
    }
    private(set) var position: Double {
        get { clock.position }
        set { clock.position = newValue; updateActiveLine() }
    }
    /// The lyric line being sung. Published only when it actually changes (a few times per minute).
    @Published private(set) var activeLine: Int?
    @Published private(set) var duration: Double = 0
    @Published private(set) var importing: String? = nil
    /// Songs whose file can't be reached right now, usually because their USB stick or disk is unplugged.
    @Published private(set) var offline: Set<UUID> = []
    @Published private(set) var profiles: [String: WikiProfile] = [:]
    /// Artist ID → photo file in the artwork folder ("" means none was found).
    @Published private(set) var artistPhotos: [String: String] = [:]
    @Published var problem: AppProblem?
    /// Short confirmation shown at the top of the window, e.g. "已添加到播放队列".
    @Published private(set) var notice: String?
    private var noticeTask: Task<Void, Never>?
    @Published var shelf: Shelf = .home
    @Published var query: String = "" { didSet { if !query.isEmpty { cancelFlowSpin() } } }
    @Published var immersive: Bool = false {
        didSet { if immersive { cancelFlowSpin(); flowStage = false } }
    }
    /// Full-window cover flow.
    @Published var flowStage = false { didSet { if oldValue && !flowStage { cancelFlowSpin() } } }
    /// Album selected in the cover flow (shared by the inline flow and the full-window stage).
    @Published var flowIndex = 0 { didSet { if flowIndex != oldValue { flowFlipped = false } } }
    @Published var lyricsPanel: Bool = true
    @Published var lyricsDialog: Bool = false
    @Published var queueDialog: Bool = false
    @Published var inspected: Track?
    @Published var volume = UserDefaults.standard.object(forKey: "volume") as? Double ?? 0.8 {
        didSet { audio?.volume = Float(volume); UserDefaults.standard.set(volume, forKey: "volume") }
    }
    @Published var immersiveBar = false
    @Published var coverFlow = UserDefaults.standard.bool(forKey: "coverFlow") {
        didSet { if !coverFlow { cancelFlowSpin() }; UserDefaults.standard.set(coverFlow, forKey: "coverFlow") }
    }
    @Published var repeatMode = RepeatMode.off
    @Published private(set) var shuffling = false

    private var byID: [UUID: Track] = [:]
    private var originalQueue: [UUID] = []
    /// The part of the open audio file that is the current song (all of it, except for album files with a CUE sheet).
    private var segmentStart: Double = 0
    private var segmentEnd: Double?
    /// The file the open player reads, so the next song in the same album file continues without reloading.
    private var audioSource: String?
    private var boundary: Timer?
    private var audio: AVAudioPlayer?
    private var conversion: Conversion?
    private var tempAudio: URL?
    private var operation = UUID()
    private var timer: Timer?
    private var safeToWrite = true
    private let images = NSCache<NSString, NSImage>()
    private var photoQueue: [(id: String, name: String)] = []
    private var photoWorker: Task<Void, Never>?
    /// Albums whose year was looked up online already (found or not), so each is asked about only once.
    private var yearTried = Set(UserDefaults.standard.stringArray(forKey: "albumYearTried") ?? [])
    private var yearWorker: Task<Void, Never>?
    /// Songs whose lyrics were already looked for automatically (found or not), so it happens once per song.
    private var lyricsTried = Set(UserDefaults.standard.stringArray(forKey: "autoLyricsTried2") ?? [])
    private var lyricsLookups = Set<UUID>()
    /// Volume before muting, restored by the next click on the speaker.
    private var volumeBeforeMute: Double?

    var current: Track? { currentID.flatMap { byID[$0] } }
    var currentLyrics: Lyrics? { current?.lyrics }
    private func updateActiveLine() {
        let line = currentLyrics?.index(at: clock.position)
        if line != activeLine { activeLine = line }
    }
    var currentAlbum: Album? { current.flatMap { song in albumIndex[song.albumID].map { albums[$0] } } }
    private var albumIndex: [String: Int] = [:]
    private var artistIndex: [String: Int] = [:]
    private var searchIndex: [UUID: SearchKey] = [:]
    private var saveTask: Task<Void, Never>?
    private var saveGeneration = 0
    private let writer = LibraryWriter()

    override init() {
        super.init()
        images.countLimit = 900
        do {
            try LibraryDisk.prepare()
            tracks = try LibraryDisk.read()
        } catch {
            safeToWrite = false
            problem = AppProblem("音乐库资料无法读取。原始资料保留在应用的支持文件夹内。")
        }
        if let raw = UserDefaults.standard.data(forKey: "wikiProfiles"),
           let known = try? JSONDecoder().decode([String: WikiProfile].self, from: raw) { profiles = known }
        artistPhotos = UserDefaults.standard.dictionary(forKey: "artistPhotos") as? [String: String] ?? [:]
        reindex()
        refreshAvailabilityLater()
        watchDrives()
        repairGarbledNames()
        lookUpMissingYears()
        if Preference.flag(Preference.resumeLastTrack),
           let value = UserDefaults.standard.string(forKey: "currentTrack"), let id = UUID(uuidString: value), byID[id] != nil {
            currentID = id
        } else { currentID = tracks.first?.id }
        duration = current?.duration ?? 0
        setQueue(tracks.map(\.id), first: currentID)
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        installMediaKeys()
        motionChanged()
    }

    func track(_ id: UUID) -> Track? { byID[id] }
    func artwork(for track: Track) -> String? {
        track.artwork ?? albumIndex[track.albumID].flatMap { albums[$0].artwork }
    }

    /// Search over a folded copy of each song's names, prepared once instead of on every keystroke.
    func search(_ raw: String) -> [Track] {
        let query = SearchKey.Query(raw)
        guard !query.text.isEmpty else { return [] }
        return tracks.filter { searchIndex[$0.id]?.matches(query) == true }
    }

    func image(_ name: String?) -> NSImage? {
        guard let name, !name.contains("/") else { return nil }
        if let cached = images.object(forKey: name as NSString) { return cached }
        guard let image = NSImage(contentsOf: LibraryDisk.artwork.appendingPathComponent(name)) else { return nil }
        images.setObject(image, forKey: name as NSString)
        return image
    }

    /// A square copy of a cover at about the size it is drawn, cached. Moving full-size covers
    /// (often 3000 px) in 3D every frame is what made the cover flow stutter. The file is decoded straight
    /// to the small size (ImageIO), so a long list of covers never holds the full-size pictures in memory.
    func thumbnail(_ name: String?, side: Int) -> NSImage? {
        guard let name, !name.contains("/") else { return nil }
        let side = max(64, min(side, 1200))
        let key = "\(name)#\(side)" as NSString
        if let cached = images.object(forKey: key) { return cached }
        let url = LibraryDisk.artwork.appendingPathComponent(name)
        var source: CGImage?
        if let file = CGImageSourceCreateWithURL(url as CFURL, nil) {
            let info = CGImageSourceCopyPropertiesAtIndex(file, 0, nil) as? [CFString: Any]
            let width = (info?[kCGImagePropertyPixelWidth] as? Int) ?? side
            let height = (info?[kCGImagePropertyPixelHeight] as? Int) ?? side
            // Big enough that the shorter edge still covers the square.
            let longest = Int(Double(side) * Double(max(width, height)) / Double(max(1, min(width, height))))
            source = CGImageSourceCreateThumbnailAtIndex(file, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(side, longest),
            ] as CFDictionary)
        }
        let picture: NSImage
        if let source { picture = NSImage(cgImage: source, size: NSSize(width: source.width, height: source.height)) }
        else if let full = image(name) { picture = full }
        else { return nil }
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return picture }
        let size = picture.size
        let scale = max(CGFloat(side) / max(size.width, 1), CGFloat(side) / max(size.height, 1))
        let drawn = NSSize(width: size.width * scale, height: size.height * scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        picture.draw(in: NSRect(x: (CGFloat(side) - drawn.width) / 2, y: (CGFloat(side) - drawn.height) / 2,
                                width: drawn.width, height: drawn.height))
        NSGraphicsContext.restoreGraphicsState()
        let small = NSImage(size: NSSize(width: side, height: side))
        small.addRepresentation(bitmap)
        images.setObject(small, forKey: key)
        return small
    }

    func navigate(_ destination: Shelf) {
        cancelFlowSpin()
        immersive = false
        flowStage = false
        query = ""
        shelf = destination
    }

    private func reindex() {
        let previous = albums
        let selected = flowAlbum?.id
        byID = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Pinyin and simplified spellings are worked out once per song and reused until its names change.
        var keys: [UUID: SearchKey] = [:]
        keys.reserveCapacity(tracks.count)
        for track in tracks {
            if let known = searchIndex[track.id], known.signature == SearchKey.signature(track) { keys[track.id] = known }
            else { keys[track.id] = SearchKey(track) }
        }
        searchIndex = keys
        albums = Dictionary(grouping: tracks, by: \.albumID).map { id, rows in
            Album(id: id, tracks: rows.sorted(by: Self.albumOrder))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        artists = Dictionary(grouping: tracks, by: \.artistID).map { id, rows in
            Artist(id: id, tracks: rows.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending })
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        albumIndex = Dictionary(albums.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Background year lookups rebuild albums without changing their order.
        if flowSpinning && !previous.elementsEqual(albums, by: { $0.id == $1.id }) {
            cancelFlowSpin()
        }
        let restored = PlaybackPlan.selection(previous: flowIndex, matching: selected.flatMap { albumIndex[$0] }, count: albums.count)
        if restored != flowIndex { flowIndex = restored }
        if selected != flowAlbum?.id { flowFlipped = false }
        artistIndex = Dictionary(artists.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// A change that leaves a song in the same place (a favourite, lyrics, a timing offset…): swap the one
    /// song everywhere it appears instead of regrouping and resorting the whole library.
    private func patch(_ song: Track) {
        byID[song.id] = song
        searchIndex[song.id] = SearchKey(song)
        if let a = albumIndex[song.albumID], let t = albums[a].tracks.firstIndex(where: { $0.id == song.id }) {
            albums[a].tracks[t] = song
        }
        if let a = artistIndex[song.artistID], let t = artists[a].tracks.firstIndex(where: { $0.id == song.id }) {
            artists[a].tracks[t] = song
        }
    }

    private static func samePlace(_ a: Track, _ b: Track) -> Bool {
        a.albumID == b.albumID && a.artistID == b.artistID && a.title == b.title && a.album == b.album
            && a.artist == b.artist && a.albumArtist == b.albumArtist && a.disc == b.disc
            && a.trackNumber == b.trackNumber && a.artwork == b.artwork && a.year == b.year
    }

    private static func albumOrder(_ left: Track, _ right: Track) -> Bool {
        if (left.disc ?? 1) != (right.disc ?? 1) { return (left.disc ?? 1) < (right.disc ?? 1) }
        if left.trackNumber != right.trackNumber { return (left.trackNumber ?? .max) < (right.trackNumber ?? .max) }
        return left.title.localizedStandardCompare(right.title) == .orderedAscending
    }

    /// Saving happens a moment later and off the main thread, so a click never waits for the disk;
    /// several quick changes are written once.
    private func save() {
        guard safeToWrite else { problem = AppProblem("音乐库资料暂不可写入。"); return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self, !Task.isCancelled else { return }
            self.saveTask = nil
            self.saveGeneration += 1
            let snapshot = self.tracks, generation = self.saveGeneration
            do { try await self.writer.write(snapshot, generation: generation) }
            catch { self.problem = AppProblem("保存音乐库失败。\n\(error.localizedDescription)") }
        }
    }

    /// Write anything still waiting, right now (when quitting).
    func flushSave() {
        guard safeToWrite else { return }
        saveTask?.cancel()
        saveTask = nil
        saveGeneration += 1
        try? writer.writeNow(tracks, generation: saveGeneration)
    }

    func chooseMusic(folders: Bool = false) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = !folders
        panel.canChooseDirectories = folders
        panel.allowsMultipleSelection = true
        panel.prompt = "导入"
        panel.begin { [weak self] response in
            if response == .OK { self?.importMusic(panel.urls) }
        }
    }

    func importMusic(_ urls: [URL]) {
        guard importing == nil, !urls.isEmpty else { return }
        guard safeToWrite else { problem = AppProblem("请先恢复音乐库资料，再导入新歌曲。"); return }
        importing = "正在读取音乐文件…"
        let known = Set(tracks.map(\.path))
        // Album files already split into songs; a file imported whole before (as one long song) can still be split.
        let split = Set(tracks.filter { $0.start != nil }.map(\.path))
        Task { [weak self] in
            enum Job: Sendable { case file(URL), sheet(CueImport) }
            let jobs: [Job] = await Task.detached(priority: .userInitiated) {
                let plans = CueImport.plan(Media.cueSheets(urls)).filter { !split.contains($0.audio.path) }
                let covered = Set(plans.map(\.audio.path))
                let files = Media.files(urls).filter { !known.contains($0.path) && !covered.contains($0.path) }
                return files.map { Job.file($0) } + plans.map { Job.sheet($0) }
            }.value
            guard let self else { return }
            let files = jobs
            if files.isEmpty {
                importing = nil
                problem = AppProblem("没有找到新的音乐文件。")
                return
            }
            // Several songs at once (tags, covers and audio details are read in parallel), kept in folder order.
            importing = "正在导入 0 / \(files.count)"
            let newTracks: [Track] = await withTaskGroup(of: (Int, [Track]).self) { group in
                var found = [[Track]?](repeating: nil, count: files.count)
                var next = 0, done = 0
                func start() {
                    let index = next
                    next += 1
                    let job = files[index]
                    group.addTask(priority: .userInitiated) {
                        switch job {
                        case let .sheet(plan):
                            return (index, plan.tracks(from: await Media.inspect(plan.audio)))
                        case let .file(url):
                            let song = await Media.inspect(url)
                            // A long file may carry its own CUE sheet inside: split it into songs.
                            if song.duration > 600, let text = Media.embeddedCueSheet(url),
                               let plan = CueImport.embedded(text, audio: url) {
                                return (index, plan.tracks(from: song))
                            }
                            return (index, [song])
                        }
                    }
                }
                for _ in 0..<min(6, files.count) { start() }
                while let (index, track) = await group.next() {
                    found[index] = track
                    done += 1
                    self.importing = "正在导入 \(done) / \(files.count)"
                    if next < files.count { start() }
                }
                return found.compactMap { $0 }.flatMap { $0 }
            }
            // A whole-album file that was imported earlier as one long song is replaced by its songs.
            let splitNow = Set(newTracks.filter { $0.start != nil }.map(\.path))
            if !splitNow.isEmpty {
                let replaced = Set(tracks.filter { $0.start == nil && splitNow.contains($0.path) }.map(\.id))
                if !replaced.isEmpty {
                    tracks.removeAll { replaced.contains($0.id) }
                    queue.removeAll { replaced.contains($0) }
                    originalQueue.removeAll { replaced.contains($0) }
                    if let id = currentID, replaced.contains(id) { releaseAudio(); currentID = nil }
                }
            }
            tracks.append(contentsOf: newTracks)
            reindex()
            for id in newTracks.map(\.id) {
                originalQueue.append(id)
                queue.append(id)
            }
            if currentID == nil { currentID = newTracks.first?.id; duration = current?.duration ?? 0 }
            save()
            refreshAvailability()
            importing = nil
            lookUpMissingYears()
        }
    }

    /// Albums without a year: ask iTunes / MusicBrainz, quietly in the background, a few seconds apart.
    /// The year found is written into the library (not into the music files).
    func lookUpMissingYears() {
        guard yearWorker == nil, Preference.flag(Preference.albumYearsOnline), safeToWrite else { return }
        let wanted = albums.filter { $0.releaseYear == nil && !yearTried.contains($0.id) && $0.name != "未标注专辑" }
            .map { (id: $0.id, name: $0.name, artist: $0.artist) }
        guard !wanted.isEmpty else { return }
        yearWorker = Task { [weak self] in
            for album in wanted {
                guard let self, !Task.isCancelled, Preference.flag(Preference.albumYearsOnline) else { break }
                do {
                    let year = try await MusicServices.shared.albumYear(album: album.name, artist: album.artist)
                    guard !Task.isCancelled, Preference.flag(Preference.albumYearsOnline) else { break }
                    self.yearTried.insert(album.id)
                    UserDefaults.standard.set(Array(self.yearTried), forKey: "albumYearTried")
                    if let year { self.setYear(year, forAlbum: album.id) }
                } catch {
                    break   // offline: try the rest another time
                }
                try? await Task.sleep(nanoseconds: 7_000_000_000)   // iTunes allows about 20 searches a minute
            }
            if !Task.isCancelled { self?.yearWorker = nil }
        }
    }

    private func setYear(_ year: Int, forAlbum id: String) {
        var changed = false
        for index in tracks.indices where tracks[index].albumID == id && tracks[index].year == nil {
            tracks[index].year = String(year)
            changed = true
        }
        guard changed else { return }
        reindex()
        save()
    }

    /// Forget which albums were looked up, and look again.
    /// The song that starts playing (and the one after it) gets its lyrics found and attached by itself.
    /// A wrong match can still be replaced by searching by hand.
    func findLyricsAutomatically() {
        guard Preference.flag(Preference.autoLyrics), safeToWrite, let id = currentID else { return }
        var wanted = [id]
        if let index = queue.firstIndex(of: id), queue.indices.contains(index + 1) { wanted.append(queue[index + 1]) }
        for songID in wanted {
            guard let song = byID[songID], song.lyrics == nil, !lyricsTried.contains(songID.uuidString),
                  !lyricsLookups.contains(songID) else { continue }
            lyricsLookups.insert(songID)
            Task { [weak self] in
                do {
                    let found = try await MusicServices.shared.autoLyrics(title: song.title, artist: song.artist,
                                                                          album: song.album, duration: song.duration)
                    guard let self else { return }
                    self.lyricsLookups.remove(songID)
                    guard Preference.flag(Preference.autoLyrics) else { return }
                    self.lyricsTried.insert(songID.uuidString)
                    UserDefaults.standard.set(Array(self.lyricsTried), forKey: "autoLyricsTried2")
                    // Only if nothing was attached by hand in the meantime.
                    if let found, self.byID[songID]?.lyrics == nil {
                        self.setLyrics(found, for: songID)
                    }
                } catch {
                    self?.lyricsLookups.remove(songID)   // offline: try again next time the song plays
                }
            }
        }
    }

    func toggleMute() {
        if volume > 0 {
            volumeBeforeMute = volume
            volume = 0
        } else {
            volume = max(0.1, volumeBeforeMute ?? 0.6)
            volumeBeforeMute = nil
        }
    }

    func retryAlbumYears() {
        yearWorker?.cancel()
        yearWorker = nil
        yearTried = []
        UserDefaults.standard.removeObject(forKey: "albumYearTried")
        lookUpMissingYears()
    }

    func setLyrics(_ value: Lyrics, for id: UUID) {
        change(id) { $0.lyrics = value }
    }

    func attachLyrics(to id: UUID? = nil) {
        guard let id = id ?? currentID else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = "导入歌词"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do { self?.setLyrics(try Lyrics.read(from: url), for: id) }
            catch { self?.problem = AppProblem(error.localizedDescription) }
        }
    }

    func adjustLyrics(_ delta: Double) {
        guard let id = currentID, var lyrics = currentLyrics, !lyrics.lines.isEmpty else { return }
        lyrics.adjustment = min(60, max(-60, ((lyrics.adjustment + delta) * 10).rounded() / 10))
        setLyrics(lyrics, for: id)
    }

    func resetLyricsAdjustment() {
        guard let id = currentID, var lyrics = currentLyrics else { return }
        lyrics.adjustment = 0
        setLyrics(lyrics, for: id)
    }

    func favorite(_ id: UUID) { change(id) { $0.favorite.toggle() } }

    // MARK: USB sticks and external disks
    //
    // Songs on a removable drive stay in the library when it is unplugged: covers, names and lyrics are
    // kept by the app. They are shown dimmed, skipped by "next", and play again as soon as it is back.

    private func refreshAvailability() {
        offline = Self.missing(tracks)
    }

    /// Same check, but off the main thread (at launch, so the window appears without waiting for the disks).
    private func refreshAvailabilityLater() {
        let songs = tracks.map { ($0.id, $0.path) }
        Task { [weak self] in
            let gone = await Task.detached(priority: .utility) {
                Set(songs.filter { !FileManager.default.fileExists(atPath: $0.1) }.map(\.0))
            }.value
            self?.offline = gone
        }
    }

    private static func missing(_ tracks: [Track]) -> Set<UUID> {
        Set(tracks.filter { !FileManager.default.fileExists(atPath: $0.path) }.map(\.id))
    }

    private func watchDrives() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let volume = note.userInfo?[NSWorkspace.localizedVolumeNameUserInfoKey] as? String
                Task { @MainActor in self?.drivesChanged(volume: volume, mounted: name == NSWorkspace.didMountNotification) }
            }
        }
    }

    private func drivesChanged(volume: String?, mounted: Bool) {
        let before = offline
        refreshAvailability()
        if mounted {
            let back = before.subtracting(offline).count
            if back > 0 { notify("「\(volume ?? "磁盘")」已连接，\(back) 首歌曲可以播放了") }
        } else {
            let gone = offline.subtracting(before).count
            if let song = current, offline.contains(song.id), playing || loadingAudio {
                releaseAudio()
                notify("「\(volume ?? "磁盘")」已移除，播放已停止")
            } else if gone > 0 {
                notify("「\(volume ?? "磁盘")」已移除，\(gone) 首歌曲暂时不能播放")
            }
        }
    }

    // MARK: Play queue

    /// Songs that will play after the current one, in order.
    var upcoming: [Track] {
        let start = currentID.flatMap { queue.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        return start < queue.count ? queue[start...].compactMap { byID[$0] } : []
    }

    private func nextSlot(in list: [UUID]) -> Int {
        currentID.flatMap { list.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
    }

    /// 插播: the songs play right after the current one.
    func playNext(_ ids: [UUID]) {
        let songs = ids.filter { $0 != currentID && byID[$0] != nil }
        guard !songs.isEmpty else { return }
        if currentID == nil { play(songs[0], in: songs.compactMap { byID[$0] }); return }
        queue.removeAll { songs.contains($0) }
        originalQueue.removeAll { songs.contains($0) }
        queue.insert(contentsOf: songs, at: nextSlot(in: queue))
        originalQueue.insert(contentsOf: songs, at: nextSlot(in: originalQueue))
        notify(songs.count == 1 ? "将在下一首播放" : "\(songs.count) 首歌曲将接着播放")
    }

    /// The songs go to the end of the queue.
    func addToQueue(_ ids: [UUID]) {
        let songs = ids.filter { $0 != currentID && byID[$0] != nil }
        guard !songs.isEmpty else { return }
        if currentID == nil { play(songs[0], in: songs.compactMap { byID[$0] }); return }
        queue.removeAll { songs.contains($0) }
        originalQueue.removeAll { songs.contains($0) }
        queue.append(contentsOf: songs)
        originalQueue.append(contentsOf: songs)
        notify(songs.count == 1 ? "已添加到播放队列" : "已添加 \(songs.count) 首歌曲到播放队列")
    }

    func removeFromQueue(_ id: UUID) {
        guard id != currentID else { return }
        queue.removeAll { $0 == id }
        originalQueue.removeAll { $0 == id }
    }

    func clearUpcoming() {
        let keep = PlaybackPlan.history(queue, through: currentID)
        queue = keep
        originalQueue = keep
    }

    /// Drag to reorder the songs after the current one.
    func moveUpcoming(from offsets: IndexSet, to destination: Int) {
        let start = nextSlot(in: queue)
        guard start <= queue.count else { return }
        let tail = Array(queue[start...])
        let moving = offsets.filter { tail.indices.contains($0) }.map { tail[$0] }
        var rest = tail.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        let target = destination - offsets.filter { $0 < destination }.count
        rest.insert(contentsOf: moving, at: max(0, min(target, rest.count)))
        queue.replaceSubrange(start..., with: rest)
        if !shuffling { originalQueue = queue }
    }

    func notify(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    // MARK: Cover flow

    var flowVisible: Bool { flowStage || (!immersive && shelf == .albums && coverFlow && query.isEmpty && !albums.isEmpty) }
    var flowAlbum: Album? { albums.isEmpty ? nil : albums[min(max(flowIndex, 0), albums.count - 1)] }

    /// Ease the discs and the background toward the playing / paused state.
    func motionChanged() {
        let heavy = Preference.flag(Preference.discInertia)
        spin.setRate(playing ? 1 : 0, tau: heavy ? (playing ? 0.45 : 0.7) : 0.001)
        let dim = Preference.flag(Preference.pauseDim)
        pace.setRate(playing || !dim ? 1 : 0.25, tau: 1.2)
    }

    func cancelFlowSpin() {
        guard flowSpinning else { return }
        spinTask?.cancel()
        spinTask = nil
        flowSpinning = false
    }

    func moveFlow(_ step: Int) {
        cancelFlowSpin()
        guard !albums.isEmpty else { return }
        flowIndex = min(max(flowIndex + step, 0), albums.count - 1)
    }

    func playAlbum(_ album: Album, from id: UUID? = nil) {
        cancelFlowSpin()
        guard let first = id ?? album.tracks.first?.id else { return }
        if currentID == first, playing || loadingAudio { return }
        play(first, in: album.tracks)
    }

    /// Spin the cover flow like a record crate: fast at first, slowing down, and stop on a random album, then play it.
    func spinToRandomAlbum() {
        guard albums.count > 1, !flowSpinning else { return }
        let start = min(max(flowIndex, 0), albums.count - 1)
        var target = Int.random(in: 0..<albums.count)
        if target == start { target = (target + 1 + Int.random(in: 0..<(albums.count - 1))) % albums.count }
        let path = PlaybackPlan.path(from: start, to: target)
        let slow = min(path.count, 8)
        let slowDelays = [0.09, 0.11, 0.14, 0.18, 0.23, 0.29, 0.37, 0.48]
        flowFlipped = false
        flowSpinning = true
        spinTask = Task { [weak self] in
            for (n, index) in path.enumerated() {
                let remaining = path.count - n
                let delay = remaining <= slow ? slowDelays[slowDelays.count - remaining] : 0.06
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                self.flowIndex = index
            }
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard let self, !Task.isCancelled else { return }
            self.spinTask = nil
            self.flowSpinning = false
            if let album = self.flowAlbum { self.playAlbum(album) }
        }
    }

    /// Point the cover flow at the album that is playing, if any.
    func focusFlowOnCurrent() {
        if let album = currentAlbum, let index = albums.firstIndex(where: { $0.id == album.id }) { flowIndex = index }
    }

    // MARK: Keyboard

    /// Space play/pause · ←/→ seek 5 s (or move the cover flow) · ⌘←/⌘→ previous/next
    /// ⌘↑/⌘↓ volume · Return plays the album in the cover flow · Esc closes full-window views.
    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.function, .numericPad, .capsLock])
        let plain = flags.isEmpty
        let command = flags == .command
        switch event.keyCode {
        case 49 where plain:
            togglePlayback()
        case 123 where command:
            advance(-1)
        case 124 where command:
            advance(1)
        case 123 where plain:
            if flowVisible { moveFlow(-1) } else if current != nil { seek(position - 5) } else { return false }
        case 124 where plain:
            if flowVisible { moveFlow(1) } else if current != nil { seek(position + 5) } else { return false }
        case 126 where command:
            volume = min(1, volume + 0.06)
        case 125 where command:
            volume = max(0, volume - 0.06)
        case 36 where plain && flowVisible, 76 where plain && flowVisible:
            if let album = flowAlbum { playAlbum(album) }
        case 53 where plain:
            if immersive { immersive = false } else if flowStage { flowStage = false } else { return false }
        default:
            return false
        }
        return true
    }

    /// Songs imported before 2.0.2 may show "????" instead of Chinese names. Read their tags again.
    private func repairGarbledNames() {
        let broken = tracks.filter { $0.start == nil }.filter {
            Media.looksBroken($0.title) || Media.looksBroken($0.artist) || Media.looksBroken($0.album) || Media.looksBroken($0.albumArtist)
        }
        guard !broken.isEmpty, safeToWrite else { return }
        Task { [weak self] in
            for song in broken where FileManager.default.fileExists(atPath: song.path) {
                let tags = await Task.detached(priority: .utility) { await Media.reread(song.url) }.value
                guard let self else { return }
                func good(_ key: String) -> String? { tags[key].flatMap { Media.looksBroken($0) ? nil : $0 } }
                self.change(song.id) { track in
                    let filename = track.url.deletingPathExtension().lastPathComponent
                    if Media.looksBroken(track.title) { track.title = good("title") ?? filename }
                    if Media.looksBroken(track.artist), let artist = good("artist") { track.artist = artist }
                    if Media.looksBroken(track.album), let album = good("album") { track.album = album }
                    if Media.looksBroken(track.albumArtist) {
                        track.albumArtist = good("album_artist") ?? good("albumartist") ?? track.artist
                    }
                }
            }
        }
    }

    private func change(_ id: UUID, _ edit: (inout Track) -> Void) {
        guard let index = tracks.firstIndex(where: { $0.id == id }) else { return }
        let before = tracks[index]
        edit(&tracks[index])
        if Self.samePlace(before, tracks[index]) { patch(tracks[index]) } else { reindex() }
        save()
    }

    func remove(_ id: UUID) {
        guard safeToWrite, let track = byID[id] else { return }
        if currentID == id { releaseAudio(); currentID = nil; duration = 0 }
        tracks.removeAll { $0.id == id }
        originalQueue.removeAll { $0 == id }
        queue.removeAll { $0 == id }
        // Songs from one album file share their cover: keep it while any of them is still in the library.
        if let art = track.artwork, !tracks.contains(where: { $0.artwork == art }) {
            try? FileManager.default.removeItem(at: LibraryDisk.artwork.appendingPathComponent(art))
        }
        reindex()
        save()
    }

    func setProfile(_ profile: WikiProfile, for key: String) {
        profiles[key] = profile
        if let data = try? JSONEncoder().encode(profiles) { UserDefaults.standard.set(data, forKey: "wikiProfiles") }
    }

    func removeProfile(_ key: String) {
        profiles[key] = nil
        if let data = try? JSONEncoder().encode(profiles) { UserDefaults.standard.set(data, forKey: "wikiProfiles") }
    }

    /// The singer's photo if one was found online, otherwise an album cover.
    func artistImage(_ artist: Artist) -> String? {
        if let file = artistPhotos[artist.id], !file.isEmpty { return file }
        return artist.artwork
    }

    /// Looks the singer's photo up online once; the result is kept on disk.
    func wantArtistPhoto(_ artist: Artist) {
        guard Preference.flag(Preference.artistPhotosOnline),
              artistPhotos[artist.id] == nil, artist.name != "未知歌手",
              !photoQueue.contains(where: { $0.id == artist.id }) else { return }
        photoQueue.append((id: artist.id, name: artist.name))
        if photoWorker == nil { photoWorker = Task { [weak self] in await self?.runPhotoQueue() } }
    }

    /// Forget every singer photo found so far (and delete the files) so they are looked up again.
    func resetArtistPhotos() {
        for file in artistPhotos.values where !file.isEmpty && !file.contains("/") {
            try? FileManager.default.removeItem(at: LibraryDisk.artwork.appendingPathComponent(file))
        }
        photoQueue.removeAll()
        artistPhotos = [:]
        UserDefaults.standard.set(artistPhotos, forKey: "artistPhotos")
        notify("已清除歌手照片，打开歌手页面时会重新获取")
    }

    private func runPhotoQueue() async {
        while !photoQueue.isEmpty {
            guard Preference.flag(Preference.artistPhotosOnline) else {
                photoQueue.removeAll()
                break
            }
            let next = photoQueue.removeFirst()
            do {
                if let data = try await MusicServices.shared.artistPhoto(next.name),
                   let bitmap = NSBitmapImageRep(data: data),
                   let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.88]) {
                    let file = "artist-" + UUID().uuidString + ".jpg"
                    try jpeg.write(to: LibraryDisk.artwork.appendingPathComponent(file), options: .atomic)
                    artistPhotos[next.id] = file
                } else {
                    artistPhotos[next.id] = ""
                }
                UserDefaults.standard.set(artistPhotos, forKey: "artistPhotos")
            } catch {
                // Network trouble: leave it unknown so it is tried again next time.
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        photoWorker = nil
    }

    private func setQueue(_ ids: [UUID], first: UUID?) {
        originalQueue = ids
        queue = shuffling ? ([first].compactMap { $0 } + ids.filter { $0 != first }.shuffled()) : ids
    }

    func toggleShuffle() {
        shuffling.toggle()
        setQueue(originalQueue, first: currentID)
    }

    func nextRepeat() {
        repeatMode = RepeatMode(rawValue: (repeatMode.rawValue + 1) % RepeatMode.allCases.count) ?? .off
    }

    func play(_ id: UUID, in songs: [Track]? = nil) {
        cancelFlowSpin()
        guard let track = byID[id] else { return }
        if let songs { setQueue(songs.map(\.id), first: id) }
        if !queue.contains(id) { setQueue([id], first: id) }
        if id == currentID, audio != nil { togglePlayback(); return }
        open(track, at: 0, autoplay: true)
    }

    func togglePlayback() {
        cancelFlowSpin()
        if loadingAudio { releaseAudio(); return }
        if let audio {
            if audio.isPlaying { audio.pause(); playing = false }
            else {
                if position >= duration - 0.05 { audio.currentTime = segmentStart }
                playing = audio.play()
            }
            position = max(0, audio.currentTime - segmentStart)
            scheduleBoundary()
            nowPlaying()
        } else if let track = current ?? tracks.first {
            open(track, at: position, autoplay: true)
        }
    }

    func seek(_ second: Double) {
        let target = max(0, min(duration, second))
        if let audio {
            audio.currentTime = segmentStart + target
            position = target
            scheduleBoundary()
            nowPlaying()
        } else if let track = current { open(track, at: target, autoplay: false) }
    }

    func advance(_ direction: Int, automatically: Bool = false) {
        guard !queue.isEmpty else { return }
        if !automatically { cancelFlowSpin() }
        if direction == -1, position > 3, !automatically { seek(0); return }
        if automatically, repeatMode == .track, let track = current {
            seek(0)
            if let audio { playing = audio.play(); nowPlaying() }
            else { open(track, at: 0, autoplay: true) }
            return
        }
        let index = currentID.flatMap { queue.firstIndex(of: $0) } ?? (direction > 0 ? -1 : queue.count)
        // Step over songs whose drive is unplugged.
        var candidate = index + direction
        var tries = 0
        while tries < queue.count {
            if !queue.indices.contains(candidate) {
                guard repeatMode == .queue else { break }
                candidate = direction > 0 ? 0 : queue.count - 1
            }
            if !offline.contains(queue[candidate]) { break }
            candidate += direction
            tries += 1
        }
        guard tries < queue.count, queue.indices.contains(candidate), let next = byID[queue[candidate]],
              !offline.contains(next.id) else { return }
        open(next, at: 0, autoplay: true)
    }

    private func releaseAudio() {
        operation = UUID()
        conversion?.cancel()
        conversion = nil
        audio?.stop()
        audio = nil
        audioSource = nil
        boundary?.invalidate()
        boundary = nil
        segmentStart = 0
        segmentEnd = nil
        if let tempAudio { try? FileManager.default.removeItem(at: tempAudio) }
        tempAudio = nil
        playing = false
        loadingAudio = false
        position = 0
    }

    private func open(_ track: Track, at start: Double, autoplay: Bool) {
        // Another song from the album file that is already open: move within it instead of reloading.
        // When it is simply the next song, the music runs straight on — no gap, nothing re-decoded.
        if let audio, !loadingAudio, audioSource == track.path {
            currentID = track.id
            UserDefaults.standard.set(track.id.uuidString, forKey: "currentTrack")
            applySegment(track, fileLength: audio.duration)
            let target = segmentStart + min(max(0, start), duration)
            let runningOn = start == 0 && audio.isPlaying && abs(audio.currentTime - target) < 0.35
            if !runningOn { audio.currentTime = target }
            position = max(0, audio.currentTime - segmentStart)
            if autoplay, !audio.isPlaying { playing = audio.play() }
            scheduleBoundary()
            nowPlaying(includeArtwork: true)
            return
        }
        releaseAudio()
        currentID = track.id
        duration = track.duration
        UserDefaults.standard.set(track.id.uuidString, forKey: "currentTrack")
        guard FileManager.default.fileExists(atPath: track.path) else {
            offline.insert(track.id)
            if let volume = track.volumeName {
                problem = AppProblem("「\(track.title)」在外接磁盘「\(volume)」上。\n插上这个 U 盘或硬盘后就能播放，不需要重新导入。")
            } else {
                problem = AppProblem("找不到音乐文件。请把文件移回原位置，或重新导入。")
            }
            return
        }
        // Opening is done off the main thread: for a long album file (hundreds of MB, often on a
        // USB drive) macOS reads through the whole file to index it, which used to freeze the window.
        let request = operation
        loadingAudio = true
        Task { [weak self] in
            let opened: AVAudioPlayer? = await Task.detached(priority: .userInitiated) {
                guard let player = try? AVAudioPlayer(contentsOf: track.url), player.prepareToPlay() else { return nil }
                return player
            }.value
            guard let self, self.operation == request else { return }
            if let opened {
                self.loadingAudio = false
                self.install(opened, for: track, start: start, autoplay: autoplay)
            } else {
                self.convertAndOpen(track, start: start, autoplay: autoplay)
            }
        }
    }

    /// Formats macOS cannot play by itself (APE, WMA, Ogg…): decode to a temporary file first.
    private func convertAndOpen(_ track: Track, start: Double, autoplay: Bool) {
        let job = Conversion()
        conversion = job
        let request = operation
        loadingAudio = true
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try Media.convert(track.url, with: job) }
            }.value
            guard let self, operation == request else {
                if case let .success(file) = result { try? FileManager.default.removeItem(at: file) }
                return
            }
            conversion = nil
            loadingAudio = false
            switch result {
            case let .success(file):
                do {
                    let player = try AVAudioPlayer(contentsOf: file)
                    tempAudio = file
                    install(player, for: track, start: start, autoplay: autoplay)
                } catch {
                    try? FileManager.default.removeItem(at: file)
                    problem = AppProblem("解码后的音乐无法播放。")
                }
            case let .failure(error):
                if !(error is CancellationError) { problem = AppProblem(error.localizedDescription) }
            }
        }
    }

    private func install(_ player: AVAudioPlayer, for track: Track, start: Double, autoplay: Bool) {
        audio = player
        audioSource = track.path
        player.delegate = self
        player.volume = Float(volume)
        applySegment(track, fileLength: player.duration)
        position = min(duration, max(0, start))
        player.currentTime = segmentStart + position
        playing = autoplay && player.play()
        scheduleBoundary()
        nowPlaying(includeArtwork: true)
    }

    /// Which part of the file is this song. An ordinary song is the whole file.
    private func applySegment(_ track: Track, fileLength: Double) {
        segmentStart = min(track.start ?? 0, max(0, fileLength - 0.1))
        segmentEnd = track.end.map { min($0, fileLength) }
        duration = max(0.1, (segmentEnd ?? fileLength) - segmentStart)
    }

    /// A song inside an album file has no "file finished" of its own: wake up exactly where it ends.
    private func scheduleBoundary() {
        boundary?.invalidate()
        boundary = nil
        guard let audio, audio.isPlaying, let end = segmentEnd else { return }
        let remaining = max(0.01, (end - audio.currentTime) / Double(max(audio.rate, 0.25)))
        boundary = Timer.scheduledTimer(withTimeInterval: remaining, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.segmentFinished() }
        }
    }

    private func segmentFinished() {
        guard let audio, audio.isPlaying, let end = segmentEnd else { return }
        if audio.currentTime < end - 0.03 { scheduleBoundary(); return }
        boundary = nil
        let before = currentID
        advance(1, automatically: true)
        // Nothing comes next: stop at the end of this song instead of running into the following one.
        if currentID == before, repeatMode != .track, self.audio === audio {
            audio.pause()
            playing = false
            position = duration
            nowPlaying()
        }
    }

    private func tick() {
        guard let audio, audio.isPlaying else { return }
        position = max(0, audio.currentTime - segmentStart)
        if let end = segmentEnd, audio.currentTime >= end { segmentFinished() }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.audio === player else { return }
            self.playing = false
            self.position = flag ? self.duration : max(0, player.currentTime - self.segmentStart)
            self.nowPlaying()
            if flag { self.advance(1, automatically: true) }
        }
    }

    private func installMediaKeys() {
        let remote = MPRemoteCommandCenter.shared()
        remote.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayback() }; return .success
        }
        remote.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.playing == false { self?.togglePlayback() } }; return .success
        }
        remote.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.playing == true { self?.togglePlayback() } }; return .success
        }
        remote.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.advance(1) }; return .success
        }
        remote.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.advance(-1) }; return .success
        }
        remote.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let value = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in self?.seek(value) }; return .success
        }
    }

    private func nowPlaying(includeArtwork: Bool = false) {
        guard let track = current else { return }
        let center = MPNowPlayingInfoCenter.default()
        var data = includeArtwork ? [:] : center.nowPlayingInfo ?? [:]
        data[MPMediaItemPropertyTitle] = track.title
        data[MPMediaItemPropertyArtist] = track.artist
        data[MPMediaItemPropertyAlbumTitle] = track.album
        data[MPMediaItemPropertyPlaybackDuration] = duration
        data[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        data[MPNowPlayingInfoPropertyPlaybackRate] = playing ? 1.0 : 0.0
        if includeArtwork, let image = image(artwork(for: track)) {
            data[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        center.nowPlayingInfo = data
    }
}

/// Writes the library file one save at a time, and skips a save that is older than one already written.
final class LibraryWriter: @unchecked Sendable {
    private let lock = NSLock()
    private var written = 0
    func write(_ tracks: [Track], generation: Int) async throws {
        try await Task.detached(priority: .utility) {
            try self.writeNow(tracks, generation: generation)
        }.value
    }

    // The final synchronous save must also serialize with any outstanding background writes.
    func writeNow(_ tracks: [Track], generation: Int) throws {
        lock.lock()
        defer { lock.unlock() }
        guard generation > written else { return }
        try LibraryDisk.write(tracks)
        written = generation
    }
}
