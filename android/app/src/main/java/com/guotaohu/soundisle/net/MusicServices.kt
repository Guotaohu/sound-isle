package com.guotaohu.soundisle.net

import com.guotaohu.soundisle.BuildConfig
import com.guotaohu.soundisle.Prefs
import com.guotaohu.soundisle.core.Lyrics
import com.guotaohu.soundisle.core.TextKeys
import com.guotaohu.soundisle.core.UNKNOWN_ARTIST
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.delay
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import kotlin.math.abs
import kotlin.math.max

/** A release of the Android app on GitHub. */
data class AppRelease(val version: String, val page: String, val apk: String?, val apkSize: Long)

/** An encyclopedia article picked for an album or a singer. */
data class WikiProfile(val title: String, val extract: String, val link: String)

data class WikiResult(val pageId: Long, val title: String)

/** One result of a lyrics search, from LRCLIB or NetEase. */
data class LyricCandidate(
    val title: String,
    val artist: String,
    val album: String?,
    val durationSec: Double?,
    val source: String,
    val synced: Boolean,
    /** Ready lyrics (LRCLIB) or null when they still have to be fetched (NetEase). */
    val lyrics: Lyrics?,
    val neteaseId: Long? = null,
)

/**
 * Online lookups, with the same matching rules as the Mac app (macos/Services.swift):
 * a result counts only when the title matches and the length is close, so a song is rather left
 * without lyrics than given someone else's.
 */
object MusicServices {
    private val AGENT = "SoundIsle-Android/" + BuildConfig.VERSION_NAME + " (https://github.com/Guotaohu/sound-isle)"
    private val musicBrainzGate = Mutex()
    private var lastMusicBrainz = 0L
    @Volatile private var lrclibRetry = 0L

    class Unreachable(message: String) : IOException(message)

    private fun query(vararg pairs: Pair<String, String>): String =
        pairs.joinToString("&") { (k, v) -> k + "=" + URLEncoder.encode(v, "UTF-8") }

    private suspend fun get(address: String, headers: Map<String, String> = emptyMap()): Pair<Int, String> =
        withContext(Dispatchers.IO) {
            val connection = URL(address).openConnection() as HttpURLConnection
            try {
                val fast = Prefs.domesticFirst.value && connection.url.host != "api.github.com"
                connection.connectTimeout = if (fast) 2500 else 12_000
                connection.readTimeout = if (fast) 4000 else 18_000
                connection.setRequestProperty("User-Agent", AGENT)
                headers.forEach { (k, v) -> connection.setRequestProperty(k, v) }
                val status = connection.responseCode
                if (status == 429) {
                    val wait = connection.getHeaderField("Retry-After")?.toLongOrNull() ?: 60
                    if (address.contains("lrclib")) lrclibRetry = System.currentTimeMillis() + max(10, wait) * 1000
                }
                val stream = if (status in 200..299) connection.inputStream else connection.errorStream
                val body = stream?.bufferedReader()?.use { it.readText() } ?: ""
                status to body
            } catch (e: IOException) {
                throw Unreachable(e.message ?: "network")
            } finally {
                connection.disconnect()
            }
        }

    // MARK: LRCLIB

    suspend fun searchLrclib(term: String): List<LyricCandidate> {
        if (System.currentTimeMillis() < lrclibRetry) throw Unreachable("歌词服务暂时限流，请稍后重试。")
        val (status, body) = get("https://lrclib.net/api/search?" + query("q" to term))
        if (status != 200) throw Unreachable("歌词服务暂时不可用。")
        val array = try { JSONArray(body) } catch (_: org.json.JSONException) {
            throw Unreachable("歌词服务返回了无法识别的数据。")
        }
        return (0 until array.length()).mapNotNull { array.optJSONObject(it)?.let(::lrclibCandidate) }
    }

