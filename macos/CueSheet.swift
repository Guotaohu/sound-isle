import Foundation

/// A CUE sheet: one big audio file (or one per disc) holding a whole album, with the start time of each song.
///
/// Common on CD rips: "专辑.flac" + "专辑.cue". 声屿 turns each entry into its own song that points into
/// the big file (start / end), so it behaves like any other song — lyrics, favourites, queue — and songs
/// that follow each other in the same file play on without a gap.
struct CueSheet {
    struct Entry {
        var number: Int
        var title: String?
        var performer: String?
        var start: Double        // INDEX 01, seconds
    }
    struct File {
        var name: String
        var entries: [Entry] = []
    }

    var title: String?
    var performer: String?
    var date: String?
    var genre: String?
    var disc: Int?
    var files: [File] = []

    // MARK: Reading

    static func read(_ url: URL) -> CueSheet? {
        guard let data = try? Data(contentsOf: url), data.count < 512 * 1024 else { return nil }
        return parse(decode(data))
    }

    /// CUE files are often not UTF-8: Chinese ones are usually GBK, Taiwanese Big5, Japanese Shift-JIS.
    static func decode(_ data: Data) -> String {
        var bytes = data
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        if let text = String(data: bytes, encoding: .utf8) { return text }
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]),
           let text = String(data: data, encoding: .utf16) { return text }
        let candidates: [CFStringEncodings] = [.GB_18030_2000, .big5, .shiftJIS, .EUC_KR]
        for candidate in candidates {
            let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(candidate.rawValue)))
            if let text = String(data: bytes, encoding: encoding), !text.contains("\u{FFFD}") { return text }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    static func parse(_ text: String) -> CueSheet? {
        var sheet = CueSheet()
        var entry: Entry?

        func closeEntry() {
            if let done = entry, !sheet.files.isEmpty { sheet.files[sheet.files.count - 1].entries.append(done) }
            entry = nil
        }

        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let space = line.firstIndex(of: " ") else { continue }
            let command = line[..<space].uppercased()
            let rest = String(line[line.index(after: space)...]).trimmingCharacters(in: .whitespaces)
            switch command {
            case "FILE":
                closeEntry()
                sheet.files.append(File(name: quoted(rest, dropLastWord: true)))
            case "TRACK":
                closeEntry()
                let parts = rest.split(separator: " ")
                // Only audio tracks; data tracks on enhanced CDs are skipped.
                if let number = parts.first.flatMap({ Int($0) }), parts.count < 2 || parts[1].uppercased() == "AUDIO" {
                    entry = Entry(number: number, start: -1)
                }
            case "TITLE":
                if entry != nil { entry?.title = clean(quoted(rest)) } else { sheet.title = clean(quoted(rest)) }
            case "PERFORMER":
                if entry != nil { entry?.performer = clean(quoted(rest)) } else { sheet.performer = clean(quoted(rest)) }
            case "INDEX":
                let parts = rest.split(separator: " ")
                if parts.count >= 2, Int(parts[0]) == 1, let seconds = time(String(parts[1])) { entry?.start = seconds }
            case "REM":
                let parts = rest.split(separator: " ", maxSplits: 1)
                guard parts.count == 2 else { continue }
                let value = clean(quoted(String(parts[1])))
                switch parts[0].uppercased() {
                case "DATE": sheet.date = value
                case "GENRE": sheet.genre = value
                case "DISCNUMBER": sheet.disc = value.flatMap { Int($0.split(separator: "/").first ?? "") }
                default: break
                }
            default:
                continue
            }
        }
        closeEntry()
        for index in sheet.files.indices {
            sheet.files[index].entries = sheet.files[index].entries.filter { $0.start >= 0 }.sorted { $0.start < $1.start }
        }
        sheet.files = sheet.files.filter { !$0.entries.isEmpty }
        return sheet.files.isEmpty ? nil : sheet
    }

    /// mm:ss:ff, with 75 frames a second.
    private static func time(_ value: String) -> Double? {
        let parts = value.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 3 else { return nil }
        return parts[0] * 60 + parts[1] + parts[2] / 75
    }

    private static func quoted(_ value: String, dropLastWord: Bool = false) -> String {
        if let first = value.firstIndex(of: "\""), let last = value.lastIndex(of: "\""), first < last {
            return String(value[value.index(after: first)..<last])
        }
        // FILE name WAVE  →  name
        if dropLastWord, let space = value.lastIndex(of: " ") { return String(value[..<space]) }
        return value
    }

    private static func clean(_ value: String?) -> String? {
        guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    // MARK: Finding the audio

    /// The audio file a FILE line means. Rips often say "album.wav" while the file was later
    /// compressed to "album.flac" or "album.ape", so the same name with any audio extension also counts.
    static func audio(for name: String, cue: URL, onlyFile: Bool) -> URL? {
        let folder = cue.deletingLastPathComponent()
        let fm = FileManager.default
        let direct = folder.appendingPathComponent(name)
        if fm.fileExists(atPath: direct.path), Media.extensions.contains(direct.pathExtension.lowercased()) { return direct }
        let stem = (name as NSString).deletingPathExtension
        for ext in Media.extensions {
            let candidate = folder.appendingPathComponent(stem).appendingPathExtension(ext)
            if fm.fileExists(atPath: candidate.path) { return candidate }
        }
        let cueStem = cue.deletingPathExtension().lastPathComponent
        for ext in Media.extensions {
            let candidate = folder.appendingPathComponent(cueStem).appendingPathExtension(ext)
            if fm.fileExists(atPath: candidate.path) { return candidate }
        }
        // A single-file sheet next to exactly one long audio file: that is the one.
        if onlyFile {
            let audio = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
                .filter { Media.extensions.contains($0.pathExtension.lowercased()) }
            let big = audio.filter { ((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 60_000_000 }
            if big.count == 1 { return big[0] }
        }
        return nil
    }

    /// "CD2", "Disc 2", "disk2", "第二张" in a name.
    static func discNumber(in name: String) -> Int? {
        let patterns = [#"(?i)(?:cd|disc|disk)[\s._-]*0?(\d{1,2})"#]
        for pattern in patterns {
            if let range = name.range(of: pattern, options: .regularExpression),
               let digits = name[range].range(of: #"\d{1,2}"#, options: .regularExpression) {
                return Int(name[range][digits])
            }
        }
        let chinese = ["一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6]
        if let range = name.range(of: #"第[一二三四五六]张"#, options: .regularExpression),
           let digit = name[range].dropFirst().first.flatMap({ chinese[String($0)] }) {
            return digit
        }
        return nil
    }
}

/// One album side of an import: a CUE sheet, the audio file one of its FILE lines points to, and its songs.
struct CueImport: Sendable {
    let audio: URL
    let album: String?
    let performer: String?
    let date: String?
    let genre: String?
    let disc: Int?
    let songs: [(number: Int, title: String?, performer: String?, start: Double, end: Double?)]

    init(audio: URL, sheet: CueSheet, file: CueSheet.File, disc: Int?) {
        self.audio = audio
        album = sheet.title
        performer = sheet.performer
        date = sheet.date
        genre = sheet.genre
        self.disc = disc
        let entries = file.entries
        songs = entries.indices.map { i in
            (number: entries[i].number, title: entries[i].title, performer: entries[i].performer,
             start: entries[i].start, end: i + 1 < entries.count ? entries[i + 1].start : nil as Double?)
        }
    }

    /// A sheet stored inside the audio file: it describes that file, whatever its FILE line says.
    static func embedded(_ text: String, audio: URL) -> CueImport? {
        guard let sheet = CueSheet.parse(text), let file = sheet.files.first, file.entries.count > 1 else { return nil }
        return CueImport(audio: audio, sheet: sheet, file: file,
                         disc: sheet.disc ?? CueSheet.discNumber(in: audio.deletingPathExtension().lastPathComponent))
    }

    /// Every playable side in these sheets.
    static func plan(_ cues: [URL]) -> [CueImport] {
        var plans: [CueImport] = []
        for cue in cues {
            guard let sheet = CueSheet.read(cue) else { continue }
            let disc = sheet.disc ?? CueSheet.discNumber(in: cue.deletingPathExtension().lastPathComponent)
                ?? CueSheet.discNumber(in: cue.deletingLastPathComponent().lastPathComponent)
            for file in sheet.files {
                guard let audio = CueSheet.audio(for: file.name, cue: cue, onlyFile: sheet.files.count == 1) else { continue }
                let fileDisc = disc ?? (sheet.files.count > 1 ? sheet.files.firstIndex { $0.name == file.name }.map { $0 + 1 } : nil)
                plans.append(CueImport(audio: audio.resolvingSymlinksInPath().standardizedFileURL, sheet: sheet,
                                       file: file, disc: fileDisc))
            }
        }
        return plans
    }

    /// The songs of this side, made from what was read from the audio file itself (format, cover…).
    func tracks(from base: Track) -> [Track] {
        let folder = audio.deletingLastPathComponent()
        let lyricFiles = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "lrc" }
        return songs.map { song in
            var track = base
            track.id = UUID()
            track.title = song.title ?? "第 \(song.number) 首"
            track.artist = song.performer ?? performer ?? base.artist
            track.album = album ?? base.album
            track.albumArtist = performer ?? song.performer ?? base.albumArtist
            track.trackNumber = song.number
            track.disc = disc ?? base.disc
            track.year = date ?? base.year
            track.genre = genre ?? base.genre
            track.start = song.start
            track.end = song.end
            track.duration = max(0, (song.end ?? base.duration) - song.start)
            // Lyrics: an .lrc named after the song, e.g. "03 稳稳的幸福.lrc" or "陈奕迅 - 稳稳的幸福.lrc".
            track.lyrics = nil
            let title = folded(track.title)
            if !title.isEmpty, let file = lyricFiles.first(where: { folded($0.deletingPathExtension().lastPathComponent).contains(title) }) {
                track.lyrics = try? Lyrics.read(from: file)
            }
            return track
        }
    }
}
