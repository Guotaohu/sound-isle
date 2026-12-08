import Foundation

struct LyricLine: Codable, Hashable {
    let time: Double
    let text: String
}

struct Lyrics: Codable, Equatable {
    var lines: [LyricLine] = []
    var plain: String = ""
    var source: String
    var adjustment: Double = 0

    static func parse(_ raw: String, source: String) -> Lyrics? {
        let cleaned = raw.replacingOccurrences(of: "\u{FEFF}", with: "")
        let timestamps = try! NSRegularExpression(pattern: #"\[(\d{1,4}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#)
        let offsetPattern = try! NSRegularExpression(pattern: #"(?im)^\s*\[offset\s*:\s*([+-]?\d+)\s*\]"#)
        let offset = offsetPattern.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned))
            .flatMap { Range($0.range(at: 1), in: cleaned) }
            .flatMap { Double(cleaned[$0]) }.map { $0 / 1000 } ?? 0
        var entries: [Double: [String]] = [:]
        var plain: [String] = []
        for piece in cleaned.components(separatedBy: .newlines) {
            let range = NSRange(piece.startIndex..., in: piece)
            let matches = timestamps.matches(in: piece, range: range)
            let text = timestamps.stringByReplacingMatches(in: piece, range: range, withTemplate: "")
                .replacingOccurrences(of: #"<\d{1,4}:\d{1,2}(?:[.:]\d{1,3})?>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if matches.isEmpty {
                if !text.isEmpty && text.range(of: #"^\[[a-zA-Z]+\s*:"#, options: .regularExpression) == nil {
                    plain.append(text)
                }
                continue
            }
            for match in matches {
                let value: (Int) -> String = { index in Range(match.range(at: index), in: piece).map { String(piece[$0]) } ?? "" }
                guard let minutes = Double(value(1)), let seconds = Double(value(2)) else { continue }
                let time = max(0, minutes * 60 + seconds + (Double("0." + value(3)) ?? 0) + offset)
                if !text.isEmpty && !(entries[time] ?? []).contains(text) { entries[time, default: []].append(text) }
                if entries[time] == nil { entries[time] = [] }
            }
        }
        let lines = entries.keys.sorted().map { LyricLine(time: $0, text: entries[$0, default: []].joined(separator: "\n")) }
        if lines.contains(where: { !$0.text.isEmpty }) { return Lyrics(lines: lines, source: source) }
        let literal = plain.joined(separator: "\n")
        return literal.isEmpty ? nil : Lyrics(plain: literal, source: source)
    }

    static func read(from url: URL) throws -> Lyrics {
        let data = try Data(contentsOf: url)
        guard data.count <= 4 * 1024 * 1024 else { throw AppProblem("歌词文件过大。") }
        let value = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) ??
            String(data: data, encoding: String.Encoding(rawValue: 0x80000632))
        guard let value, let result = parse(value, source: url.lastPathComponent) else {
            throw AppProblem("这个文件里没有可用的歌词。")
        }
        return result
    }

    func index(at position: Double) -> Int? {
        var lower = 0
        var upper = lines.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if lines[middle].time + adjustment <= position + 0.025 { lower = middle + 1 }
            else { upper = middle }
        }
        return lower == 0 ? nil : lower - 1
    }
}

struct Track: Identifiable, Codable, Hashable {
    var id = UUID()
    var path: String
    var title: String
    var artist: String
    var album: String
    var albumArtist: String
    var duration: Double = 0
    var codec: String = ""
    var trackNumber: Int? = nil
    var disc: Int? = nil
    var year: String? = nil
    var genre: String? = nil
    var sampleRate: Int? = nil
    var bitDepth: Int? = nil
    var channels: Int? = nil
    var bitRate: Int? = nil
    var label: String? = nil
    var artwork: String? = nil
    var added = Date()
    var favorite = false
    var lyrics: Lyrics? = nil
    /// For a song inside a whole-album file (CUE sheet): where it starts and ends in that file, in seconds.
    var start: Double? = nil
    var end: Double? = nil

    var url: URL { URL(fileURLWithPath: path) }
    /// Name of the USB stick or external disk the song is on, if any (/Volumes/<name>/…).
    var volumeName: String? {
        let parts = url.pathComponents
        return parts.count > 2 && parts[1] == "Volumes" ? parts[2] : nil
    }
    var format: String { url.pathExtension.uppercased() }