    private fun lrclibCandidate(o: JSONObject): LyricCandidate? {
        val synced = o.optString("syncedLyrics").takeIf { !o.isNull("syncedLyrics") && it.isNotEmpty() }
        val plain = o.optString("plainLyrics").takeIf { !o.isNull("plainLyrics") && it.isNotEmpty() }
        val lyrics = (synced?.let { Lyrics.parse(it, "LRCLIB") }) ?: plain?.let { Lyrics.parse(it, "LRCLIB") } ?: return null
        return LyricCandidate(
            title = o.optString("trackName"), artist = o.optString("artistName"),
            album = o.optString("albumName").takeIf { !o.isNull("albumName") },
            durationSec = if (o.isNull("duration")) null else o.optDouble("duration"),
            source = "LRCLIB", synced = lyrics.synced, lyrics = lyrics,
        )
    }

    private suspend fun exactLrclib(title: String, artist: String, album: String, duration: Double): LyricCandidate? {
        val (status, body) = get("https://lrclib.net/api/get?" + query(
            "track_name" to title, "artist_name" to artist, "album_name" to album,
            "duration" to Math.round(duration).toString(),
        ))
        if (status != 200) return null
        return runCatching { lrclibCandidate(JSONObject(body)) }.getOrNull()
    }

    // MARK: NetEase (no official public API; the addresses its web player uses)

    private val neteaseHeaders = mapOf(
        "Referer" to "https://music.163.com/",
        "User-Agent" to "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36",
    )

    suspend fun searchNetease(term: String): List<LyricCandidate> {
        val (status, body) = get("https://music.163.com/api/search/get/web?" +
            query("s" to term, "type" to "1", "limit" to "20", "offset" to "0"), neteaseHeaders)
        if (status != 200) throw Unreachable("网易云音乐暂时不可用。")
        val songs = runCatching { JSONObject(body).optJSONObject("result")?.optJSONArray("songs") }.getOrNull()
            ?: return emptyList()
        return (0 until songs.length()).mapNotNull { i ->
            val s = songs.optJSONObject(i) ?: return@mapNotNull null
            val artists = s.optJSONArray("artists")
            val artistName = if (artists == null) "" else
                (0 until artists.length()).mapNotNull { artists.optJSONObject(it)?.optString("name")?.takeIf { n -> n.isNotEmpty() } }
                    .joinToString(" / ")
            LyricCandidate(
                title = s.optString("name"), artist = artistName,
                album = s.optJSONObject("album")?.optString("name"),
                durationSec = if (s.has("duration")) s.optLong("duration") / 1000.0 else null,
                source = "网易云音乐", synced = true, lyrics = null, neteaseId = s.optLong("id"),
            )
        }
    }

    suspend fun neteaseLyrics(id: Long): Lyrics? {
        val (status, body) = get("https://music.163.com/api/song/lyric?" +
            query("id" to id.toString(), "lv" to "-1", "kv" to "-1", "tv" to "-1"), neteaseHeaders)
        if (status != 200) throw Unreachable("网易云音乐暂时不可用。")
        val text = runCatching { JSONObject(body).optJSONObject("lrc")?.optString("lyric") }.getOrNull()
        if (text.isNullOrEmpty()) return null
        return Lyrics.parse(text, "网易云音乐")
    }

    /** The lyrics of a candidate the person picked by hand. */
    suspend fun resolve(candidate: LyricCandidate): Lyrics? =
        candidate.lyrics ?: candidate.neteaseId?.let { neteaseLyrics(it) }

    // MARK: Automatic lyrics

