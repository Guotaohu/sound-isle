import Foundation

struct LyricMatch: Decodable, Identifiable {
    let id: Int
    let trackName: String
    let artistName: String
    let albumName: String?
    let duration: Double?
    let syncedLyrics: String?
    let plainLyrics: String?

    var lyrics: Lyrics? {
        Lyrics.parse(syncedLyrics ?? "", source: "LRCLIB") ??
            Lyrics.parse(plainLyrics ?? "", source: "LRCLIB")
    }
}

struct WikiResult: Decodable, Identifiable {
    let pageid: Int
    let title: String
    var id: Int { pageid }
}

struct WikiProfile: Codable {
    let title: String
    let extract: String
    let link: URL
}

actor MusicServices {
    static let shared = MusicServices()
    private var lyricCache: [String: [LyricMatch]] = [:]
    private var lyricRetry = Date.distantPast
    static var defaultDomestic: Bool {
        ["Asia/Shanghai", "Asia/Urumqi", "Asia/Chongqing", "PRC"].contains(TimeZone.current.identifier)
    }
    static var domesticFirst: Bool {
        UserDefaults.standard.object(forKey: "domesticFirst") as? Bool ?? defaultDomestic
    }

    private var session: URLSession { Self.domesticFirst ? fastSession : standardSession }
    private let fastSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 7
        return URLSession(configuration: config)
    }()
    private let standardSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 14
        config.timeoutIntervalForResource = 22
        return URLSession(configuration: config)
    }()

    func searchLyrics(_ term: String) async throws -> [LyricMatch] {
        let cacheKey = folded(term)
        if let cached = lyricCache[cacheKey] { return cached }
        guard Date() >= lyricRetry else { throw AppProblem("歌词服务暂时限流，请稍后重试。") }
        var components = URLComponents(string: "https://lrclib.net/api/search")!
        components.queryItems = [URLQueryItem(name: "q", value: term)]
        var request = URLRequest(url: components.url!)
        request.setValue("SoundIsle/2.0 (https://github.com/Guotaohu/sound-isle)", forHTTPHeaderField: "User-Agent")
        let (body, response) = try await session.data(for: request)
        guard let status = response as? HTTPURLResponse else { throw AppProblem("无法连接歌词服务。") }
        if status.statusCode == 429 {
            lyricRetry = Date().addingTimeInterval(max(10, Double(status.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60))
        }
        guard status.statusCode == 200 else { throw AppProblem("歌词服务暂时不可用。") }
        let matches = try JSONDecoder().decode([LyricMatch].self, from: body)
            .filter { $0.syncedLyrics?.isEmpty == false || $0.plainLyrics?.isEmpty == false }
        if lyricCache.count >= 40 { lyricCache.removeAll(keepingCapacity: true) }
        lyricCache[cacheKey] = matches
        return matches
    }

    private func wikipedia(_ locale: String, _ query: [URLQueryItem]) async throws -> Data {
        let language = locale == "en" ? "en" : "zh"
        var components = URLComponents(string: "https://\(language).wikipedia.org/w/api.php")!
        components.queryItems = [URLQueryItem(name: "action", value: "query"), URLQueryItem(name: "format", value: "json"),
                                 URLQueryItem(name: "formatversion", value: "2")] + query
        var request = URLRequest(url: components.url!)
        request.setValue("SoundIsle/2.0 (https://github.com/Guotaohu/sound-isle)", forHTTPHeaderField: "User-Agent")
        let (body, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw AppProblem("百科服务暂时不可用。") }
        return body
    }

    /// Finds a photo of a singer or band on NetEase or Wikipedia. Returns nil when nothing fitting exists;
    /// throws only when the network fails, so the lookup can be retried later.
    func artistPhoto(_ name: String) async throws -> Data? {
        let han = name.range(of: "\\p{Han}", options: .regularExpression) != nil
        if Self.domesticFirst, let photo = try? await neteasePhoto(name) { return photo }
        var failures = 0
        for locale in han ? ["zh", "en"] : ["en", "zh"] {
            do {
                guard let address = try await artistPhotoAddress(name, locale: locale) else { continue }
                var request = URLRequest(url: address)
                request.setValue("SoundIsle/2.0 (https://github.com/Guotaohu/sound-isle)", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await session.data(for: request)
                if (response as? HTTPURLResponse)?.statusCode == 200, data.count < 15_000_000 { return data }
            } catch { failures += 1 }
        }
        if failures == 2 { throw AppProblem("百科服务暂时不可用。") }
        return nil
    }

    private func artistPhotoAddress(_ name: String, locale: String) async throws -> URL? {
        struct Response: Decodable {
            struct Query: Decodable { let pages: [Page]? }
            struct Page: Decodable {
                struct Thumbnail: Decodable { let source: String }
                let title: String
                let index: Int?
                let description: String?
                let thumbnail: Thumbnail?
            }
            let query: Query?
        }
        let data = try await wikipedia(locale, [
            URLQueryItem(name: "generator", value: "search"),
            URLQueryItem(name: "gsrsearch", value: name + (locale == "zh" ? " 歌手" : " musician")),
            URLQueryItem(name: "gsrlimit", value: "5"),
            URLQueryItem(name: "gsrnamespace", value: "0"),
            URLQueryItem(name: "prop", value: "pageimages|description"),
            URLQueryItem(name: "piprop", value: "thumbnail"),
            URLQueryItem(name: "pithumbsize", value: "700"),
        ])
        let music = #"歌手|音乐|音樂|乐队|樂隊|乐团|樂團|组合|組合|艺人|藝人|唱作|作曲|说唱|說唱|偶像|演员|演員|singer|musician|band|rapper|songwriter|composer|vocalist|duo|group|producer|actor|actress"#
        func isMusic(_ page: Response.Page) -> Bool {
            (page.description ?? "").range(of: music, options: [.regularExpression, .caseInsensitive]) != nil
        }
        func plainTitle(_ title: String) -> String {
            folded(title.replacingOccurrences(of: #"\s*[（(].*$"#, with: "", options: .regularExpression)).replacingOccurrences(of: " ", with: "")
        }
        let wanted = folded(name).replacingOccurrences(of: " ", with: "")
        let pages = (try JSONDecoder().decode(Response.self, from: data).query?.pages ?? [])
            .filter { $0.thumbnail != nil }
            .sorted { ($0.index ?? 99) < ($1.index ?? 99) }
        let pick = pages.first { plainTitle($0.title) == wanted && isMusic($0) }
            ?? pages.first { isMusic($0) && plainTitle($0.title).hasPrefix(String(wanted.prefix(2))) }
        return pick.flatMap { URL(string: $0.thumbnail!.source) }
    }

    func searchWiki(_ term: String, locale: String) async throws -> [WikiResult] {
        struct Response: Decodable {
            struct Query: Decodable { let search: [WikiResult] }
            let query: Query
        }
        let data = try await wikipedia(locale, [
            URLQueryItem(name: "list", value: "search"),
            URLQueryItem(name: "srsearch", value: term),
            URLQueryItem(name: "srnamespace", value: "0"),
            URLQueryItem(name: "srlimit", value: "10"),
        ])
        return try JSONDecoder().decode(Response.self, from: data).query.search
    }

    func wikiProfile(_ result: WikiResult, locale: String) async throws -> WikiProfile {
        struct Response: Decodable {
            struct Query: Decodable {
                struct Page: Decodable { let title: String; let extract: String? }
                let pages: [Page]
            }
            let query: Query
        }
        let language = locale == "en" ? "en" : "zh"
        let data = try await wikipedia(language, [
            URLQueryItem(name: "pageids", value: String(result.pageid)),
            URLQueryItem(name: "prop", value: "extracts"),
            URLQueryItem(name: "exintro", value: "1"),
            URLQueryItem(name: "explaintext", value: "1"),
            URLQueryItem(name: "exchars", value: "750"),
        ])
        guard let page = try JSONDecoder().decode(Response.self, from: data).query.pages.first,
              let extract = page.extract, !extract.isEmpty else { throw AppProblem("这个条目没有可用简介。") }
        let link = URL(string: "https://\(language).wikipedia.org/?curid=\(result.pageid)")!
        return WikiProfile(title: page.title, extract: extract, link: link)
    }
}

// MARK: - Album years

extension MusicServices {
    /// The year an album first came out, for albums whose files carry no year.
    /// Checks NetEase when preferred, then iTunes and MusicBrainz. Only names that really
    /// match count: the album title must match and, when known, the artist too. Returns nil when unsure;
    /// throws only when the network itself failed, so the album can be tried again later.
    func albumYear(album: String, artist: String) async throws -> Int? {
        let han = (album + artist).range(of: "\\p{Han}", options: .regularExpression) != nil
        var reached = false
        let domestic = Self.domesticFirst
        if domestic {
            do {
                let year = try await neteaseYear(album: album, artist: artist)
                reached = true
                if let year { return year }
            } catch {}
        }
        let countries = domestic ? ["cn", han ? "tw" : "us"] : (han ? ["tw", "cn"] : ["us"])
        for country in countries {
            do {
                let year = try await iTunesYear(album: album, artist: artist, country: country)
                reached = true
                if let year { return year }
            } catch {}
        }
        do {
            let year = try await musicBrainzYear(album: album, artist: artist)
            reached = true
            if let year { return year }
        } catch {}
        if !reached { throw AppProblem("暂时无法联网查询专辑年份。") }
        return nil
    }

    /// Folded for comparison, with traditional characters turned into simplified ones,
    /// and edition notes dropped: "逆光 (Deluxe Edition)" and "逆光 - EP" both become "逆光".
    static func comparable(_ value: String) -> String {
        var text = value.applyingTransform(StringTransform(rawValue: "Hant-Hans"), reverse: false) ?? value
        for pattern in [#"\s*[\(\[（【].*?[\)\]）】]"#, #"\s+-\s+(EP|Single)$"#] {
            text = text.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return folded(text)
    }

    static func sameName(_ found: String, _ wanted: String) -> Bool {
        let a = comparable(found), b = comparable(wanted)
        return !a.isEmpty && !b.isEmpty && a == b
    }

    static func sameArtist(_ found: String, _ wanted: String) -> Bool {
        let a = comparable(found), b = comparable(wanted)
        if b.isEmpty || wanted == "未知歌手" { return true }
        return a == b || (a.count >= 2 && b.count >= 2 && (a.contains(b) || b.contains(a)))
    }

    private func iTunesYear(album: String, artist: String, country: String) async throws -> Int? {
        struct Response: Decodable {
            struct Item: Decodable { let collectionName: String?; let artistName: String?; let releaseDate: String? }
            let results: [Item]
        }
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        let term = artist == "未知歌手" ? album : "\(artist) \(album)"
        components.queryItems = [URLQueryItem(name: "term", value: term), URLQueryItem(name: "entity", value: "album"),
                                 URLQueryItem(name: "limit", value: "25"), URLQueryItem(name: "country", value: country)]
        let (body, response) = try await session.data(from: components.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw AppProblem("iTunes 暂时不可用。") }
        let items = (try? JSONDecoder().decode(Response.self, from: body).results) ?? []
        let years = items.filter {
            Self.sameName($0.collectionName ?? "", album) && Self.sameArtist($0.artistName ?? "", artist)
        }.compactMap { $0.releaseDate.flatMap { Int($0.prefix(4)) } }
        return years.min()
    }

    private func musicBrainzYear(album: String, artist: String) async throws -> Int? {
        struct Response: Decodable {
            struct Group: Decodable {
                struct Credit: Decodable { let name: String? }
                let title: String
                let score: Int?
                let firstReleaseDate: String?
                let artistCredit: [Credit]?
                enum CodingKeys: String, CodingKey {
                    case title, score
                    case firstReleaseDate = "first-release-date"
                    case artistCredit = "artist-credit"
                }
            }
            let releaseGroups: [Group]?
            enum CodingKeys: String, CodingKey { case releaseGroups = "release-groups" }
        }
        func escaped(_ value: String) -> String { value.replacingOccurrences(of: "\"", with: "") }
        var query = "releasegroup:\"\(escaped(album))\""
        if artist != "未知歌手" { query += " AND artist:\"\(escaped(artist))\"" }
        var components = URLComponents(string: "https://musicbrainz.org/ws/2/release-group/")!
        components.queryItems = [URLQueryItem(name: "query", value: query), URLQueryItem(name: "fmt", value: "json"),
                                 URLQueryItem(name: "limit", value: "10")]
        var request = URLRequest(url: components.url!)
        request.setValue("SoundIsle/2.0 (https://github.com/Guotaohu/sound-isle)", forHTTPHeaderField: "User-Agent")
        let (body, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw AppProblem("MusicBrainz 暂时不可用。") }
        let groups = (try? JSONDecoder().decode(Response.self, from: body).releaseGroups) ?? []
        let years = groups.filter { group in
            (group.score ?? 0) >= 80 && Self.sameName(group.title, album) &&
                (group.artistCredit ?? []).contains { Self.sameArtist($0.name ?? "", artist) || artist == "未知歌手" }
        }.compactMap { $0.firstReleaseDate.flatMap { Int($0.prefix(4)) } }
        return years.min()
    }
}

// MARK: - Automatic lyrics

extension MusicServices {
    /// Try the preferred provider first. LRCLIB uses exact and alternate spelling searches.
    /// A result counts only when the title matches and the length is within a few seconds, so a wrong
    /// song is rather left without lyrics than given someone else's. Synced lyrics win over plain text.
    /// Returns nil when nothing fits; throws only when both services are unreachable.
    func autoLyrics(title: String, artist: String, album: String, duration: Double) async throws -> Lyrics? {
        var reached = false
        let domestic = Self.domesticFirst
        func localMatch() async -> Lyrics? {
            do {
                let found = try await neteaseLyrics(title: title, artist: artist, duration: duration)
                reached = true
                return found
            } catch { return nil }
        }
        if domestic, let found = await localMatch() { return found }
        var plainFallback: Lyrics?
        do {
            if let found = try await lrclibLyrics(title: title, artist: artist, album: album, duration: duration) {
                reached = true
                if found.syncedLyrics?.isEmpty == false, var lyrics = found.lyrics {
                    lyrics.source = "LRCLIB · 自动匹配"
                    return lyrics
                }
                plainFallback = found.lyrics.map { var l = $0; l.source = "LRCLIB · 自动匹配"; return l }
            } else { reached = true }
        } catch {}
        if !domestic, let found = await localMatch() { return found }
        if !reached { throw AppProblem("暂时无法连接歌词服务。") }
        return plainFallback
    }

    private func lrclibLyrics(title: String, artist: String, album: String, duration: Double) async throws -> LyricMatch? {
        let knownArtist = artist == "未知歌手" ? "" : artist
        if !knownArtist.isEmpty, let exact = try? await exactLyrics(title: title, artist: knownArtist, album: album, duration: duration),
           exact.syncedLyrics?.isEmpty == false {
            return exact
        }
        var reached = false
        var best: (match: LyricMatch, score: Double)?
        var terms = [[title, knownArtist].joined(separator: " ")]
        for transform in ["Hant-Hans", "Hans-Hant"] {
            if let other = terms[0].applyingTransform(StringTransform(rawValue: transform), reverse: false), !terms.contains(other) {
                terms.append(other)
            }
        }
        for term in terms {
            guard let found = try? await searchLyrics(term.trimmingCharacters(in: .whitespaces)) else { continue }
            reached = true
            for item in found {
                guard Self.sameName(item.trackName, title) else { continue }
                if duration > 0, let length = item.duration, abs(length - duration) > 4 { continue }
                // Another singer's song of the same name counts only when its length is (almost) the same.
                let artistFits = !knownArtist.isEmpty && Self.sameArtist(item.artistName, knownArtist)
                if !artistFits {
                    guard duration > 0, let length = item.duration, abs(length - duration) <= 2 else { continue }
                }
                var score = item.syncedLyrics?.isEmpty == false ? 10.0 : 0
                if artistFits { score += 8 }
                if let name = item.albumName, Self.sameName(name, album) { score += 3 }
                if duration > 0, let length = item.duration { score += max(0, 4 - abs(length - duration)) }
                if best == nil || score > best!.score { best = (item, score) }
            }
            if let best, best.score >= 18 { break }   // synced, same artist: good enough, no need to search more
        }
        if !reached { throw AppProblem("暂时无法连接歌词服务。") }
        return best?.match
    }

    private func exactLyrics(title: String, artist: String, album: String, duration: Double) async throws -> LyricMatch? {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        components.queryItems = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist),
                                 URLQueryItem(name: "album_name", value: album),
                                 URLQueryItem(name: "duration", value: String(Int(duration.rounded())))]
        var request = URLRequest(url: components.url!)
        request.setValue("SoundIsle/2.0 (https://github.com/Guotaohu/sound-isle)", forHTTPHeaderField: "User-Agent")
        let (body, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(LyricMatch.self, from: body)
    }
}

// MARK: - NetEase Cloud Music

/// One song found on NetEase Cloud Music.
struct NeteaseSong: Decodable, Identifiable {
    struct Named: Decodable { let name: String? }
    let id: Int
    let name: String
    let artists: [Named]?
    let album: Named?
    let duration: Int?          // milliseconds

    var artistName: String { (artists ?? []).compactMap(\.name).joined(separator: " / ") }
    var seconds: Double? { duration.map { Double($0) / 1000 } }
}

extension MusicServices {
    /// NetEase has no official public API; these are the same addresses its web player uses.
    /// If NetEase changes them, this source simply finds nothing and LRCLIB still works.
    private func netease(_ path: String, _ query: [URLQueryItem]) async throws -> Data {
        var components = URLComponents(string: "https://music.163.com" + path)!
        components.queryItems = query
        var request = URLRequest(url: components.url!)
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
                         forHTTPHeaderField: "User-Agent")
        let (body, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw AppProblem("网易云音乐暂时不可用。") }
        return body
    }

    private struct MusicResult: Decodable {
        struct Item: Decodable {
            let name: String?
            let artist: ArtistName?
            let publishTime: Int64?
            let img1v1Url: String?
            let picUrl: String?
        }
        struct ArtistName: Decodable { let name: String? }
        struct Search: Decodable { let artists: [Item]?; let albums: [Item]? }
        let result: Search?
    }

    private func musicSearch(_ term: String, type: String) async throws -> MusicResult.Search? {
        let body = try await netease("/api/search/get/web", [
            URLQueryItem(name: "s", value: term), URLQueryItem(name: "type", value: type),
            URLQueryItem(name: "limit", value: "20"), URLQueryItem(name: "offset", value: "0")
        ])
        return try JSONDecoder().decode(MusicResult.self, from: body).result
    }

    private func neteaseYear(album: String, artist: String) async throws -> Int? {
        let term = artist == "未知歌手" ? album : album + " " + artist
        let results = try await musicSearch(term, type: "10")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let current = calendar.component(.year, from: Date())
        return (results?.albums ?? []).compactMap { item -> Int? in
            guard Self.sameName(item.name ?? "", album), Self.sameArtist(item.artist?.name ?? "", artist),
                  let time = item.publishTime, time > 0 else { return nil }
            let year = calendar.component(.year, from: Date(timeIntervalSince1970: Double(time) / 1000))
            return (1900...current).contains(year) ? year : nil
        }.min()
    }

    private func neteasePhoto(_ name: String) async throws -> Data? {
        let results = try await musicSearch(name, type: "100")
        for item in results?.artists ?? [] where Self.sameName(item.name ?? "", name) {
            for raw in [item.img1v1Url, item.picUrl].compactMap({ $0 }) {
                guard !raw.contains("5639395138885805"), var url = URLComponents(string: raw),
                      url.host?.lowercased().hasSuffix(".music.126.net") == true else { continue }
                url.scheme = "https"
                url.queryItems = [URLQueryItem(name: "param", value: "800y800")]
                guard let address = url.url else { continue }
                let (data, response) = try await session.data(from: address)
                if (response as? HTTPURLResponse)?.statusCode == 200,
                   response.mimeType?.hasPrefix("image/") == true, !data.isEmpty, data.count < 15_000_000 { return data }
            }
        }
        return nil
    }

    func neteaseSearch(_ term: String) async throws -> [NeteaseSong] {
        struct Response: Decodable {
            struct Result: Decodable { let songs: [NeteaseSong]? }
            let result: Result?
        }
        let body = try await netease("/api/search/get/web", [
            URLQueryItem(name: "s", value: term), URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "20"), URLQueryItem(name: "offset", value: "0"),
        ])
        return (try? JSONDecoder().decode(Response.self, from: body).result?.songs) ?? []
    }

    /// The lyrics of one NetEase song, or nil when it has none (instrumental, or not collected).
    func neteaseLyrics(id: Int) async throws -> Lyrics? {
        struct Response: Decodable {
            struct Text: Decodable { let lyric: String? }
            let lrc: Text?
        }
        let body = try await netease("/api/song/lyric", [
            URLQueryItem(name: "id", value: String(id)), URLQueryItem(name: "lv", value: "-1"),
            URLQueryItem(name: "kv", value: "-1"), URLQueryItem(name: "tv", value: "-1"),
        ])
        guard let text = try? JSONDecoder().decode(Response.self, from: body).lrc?.lyric, !text.isEmpty else { return nil }
        return Lyrics.parse(text, source: "网易云音乐")
    }

    /// Same rules as for LRCLIB: the title must match, the length must be close, and another singer's
    /// song of the same name counts only when its length is (almost) the same.
    func neteaseLyrics(title: String, artist: String, duration: Double) async throws -> Lyrics? {
        let knownArtist = artist == "未知歌手" ? "" : artist
        let songs = try await neteaseSearch([title, knownArtist].joined(separator: " ").trimmingCharacters(in: .whitespaces))
        var best: (song: NeteaseSong, score: Double)?
        for song in songs {
            guard Self.sameName(song.name, title) else { continue }
            if duration > 0, let length = song.seconds, abs(length - duration) > 4 { continue }
            let artistFits = !knownArtist.isEmpty && song.artists?.contains(where: { Self.sameArtist($0.name ?? "", knownArtist) }) == true
            if !artistFits {
                guard duration > 0, let length = song.seconds, abs(length - duration) <= 2 else { continue }
            }
            var score = artistFits ? 8.0 : 0
            if duration > 0, let length = song.seconds { score += max(0, 4 - abs(length - duration)) }
            if best == nil || score > best!.score { best = (song, score) }
        }
        guard let best, var lyrics = try await neteaseLyrics(id: best.song.id) else { return nil }
        guard !lyrics.lines.isEmpty else { return nil }     // only synced lyrics from here
        lyrics.source = "网易云音乐 · 自动匹配"
        return lyrics
    }
}
