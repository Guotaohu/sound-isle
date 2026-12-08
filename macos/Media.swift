import AppKit
import AVFoundation
import CoreServices

enum LibraryDisk {
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Sound Isle", isDirectory: true)
    static let artwork = directory.appendingPathComponent("Artwork", isDirectory: true)
    static let library = directory.appendingPathComponent("Library.json")
    static func prepare() throws {
        try FileManager.default.createDirectory(at: artwork, withIntermediateDirectories: true)
    }
    static func read() throws -> [Track] {
        do { return try JSONDecoder().decode([Track].self, from: Data(contentsOf: library)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return [] }
    }
    static func write(_ records: [Track]) throws {
        try prepare()
        try JSONEncoder().encode(records).write(to: library, options: .atomic)
    }
}

enum Media {
    static let extensions: Set<String> = ["mp3", "flac", "wav", "wave", "m4a", "m4b", "aac", "mp4", "alac", "aiff", "aif", "aifc", "caf", "wma", "asf", "ape", "ogg", "oga", "opus", "webm", "wv"]

    static func files(_ selections: [URL]) -> [URL] {
        let fm = FileManager.default
        var paths = Set<String>()
        var output: [URL] = []
        func insert(_ url: URL) {
            let file = url.resolvingSymlinksInPath().standardizedFileURL
            guard extensions.contains(file.pathExtension.lowercased()),
                  (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  paths.insert(file.path).inserted else { return }
            output.append(file)
        }
        for item in selections {
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: item.path, isDirectory: &isDirectory), isDirectory.boolValue {
                let walker = fm.enumerator(at: item, includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants])
                if let walker { for case let file as URL in walker { insert(file) } }
            } else {
                insert(item)
            }
        }
        return output.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// CUE sheets among the selections: in chosen folders, chosen directly, or next to a chosen audio file.
    static func cueSheets(_ selections: [URL]) -> [URL] {
        let fm = FileManager.default
        var found = Set<String>()
        var output: [URL] = []
        func insert(_ url: URL) {
            let file = url.resolvingSymlinksInPath().standardizedFileURL
            guard file.pathExtension.lowercased() == "cue", fm.fileExists(atPath: file.path),
                  found.insert(file.path).inserted else { return }
            output.append(file)
        }
        for item in selections {
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: item.path, isDirectory: &isDirectory), isDirectory.boolValue {
                let walker = fm.enumerator(at: item, includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants])
                if let walker { for case let file as URL in walker where file.pathExtension.lowercased() == "cue" { insert(file) } }
            } else if item.pathExtension.lowercased() == "cue" {
                insert(item)
            } else if extensions.contains(item.pathExtension.lowercased()) {
                // "专辑.flac" chosen on its own: use "专辑.cue" beside it, if there is one.
                insert(item.deletingPathExtension().appendingPathExtension("cue"))
                insert(item.appendingPathExtension("cue"))
            }
        }
        return output.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// A CUE sheet stored inside the audio file itself (common in FLAC and APE album rips).
    static func embeddedCueSheet(_ url: URL) -> String? {
        guard let tags = probe(url)?.format?.tags else { return nil }
        return tags.first { $0.key.lowercased() == "cuesheet" }?.value
    }

    private struct Probe: Decodable {
        struct Format: Decodable {
            let duration: String?
            let tags: [String: String]?
        }
        struct Stream: Decodable {
            let codecType: String?
            let codecName: String?
            let sampleRate: String?
            let channels: Int?
            let bitsPerSample: Int?
            let bitsPerRawSample: String?
            let bitRate: String?
        }
        let format: Format?
        let streams: [Stream]?
    }

    static func executable(_ name: String) -> URL? {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers").appendingPathComponent(name)
        return FileManager.default.isExecutableFile(atPath: helper.path) ? helper : nil
    }

