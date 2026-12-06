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
