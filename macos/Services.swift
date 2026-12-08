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
    private let session: URLSession = {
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

    /// Finds a photo of a singer or band on Wikipedia. Returns nil when nothing fitting exists;
    /// throws only when the network fails, so the lookup can be retried later.
    func artistPhoto(_ name: String) async throws -> Data? {
        let han = name.range(of: "\\p{Han}", options: .regularExpression) != nil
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
    /// Looks in the iTunes catalogue first (good for Chinese pop), then MusicBrainz. Only names that really
    /// match count: the album title must match and, when known, the artist too. Returns nil when unsure;
    /// throws only when the network itself failed, so the album can be tried again later.
    func albumYear(album: String, artist: String) async throws -> Int? {
        let han = (album + artist).range(of: "\\p{Han}", options: .regularExpression) != nil
        var reached = false
        for country in han ? ["tw", "cn"] : ["us"] {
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
    /// Lyrics for a song without asking: LRCLIB's exact lookup first (title + artist + album + length),
    /// then its search under the original name and under the simplified / traditional spelling.
    /// A result counts only when the title matches and the length is within a few seconds, so a wrong
    /// song is rather left without lyrics than given someone else's. Synced lyrics win over plain text.
    /// Returns nil when nothing fits; throws only when LRCLIB could not be reached.
    func autoLyrics(title: String, artist: String, album: String, duration: Double) async throws -> LyricMatch? {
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