    private static func run(_ exe: URL, _ args: [String]) -> Data? {
        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = exe
        proc.arguments = args
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return proc.terminationStatus == 0 ? data : nil
        } catch { return nil }
    }

    // MARK: Song text (title, artist, album)

    /// True when a tag was mangled by a wrong text encoding, e.g. "????????" or U+FFFD marks.
    static func looksBroken(_ value: String) -> Bool {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || text.contains("\u{FFFD}") { return true }
        if text.contains("??") { return true }
        let questions = text.filter { $0 == "?" }.count
        return questions >= 2 && questions * 2 >= text.count
    }

    /// Chinese tags saved in GBK but read as Latin-1 look like "Ô­À´ÄãÊ²Ã´". Turn them back into Chinese.
    static func repairMojibake(_ value: String) -> String? {
        let scalars = value.unicodeScalars
        guard scalars.allSatisfy({ $0.value < 0x100 }), scalars.filter({ $0.value >= 0x80 }).count >= 2,
              let bytes = value.data(using: .isoLatin1) else { return nil }
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        guard let decoded = String(data: bytes, encoding: gb18030),
              decoded.range(of: "\\p{Han}", options: .regularExpression) != nil else { return nil }
        return decoded
    }

    /// A usable tag value, or nil when it is empty or broken.
    static func cleanTag(_ value: String?) -> String? {
        guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if let repaired = repairMojibake(text) { return repaired }
        return looksBroken(text) ? nil : text
    }

    /// What Finder shows under "More Info" (Spotlight). Finder decodes many WAV tags correctly.
    static func spotlightTags(_ url: URL) -> [String: String] {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return [:] }
        var tags: [String: String] = [:]
        if let title = MDItemCopyAttribute(item, kMDItemTitle) as? String { tags["title"] = title }
        if let authors = MDItemCopyAttribute(item, kMDItemAuthors) as? [String], let first = authors.first { tags["artist"] = first }
        if let album = MDItemCopyAttribute(item, kMDItemAlbum) as? String { tags["album"] = album }
        return tags
    }

    private static func probe(_ url: URL) -> Probe? {
        executable("ffprobe").flatMap {
            run($0, ["-v", "error", "-protocol_whitelist", "file", "-show_format", "-show_streams", "-of", "json", "-i", url.path])
        }.flatMap { data -> Probe? in
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try? decoder.decode(Probe.self, from: data)
        }
    }

    /// Reads tags from every source and keeps, for each field, the first value that is not garbled:
    /// FFmpeg first, then macOS's own reader, then Spotlight.
    private static func textTags(_ url: URL, metadata: [AVMetadataItem], probed: Probe?) async -> [String: String] {
        var values: [String: String] = [:]
        for (key, value) in probed?.format?.tags ?? [:] {
            if let clean = cleanTag(value) { values[key.lowercased()] = clean }
        }
        for (key, identifier) in [("title", AVMetadataIdentifier.commonIdentifierTitle),
            ("artist", .commonIdentifierArtist), ("album", .commonIdentifierAlbumName)] where values[key] == nil {
            let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first
            if let clean = cleanTag(try? await item?.load(.stringValue)) { values[key] = clean }
        }
        if values["title"] == nil || values["artist"] == nil || values["album"] == nil {
            for (key, value) in spotlightTags(url) where values[key] == nil {
                if let clean = cleanTag(value) { values[key] = clean }
            }
        }
        // Nothing readable anywhere: keep the original text rather than lose it (e.g. a real "Why??").
        for (key, value) in probed?.format?.tags ?? [:] where values[key.lowercased()] == nil {
            let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty && !text.contains("\u{FFFD}") { values[key.lowercased()] = text }
        }
        return values
    }

    /// Re-reads only the song text, used to repair songs imported with garbled names.
    static func reread(_ url: URL) async -> [String: String] {
        let metadata = (try? await AVURLAsset(url: url).load(.commonMetadata)) ?? []
        return await textTags(url, metadata: metadata, probed: probe(url))
    }

    static func inspect(_ url: URL) async -> Track {
        let asset = AVURLAsset(url: url)
        let metadata = (try? await asset.load(.commonMetadata)) ?? []
        func item(_ identifier: AVMetadataIdentifier) -> AVMetadataItem? {
            AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first
        }
        let probed = probe(url)
        let values = await textTags(url, metadata: metadata, probed: probed)
        let filename = url.deletingPathExtension().lastPathComponent
        let parts = filename.components(separatedBy: " - ")
        let poet = values["artist"] ?? (parts.count > 1 ? parts[0] : "未知歌手")
        let title = values["title"] ?? (parts.count > 1 ? parts.dropFirst().joined(separator: " - ") : filename)
        var track = Track(path: url.path, title: title, artist: poet, album: values["album"] ?? "未标注专辑",
            albumArtist: values["album_artist"] ?? values["albumartist"] ?? poet)
        let stream = probed?.streams?.first { $0.codecType == "audio" }
        let nativeDuration = (try? await asset.load(.duration))?.seconds ?? 0
        let duration = probed?.format?.duration.flatMap(Double.init) ?? nativeDuration
        track.duration = duration.isFinite ? max(0, duration) : 0
        track.codec = stream?.codecName ?? url.pathExtension.uppercased()
        track.sampleRate = stream?.sampleRate.flatMap(Int.init)
        track.channels = stream?.channels
        track.bitRate = stream?.bitRate.flatMap(Int.init)
        track.bitDepth = stream?.bitsPerRawSample.flatMap(Int.init) ?? stream?.bitsPerSample
        if track.bitDepth == 0 { track.bitDepth = nil }
        track.year = values["date"] ?? values["year"]
        track.genre = values["genre"]
        track.label = values["label"] ?? values["publisher"] ?? values["organization"]
        track.trackNumber = values["track"]?.split(separator: "/").first.flatMap { Int($0) }
        track.disc = (values["disc"] ?? values["discnumber"])?.split(separator: "/").first.flatMap { Int($0) }

        let folder = url.deletingLastPathComponent()
        let companions = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        if let file = companions.first(where: { $0.pathExtension.lowercased() == "lrc" && folded($0.deletingPathExtension().lastPathComponent) == folded(filename) }) {
            track.lyrics = try? Lyrics.read(from: file)
        } else if let raw = values["lyrics"] ?? values["unsyncedlyrics"] ?? values["syncedlyrics"] {
            track.lyrics = Lyrics.parse(raw, source: "内嵌歌词")
        }
        var image = try? await item(.commonIdentifierArtwork)?.load(.dataValue)
        if image == nil, probed?.streams?.contains(where: { $0.codecType == "video" }) == true, let ffmpeg = executable("ffmpeg") {
            image = run(ffmpeg, ["-v", "error", "-protocol_whitelist", "file,pipe", "-i", url.path,
                "-map", "0:v:0", "-frames:v", "1", "-f", "image2pipe", "-c:v", "mjpeg", "-"])
        }
        if image == nil, let file = folderCover(companions, song: filename) {
            image = try? Data(contentsOf: file)
        }
        if let image, image.count <= 32 * 1024 * 1024, let bitmap = NSBitmapImageRep(data: image),
           let converted = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.87]) {
            let name = track.id.uuidString + ".jpg"
            if (try? converted.write(to: LibraryDisk.artwork.appendingPathComponent(name), options: .atomic)) != nil {
                track.artwork = name
            }
        }
        return track
    }

    /// The front cover among the pictures in a song's folder. "专辑 封面.jpg", "cover.jpg", "folder.jpg"
    /// and "front.jpg" all count; the back, the disc and booklet pages ("封底", "CD", "back") do not.
    static func folderCover(_ files: [URL], song: String) -> URL? {
        let pictures = files.filter { ["jpg", "jpeg", "png", "webp"].contains($0.pathExtension.lowercased()) }
        func score(_ url: URL) -> Int {
            let name = folded(url.deletingPathExtension().lastPathComponent)
            if name == folded(song) { return 100 }
            if ["cover", "folder", "front", "封面", "正面", "albumart", "albumartlarge"].contains(name) { return 90 }
            let back = ["封底", "背面", "back", "inlay", "inside", "booklet", "内页", "tray", "disc", "cd", "碟"]
            if back.contains(where: { name.contains($0) }) { return 0 }
            if ["封面", "cover", "front", "folder", "正面"].contains(where: { name.contains($0) }) { return 80 }
            return pictures.count == 1 ? 50 : 0
        }
        return pictures.map { ($0, score($0)) }.filter { $0.1 > 0 }.max { $0.1 < $1.1 }?.0
    }

    /// One song cut out of a whole-album file (CUE), as its own FLAC with its name, tags and cover — what a
    /// person expects to get when dragging that song somewhere. Lossless, and kept in the cache for next time.
    static func exportSong(_ song: Track) throws -> URL {
        guard let start = song.start else { return song.url }
        guard let ffmpeg = executable("ffmpeg") else { throw AppProblem("需要音频解码组件。") }
        let fm = FileManager.default
        let folder = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sound Isle/Songs", isDirectory: true)
            .appendingPathComponent(song.id.uuidString, isDirectory: true)
        let target = folder.appendingPathComponent(exportName(song))
        if fm.fileExists(atPath: target.path) { return target }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let pending = folder.appendingPathComponent(".pending-" + UUID().uuidString + ".flac")
        var input = ["-nostdin", "-v", "error", "-protocol_whitelist", "file", "-ss", String(format: "%.4f", start)]
        if let end = song.end { input += ["-t", String(format: "%.4f", max(0.1, end - start))] }
        input += ["-i", song.path]
        var tags: [String] = []
        for (key, value) in [("title", song.title), ("artist", song.artist), ("album", song.album),
                             ("album_artist", song.albumArtist), ("track", song.trackNumber.map(String.init) ?? ""),
                             ("disc", song.disc.map(String.init) ?? ""), ("date", song.year ?? ""), ("genre", song.genre ?? "")]
            where !value.isEmpty { tags += ["-metadata", "\(key)=\(value)"] }
        let audio = ["-map", "0:a:0", "-c:a", "flac", "-compression_level", "5"]
        let cover = song.artwork.map { LibraryDisk.artwork.appendingPathComponent($0) }.flatMap { fm.fileExists(atPath: $0.path) ? $0 : nil }
        var attempts: [[String]] = []
        if let cover {
            attempts.append(input + ["-i", cover.path] + audio + ["-map", "1:0", "-c:v", "copy", "-disposition:v", "attached_pic"]
                            + tags + ["-f", "flac", pending.path])
        }
        attempts.append(input + audio + tags + ["-f", "flac", pending.path])
        var lastError: Error = AppProblem("无法导出这首歌。")
        for args in attempts {
            do {
                try Conversion().run(ffmpeg, args: args)
                try? fm.removeItem(at: target)
                try fm.moveItem(at: pending, to: target)
                return target
            } catch {
                try? fm.removeItem(at: pending)
                lastError = error
            }
        }
        throw lastError
    }

    /// "03 稳稳的幸福.flac", safe as a file name.
    static func exportName(_ song: Track) -> String {
        let number = song.trackNumber.map { String(format: "%02d ", $0) } ?? ""
        let title = song.title.replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
        return number + title + ".flac"
    }

    /// Already cut out earlier: the file, if it is still in the cache.
    static func exportedSong(_ song: Track) -> URL? {
        let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sound Isle/Songs/\(song.id.uuidString)/\(exportName(song))")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    static func convert(_ url: URL, with work: Conversion) throws -> URL {
        guard let executable = executable("ffmpeg") else { throw AppProblem("此格式需要音频解码组件。") }
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("sound-isle-" + UUID().uuidString + ".wav")
        let args = ["-nostdin", "-v", "error", "-protocol_whitelist", "file", "-i", url.path, "-map", "0:a:0", "-vn",
                    "-c:a", "pcm_s24le", "-f", "wav", target.path]
        do {
            try work.run(executable, args: args)
            return target
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }
}

final class Conversion: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    private var process: Process?

    func cancel() {
        lock.lock()
        stopped = true
        if let process, process.isRunning { process.terminate() }
        lock.unlock()
    }

    func run(_ executable: URL, args: [String]) throws {
        let task = Process()
        task.executableURL = executable
        task.arguments = args
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try start(task)
        task.waitUntilExit()
        lock.lock()
        process = nil
        let cancelled = stopped
        lock.unlock()
        if cancelled { throw CancellationError() }
        guard task.terminationStatus == 0 else { throw AppProblem("无法解码这首歌曲。") }
    }

    private func start(_ process: Process) throws {
        lock.lock()
        defer { lock.unlock() }
        if stopped { throw CancellationError() }
        try process.run()
        self.process = process
    }
}