    /**
     * Try the preferred provider first. Throw only if neither service is reachable.
     */
    suspend fun autoLyrics(title: String, artist: String, album: String, duration: Double): Lyrics? {
        var reached = false
        val domestic = Prefs.domesticFirst.value
        suspend fun localMatch(): Lyrics? = try {
            neteaseBest(title, artist, duration).also { reached = true }
        } catch (_: Unreachable) { null }
        if (domestic) localMatch()?.let { return it }
        var plainFallback: Lyrics? = null
        try {
            val found = lrclibBest(title, artist, album, duration)
            reached = true
            if (found?.lyrics != null) {
                if (found.lyrics.synced) return found.lyrics.copy(source = "LRCLIB · 自动匹配")
                plainFallback = found.lyrics.copy(source = "LRCLIB · 自动匹配")
            }
        } catch (_: Unreachable) {
        }
        if (!domestic) localMatch()?.let { return it }
        if (!reached) throw Unreachable("暂时无法连接歌词服务。")
        return plainFallback
    }

    private fun fits(candidateTitle: String, candidateArtist: String, length: Double?, title: String, knownArtist: String, duration: Double): Double? {
        if (!TextKeys.sameName(candidateTitle, title)) return null
        if (duration > 0 && length != null && abs(length - duration) > 4) return null
        val artistFits = knownArtist.isNotEmpty() &&
            candidateArtist.split(" / ").any { TextKeys.sameArtist(it, knownArtist) }
        // Another singer's song of the same name counts only when its length is (almost) the same.
        if (!artistFits && (duration <= 0 || length == null || abs(length - duration) > 2)) return null
        var score = if (artistFits) 8.0 else 0.0
        if (duration > 0 && length != null) score += max(0.0, 4 - abs(length - duration))
        return score
    }

    private suspend fun lrclibBest(title: String, artist: String, album: String, duration: Double): LyricCandidate? {
        val knownArtist = if (artist == UNKNOWN_ARTIST) "" else artist
        if (knownArtist.isNotEmpty()) {
            val exact = runCatching { exactLrclib(title, knownArtist, album, duration) }.getOrNull()
            if (exact?.synced == true) return exact
        }
        var reached = false
        var best: Pair<LyricCandidate, Double>? = null
        val first = listOf(title, knownArtist).joinToString(" ").trim()
        val terms = linkedSetOf(first, TextKeys.simplified(first), TextKeys.traditional(first))
        for (term in terms) {
            val found = try { searchLrclib(term) } catch (_: Unreachable) { continue }
            reached = true
            for (item in found) {
                var score = fits(item.title, item.artist, item.durationSec, title, knownArtist, duration) ?: continue
                if (item.synced) score += 10
                if (item.album != null && TextKeys.sameName(item.album, album)) score += 3
                if (best == null || score > best.second) best = item to score
            }
            if ((best?.second ?: 0.0) >= 18) break
        }
        if (!reached) throw Unreachable("暂时无法连接歌词服务。")
        return best?.first
    }

    private suspend fun neteaseBest(title: String, artist: String, duration: Double): Lyrics? {
        val knownArtist = if (artist == UNKNOWN_ARTIST) "" else artist
        val songs = searchNetease(listOf(title, knownArtist).joinToString(" ").trim())
        var best: Pair<LyricCandidate, Double>? = null
        for (song in songs) {
            val score = fits(song.title, song.artist, song.durationSec, title, knownArtist, duration) ?: continue
            if (best == null || score > best.second) best = song to score
        }
        val id = best?.first?.neteaseId ?: return null
        val lyrics = neteaseLyrics(id) ?: return null
        if (!lyrics.synced) return null
        return lyrics.copy(source = "网易云音乐 · 自动匹配")
    }

    private fun stores(han: Boolean): List<String> = when {
        Prefs.domesticFirst.value -> listOf("cn", if (han) "tw" else "us")
        han -> listOf("tw", "cn")
        else -> listOf("us")
    }

    // MARK: Album years