    /// Grouping keys. Traditional and simplified spellings are the same singer and the same album:
    /// "陳奕迅" and "陈奕迅" end up together.
    var albumID: String { identity(albumArtist) + "\u{1F}" + identity(album) }
    var artistID: String { identity(artist) }
    var searchText: String { folded([title, artist, album, albumArtist, url.lastPathComponent, format].joined(separator: " ")) }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct Album: Identifiable {
    let id: String
    var tracks: [Track]
    var name: String { mostCommon(tracks.map(\.album)) }
    var artist: String { mostCommon(tracks.map(\.albumArtist)) }
    var artwork: String? { tracks.lazy.compactMap(\.artwork).first }
    var year: String? { tracks.lazy.compactMap(\.year).first }
    var seconds: Double { tracks.reduce(0) { $0 + $1.duration } }
}

struct Artist: Identifiable {
    let id: String
    var tracks: [Track]
    var name: String { mostCommon(tracks.map(\.artist)) }
    var artwork: String? { tracks.lazy.compactMap(\.artwork).first }
}

/// The spelling most songs use (when some say "陳奕迅" and others "陈奕迅"); the first one on a tie.
func mostCommon(_ values: [String]) -> String {
    guard let first = values.first else { return "" }
    if values.allSatisfy({ $0 == first }) { return first }
    var counts: [String: Int] = [:]
    for value in values { counts[value, default: 0] += 1 }
    // max(by:) keeps the last of equal elements, so walk in order and only replace on a strictly higher count.
    var best = first
    for value in values where counts[value]! > counts[best]! { best = value }
    return best
}

private let simplifiedCache = NSCache<NSString, NSString>()
private let pinyinCache = NSCache<NSString, NSArray>()

private func hasHan(_ value: String) -> Bool {
    value.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) || (0xF900...0xFAFF).contains($0.value) }
}

/// Traditional Chinese characters turned into simplified ones (cached; most names repeat).
func simplified(_ value: String) -> String {
    guard hasHan(value) else { return value }
    if let known = simplifiedCache.object(forKey: value as NSString) { return known as String }
    let result = value.applyingTransform(StringTransform(rawValue: "Hant-Hans"), reverse: false) ?? value
    simplifiedCache.setObject(result as NSString, forKey: value as NSString)
    return result
}

/// The key two spellings of one name share: case, accents, width and traditional / simplified ignored.
func identity(_ value: String) -> String { folded(simplified(value)) }

/// Pinyin of a name without tones or spaces, and its initials: "陈奕迅" → ("chenyixun", "cyx").
func pinyinOf(_ value: String) -> (full: String, initials: String) {
    guard hasHan(value) else {
        let plain = folded(value).filter { $0.isLetter || $0.isNumber }
        return (plain, "")
    }
    if let known = pinyinCache.object(forKey: value as NSString) as? [String], known.count == 2 { return (known[0], known[1]) }
    let latin = (simplified(value).applyingTransform(.toLatin, reverse: false) ?? value)
        .applyingTransform(.stripDiacritics, reverse: false) ?? value
    let words = folded(latin).split { !$0.isLetter && !$0.isNumber }
    let result = (words.joined(), String(words.compactMap(\.first)))
    pinyinCache.setObject([result.0, result.1] as NSArray, forKey: value as NSString)
    return result
}

/// What search looks at for one song: the names (simplified), and their pinyin in full and as initials.
struct SearchKey {
    let text: String
    let pinyin: String
    let initials: String
    let signature: String

    static func signature(_ track: Track) -> String {
        [track.title, track.artist, track.album, track.albumArtist, track.path].joined(separator: "\u{1F}")
    }

    init(_ track: Track) {
        signature = Self.signature(track)
        text = identity(track.searchText)
        let names = [track.title, track.artist, track.album, track.albumArtist].map(pinyinOf)
        pinyin = names.map(\.full).joined(separator: "|")
        initials = names.map(\.initials).joined(separator: "|")
    }

    /// Chinese in either script, pinyin ("chenyixun", "chen yi xun") or initials ("cyx").
    func matches(_ query: Query) -> Bool {
        if text.contains(query.text) { return true }
        guard query.latin, !query.compact.isEmpty else { return false }
        return pinyin.contains(query.compact) || (query.compact.count >= 2 && initials.contains(query.compact))
    }

    struct Query {
        let text: String
        let compact: String
        let latin: Bool
        init(_ raw: String) {
            text = identity(raw)
            compact = text.filter { !$0.isWhitespace }
            latin = !compact.isEmpty && compact.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0)) }
        }
    }
}

struct AppProblem: LocalizedError, Identifiable {
    let id = UUID()
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func folded(_ value: String) -> String {
    value.trimmingCharacters(in: .whitespacesAndNewlines)
        .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
}

func clock(_ seconds: Double) -> String {
    let value = Int(seconds.isFinite ? min(max(seconds, 0), 86_400_000) : 0)
    return value >= 3600 ? String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60)
        : String(format: "%d:%02d", value / 60, value % 60)
}