    /**
     * The year an album first came out: NetEase when preferred, then iTunes and MusicBrainz.
     * Null when unsure; throws [Unreachable] only when the network itself failed.
     */
    suspend fun albumYear(album: String, artist: String): Int? {
        val han = TextKeys.hasHan(album + artist)
        var reached = false
        if (Prefs.domesticFirst.value) {
            try {
                val year = neteaseAlbums(album, artist).mapNotNull { item ->
                    val millis = item.optLong("publishTime")
                    if (millis <= 0) null else java.time.Instant.ofEpochMilli(millis)
                        .atZone(java.time.ZoneId.of("Asia/Shanghai")).year.takeIf { it in 1900..java.time.Year.now().value }
                }.minOrNull()
                reached = true
                if (year != null) return year
            } catch (_: Unreachable) {}
        }
        for (country in stores(han)) {
            try {
                val year = iTunesYear(album, artist, country)
                reached = true
                if (year != null) return year
            } catch (_: Unreachable) {
            }
        }
        try {
            val year = musicBrainzYear(album, artist)
            reached = true
            if (year != null) return year
        } catch (_: Unreachable) {
        }
        if (!reached) throw Unreachable("暂时无法联网查询专辑年份。")
        return null
    }

    private suspend fun iTunesYear(album: String, artist: String, country: String): Int? {
        val term = if (artist == UNKNOWN_ARTIST) album else "$artist $album"
        val (status, body) = get("https://itunes.apple.com/search?" +
            query("term" to term, "entity" to "album", "limit" to "25", "country" to country))
        if (status != 200) throw Unreachable("iTunes 暂时不可用。")
        val results = runCatching { JSONObject(body).getJSONArray("results") }.getOrNull() ?: return null
        return (0 until results.length()).mapNotNull { results.optJSONObject(it) }
            .filter { TextKeys.sameName(it.optString("collectionName"), album) && TextKeys.sameArtist(it.optString("artistName"), artist) }
            .mapNotNull { it.optString("releaseDate").take(4).toIntOrNull() }
            .minOrNull()
    }

    private suspend fun musicBrainzYear(album: String, artist: String): Int? {
        // MusicBrainz asks for at most one request a second.
        musicBrainzGate.withLock {
            val wait = 1100 - (System.currentTimeMillis() - lastMusicBrainz)
            if (wait > 0) delay(wait)
            lastMusicBrainz = System.currentTimeMillis()
        }
        fun escaped(value: String) = value.replace("\"", "")
        var q = "releasegroup:\"${escaped(album)}\""
        if (artist != UNKNOWN_ARTIST) q += " AND artist:\"${escaped(artist)}\""
        val (status, body) = get("https://musicbrainz.org/ws/2/release-group/?" + query("query" to q, "fmt" to "json", "limit" to "10"))
        if (status != 200) throw Unreachable("MusicBrainz 暂时不可用。")
        val groups = runCatching { JSONObject(body).getJSONArray("release-groups") }.getOrNull() ?: return null
        return (0 until groups.length()).mapNotNull { groups.optJSONObject(it) }.filter { g ->
            val credits = g.optJSONArray("artist-credit")
            val names = if (credits == null) emptyList() else (0 until credits.length()).mapNotNull { credits.optJSONObject(it)?.optString("name") }
            g.optInt("score") >= 80 && TextKeys.sameName(g.optString("title"), album) &&
                (artist == UNKNOWN_ARTIST || names.any { TextKeys.sameArtist(it, artist) })
        }.mapNotNull { it.optString("first-release-date").take(4).toIntOrNull() }.minOrNull()
    }

    // MARK: Pictures

    /** The bytes of a picture, or null when it can't be had (too big, not found). Throws [Unreachable] offline. */
    private suspend fun download(address: String): ByteArray? = withContext(Dispatchers.IO) {
        val url = try { URL(address) } catch (_: IOException) { return@withContext null }
        if (url.protocol != "https") return@withContext null
        val connection = url.openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = if (Prefs.domesticFirst.value) 2500 else 12_000
            connection.readTimeout = if (Prefs.domesticFirst.value) 6000 else 20_000
            connection.instanceFollowRedirects = true
            connection.setRequestProperty("User-Agent", AGENT)
            if (connection.responseCode !in 200..299) return@withContext null
            if (connection.contentLengthLong > 15_000_000) return@withContext null
            connection.inputStream.use { input ->
                val out = java.io.ByteArrayOutputStream()
                val buffer = ByteArray(16384)
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    if (out.size() + count > 15_000_000) return@withContext null
                    out.write(buffer, 0, count)
                }
                if (out.size() == 0) null else out.toByteArray()
            }
        } catch (e: IOException) {
            throw Unreachable(e.message ?: "network")
        } finally {
            connection.disconnect()
        }
    }

    /**
     * Where to find the cover of an album that has none: iTunes and NetEase in preference order,
     * then MusicBrainz with the Cover Art Archive. Only real matches count: the album name must match,
     * and the singer too when known. Null when unsure; throws [Unreachable] only when nothing could be reached.
     */
    suspend fun albumCover(album: String, artist: String, save: suspend (ByteArray) -> Boolean): Boolean {
        val sources = mutableListOf<suspend () -> String?>()
        for (country in stores(TextKeys.hasHan(album + artist))) {
            sources.add { iTunesCover(album, artist, country) }
        }
        sources.add(if (Prefs.domesticFirst.value) 0 else sources.size) { neteaseCover(album, artist) }
        sources.add { musicBrainzCover(album, artist) }
        return firstPicture(sources, ::download, save)
    }

    private suspend fun iTunesCover(album: String, artist: String, country: String): String? {
        val term = if (artist == UNKNOWN_ARTIST) album else "$artist $album"
        val (status, body) = get("https://itunes.apple.com/search?" +
            query("term" to term, "entity" to "album", "limit" to "25", "country" to country))
        if (status != 200) throw Unreachable("iTunes 暂时不可用。")
        val results = runCatching { JSONObject(body).getJSONArray("results") }.getOrNull() ?: return null
        val item = (0 until results.length()).mapNotNull { results.optJSONObject(it) }.firstOrNull {
            TextKeys.sameName(it.optString("collectionName"), album) && TextKeys.sameArtist(it.optString("artistName"), artist)
        } ?: return null
        val small = item.optString("artworkUrl100").takeIf { it.isNotEmpty() } ?: return null
        return small.replace("100x100bb", "1000x1000bb")
    }

    private suspend fun neteaseAlbums(album: String, artist: String): List<JSONObject> {
        val term = if (artist == UNKNOWN_ARTIST) album else "$album $artist"
        val (status, body) = get("https://music.163.com/api/search/get/web?" +
            query("s" to term, "type" to "10", "limit" to "20", "offset" to "0"), neteaseHeaders)
        if (status != 200) throw Unreachable("网易云音乐暂时不可用。")
        val albums = runCatching { JSONObject(body).optJSONObject("result")?.optJSONArray("albums") }.getOrNull() ?: return emptyList()
        val matches = mutableListOf<JSONObject>()
        for (i in 0 until albums.length()) {
            val a = albums.optJSONObject(i) ?: continue
            val singer = a.optJSONObject("artist")?.optString("name") ?: ""
            if (!TextKeys.sameName(a.optString("name"), album) || !TextKeys.sameArtist(singer, artist)) continue
            matches.add(a)
        }
        return matches
    }

    private suspend fun neteaseCover(album: String, artist: String): String? {
        for (a in neteaseAlbums(album, artist)) {
            val pic = a.optString("picUrl").takeIf { it.startsWith("http") } ?: continue
            return pic.replaceFirst("http://", "https://") + "?param=1000y1000"
        }
        return null
    }

    private suspend fun musicBrainzCover(album: String, artist: String): String? {
        musicBrainzGate.withLock {
            val wait = 1100 - (System.currentTimeMillis() - lastMusicBrainz)
            if (wait > 0) delay(wait)
            lastMusicBrainz = System.currentTimeMillis()
        }
        fun escaped(value: String) = value.replace("\"", "")
        var q = "releasegroup:\"${escaped(album)}\""
        if (artist != UNKNOWN_ARTIST) q += " AND artist:\"${escaped(artist)}\""
        val (status, body) = get("https://musicbrainz.org/ws/2/release-group/?" + query("query" to q, "fmt" to "json", "limit" to "10"))
        if (status != 200) throw Unreachable("MusicBrainz 暂时不可用。")
        val groups = runCatching { JSONObject(body).getJSONArray("release-groups") }.getOrNull() ?: return null
        val group = (0 until groups.length()).mapNotNull { groups.optJSONObject(it) }.firstOrNull { g ->
            val credits = g.optJSONArray("artist-credit")
            val names = if (credits == null) emptyList() else (0 until credits.length()).mapNotNull { credits.optJSONObject(it)?.optString("name") }
            g.optInt("score") >= 80 && TextKeys.sameName(g.optString("title"), album) &&
                (artist == UNKNOWN_ARTIST || names.any { TextKeys.sameArtist(it, artist) })
        } ?: return null
        return "https://coverartarchive.org/release-group/${group.optString("id")}/front-500"
    }

    /**
     * Where to find a photo of a singer or band: Wikipedia and NetEase in preference order.
     * Only pages about musicians whose title is the name count; NetEase only when the name is the same.
     */
    suspend fun artistPhoto(name: String, save: suspend (ByteArray) -> Boolean): Boolean {
        val sources = mutableListOf<suspend () -> String?>()
        for (locale in if (TextKeys.hasHan(name)) listOf("zh", "en") else listOf("en", "zh")) {
            sources.add { wikipediaPhoto(name, locale) }
        }
        sources.add(if (Prefs.domesticFirst.value) 0 else sources.size) { neteasePhoto(name) }
        return firstPicture(sources, ::download, save)
    }

    private suspend fun wikipediaPhoto(name: String, locale: String): String? {
        val (status, body) = get("https://$locale.wikipedia.org/w/api.php?" + query(
            "action" to "query", "format" to "json", "formatversion" to "2",
            "generator" to "search", "gsrsearch" to (name + (if (locale == "zh") " 歌手" else " musician")),
            "gsrlimit" to "5", "gsrnamespace" to "0", "prop" to "pageimages|description",
            "piprop" to "thumbnail", "pithumbsize" to "700",
        ))
        if (status != 200) throw Unreachable("百科服务暂时不可用。")
        val pages = runCatching { JSONObject(body).optJSONObject("query")?.optJSONArray("pages") }.getOrNull() ?: return null
        val music = Regex("歌手|音乐|音樂|乐队|樂隊|乐团|樂團|组合|組合|艺人|藝人|唱作|作曲|说唱|說唱|偶像|演员|演員|singer|musician|band|rapper|songwriter|composer|vocalist|duo|group|producer|actor|actress",
            RegexOption.IGNORE_CASE)
        // Wikipedia titles may be in either script: "孫燕姿" is the page for 孙燕姿.
        fun plain(title: String) = TextKeys.identity(title.replace(Regex("\\s*[（(].*$"), "")).replace(" ", "")
        val wanted = TextKeys.identity(name).replace(" ", "")
        val list = (0 until pages.length()).mapNotNull { pages.optJSONObject(it) }
            .filter { it.optJSONObject("thumbnail") != null }
            .sortedBy { it.optInt("index", 99) }
        fun isMusic(p: JSONObject) = music.containsMatchIn(p.optString("description"))
        val pick = list.firstOrNull { plain(it.optString("title")) == wanted && isMusic(it) }

        return pick?.optJSONObject("thumbnail")?.optString("source")
    }

    suspend fun searchWiki(term: String, locale: String): List<WikiResult> {
        val (status, body) = get("https://$locale.wikipedia.org/w/api.php?" + query(
            "action" to "query", "format" to "json", "formatversion" to "2", "list" to "search", "srsearch" to term, "srlimit" to "10"))
        if (status != 200) throw Unreachable("百科服务暂时不可用。")
        val found = runCatching { JSONObject(body).optJSONObject("query")?.optJSONArray("search") }.getOrNull() ?: return emptyList()
        return (0 until found.length()).mapNotNull {
            val item = found.optJSONObject(it) ?: return@mapNotNull null
            if (item.optLong("pageid") <= 0 || item.optString("title").isBlank()) return@mapNotNull null
            WikiResult(item.optLong("pageid"), item.optString("title"))
        }
    }

    /** The introduction of an article; null when it has none. */
    suspend fun wikiProfile(result: WikiResult, locale: String): WikiProfile? {
        val pairs = mutableListOf("action" to "query", "format" to "json", "formatversion" to "2", "prop" to "extracts", "exintro" to "1",
            "explaintext" to "1", "redirects" to "1", "pageids" to result.pageId.toString())
        if (locale == "zh") pairs += "variant" to "zh-cn"
        val (status, body) = get("https://$locale.wikipedia.org/w/api.php?" + query(*pairs.toTypedArray()))
        if (status != 200) throw Unreachable("百科服务暂时不可用。")
        val page = runCatching { JSONObject(body).getJSONObject("query").getJSONArray("pages").getJSONObject(0) }.getOrNull() ?: return null
        val extract = page.optString("extract").trim().takeIf { it.isNotEmpty() } ?: return null
        return WikiProfile(page.optString("title", result.title), extract, "https://$locale.wikipedia.org/?curid=${result.pageId}")
    }

    private suspend fun neteasePhoto(name: String): String? {
        val (status, body) = get("https://music.163.com/api/search/get/web?" +
            query("s" to name, "type" to "100", "limit" to "10", "offset" to "0"), neteaseHeaders)
        if (status != 200) throw Unreachable("网易云音乐暂时不可用。")
        val artists = runCatching { JSONObject(body).optJSONObject("result")?.optJSONArray("artists") }.getOrNull() ?: return null
        for (i in 0 until artists.length()) {
            val a = artists.optJSONObject(i) ?: continue
            if (TextKeys.comparable(a.optString("name")) != TextKeys.comparable(name)) continue
            val pic = listOf("img1v1Url", "picUrl").map { a.optString(it) }
                .firstOrNull { it.startsWith("http") && !it.contains("5639395138885805") } ?: continue
            return pic.replaceFirst("http://", "https://") + "?param=800y800"
        }
        return null
    }

    // MARK: Updates

    /** The newest published Android release, or null if there is none yet. */
    suspend fun latestAndroidRelease(): AppRelease? {
        val (status, body) = get("https://api.github.com/repos/Guotaohu/sound-isle/releases?per_page=30",
            mapOf("Accept" to "application/vnd.github+json"))
        if (status != 200) throw Unreachable("暂时无法检查更新。")
        val releases = try { JSONArray(body) } catch (_: org.json.JSONException) {
            throw Unreachable("更新服务返回了无法识别的数据。")
        }
        for (i in 0 until releases.length()) {
            val r = releases.optJSONObject(i) ?: continue
            val tag = r.optString("tag_name")
            if (!tag.startsWith("android-v") || r.optBoolean("draft") || r.optBoolean("prerelease")) continue
            val assets = r.optJSONArray("assets")
            val apk = assets?.let { a -> (0 until a.length()).map { a.optJSONObject(it) }.filterNotNull().firstOrNull { it.optString("name").endsWith(".apk") } }
            return AppRelease(tag.removePrefix("android-v"), r.optString("html_url"),
                apk?.optString("browser_download_url"), apk?.optLong("size") ?: 0L)
        }
        return null
    }

    fun isNewer(candidate: String, current: String): Boolean {
        val a = candidate.split(".").map { it.toIntOrNull() ?: 0 }
        val b = current.split(".").map { it.toIntOrNull() ?: 0 }
        for (i in 0 until max(a.size, b.size)) {
            val x = a.getOrElse(i) { 0 }
            val y = b.getOrElse(i) { 0 }
            if (x != y) return x > y
        }
        return false
    }
}
