package com.guotaohu.soundisle.net

import com.guotaohu.soundisle.BuildConfig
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

/** A release of the Android app on GitHub. */
data class AppRelease(val version: String, val page: String, val apk: String?)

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
                connection.connectTimeout = 12_000
                connection.readTimeout = 18_000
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
        val array = JSONArray(body)
        return (0 until array.length()).mapNotNull { lrclibCandidate(array.getJSONObject(it)) }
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
        return (0 until songs.length()).map { i ->
            val s = songs.getJSONObject(i)
            val artists = s.optJSONArray("artists")
            val artistName = if (artists == null) "" else
                (0 until artists.length()).mapNotNull { artists.getJSONObject(it).optString("name").takeIf { n -> n.isNotEmpty() } }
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
     * Lyrics without asking: LRCLIB's exact lookup, then its search under the original and the other script,
     * then NetEase. Returns null when nothing fits; throws [Unreachable] only when no service could be reached.
     */
    suspend fun autoLyrics(title: String, artist: String, album: String, duration: Double): Lyrics? {
        var reached = false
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
        try {
            val found = neteaseBest(title, artist, duration)
            reached = true
            if (found != null) return found
        } catch (_: Unreachable) {
        }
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

    // MARK: Album years

    /**
     * The year an album first came out: iTunes first (good for Chinese pop), then MusicBrainz.
     * Null when unsure; throws [Unreachable] only when the network itself failed.
     */
    suspend fun albumYear(album: String, artist: String): Int? {
        val han = TextKeys.hasHan(album + artist)
        var reached = false
        for (country in if (han) listOf("tw", "cn") else listOf("us")) {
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
        return (0 until results.length()).map { results.getJSONObject(it) }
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
        return (0 until groups.length()).map { groups.getJSONObject(it) }.filter { g ->
            val credits = g.optJSONArray("artist-credit")
            val names = if (credits == null) emptyList() else (0 until credits.length()).map { credits.getJSONObject(it).optString("name") }
            g.optInt("score") >= 80 && TextKeys.sameName(g.optString("title"), album) &&
                (artist == UNKNOWN_ARTIST || names.any { TextKeys.sameArtist(it, artist) })
        }.mapNotNull { it.optString("first-release-date").take(4).toIntOrNull() }.minOrNull()
    }

    // MARK: Updates

    /** The newest published Android release, or null if there is none yet. */
    suspend fun latestAndroidRelease(): AppRelease? {
        val (status, body) = get("https://api.github.com/repos/Guotaohu/sound-isle/releases?per_page=30",
            mapOf("Accept" to "application/vnd.github+json"))
        if (status != 200) throw Unreachable("暂时无法检查更新。")
        val releases = JSONArray(body)
        for (i in 0 until releases.length()) {
            val r = releases.getJSONObject(i)
            val tag = r.optString("tag_name")
            if (!tag.startsWith("android-v") || r.optBoolean("draft") || r.optBoolean("prerelease")) continue
            val assets = r.optJSONArray("assets")
            val apk = assets?.let { a ->
                (0 until a.length()).map { a.getJSONObject(it) }.firstOrNull { it.optString("name").endsWith(".apk") }
                    ?.optString("browser_download_url")
            }
            return AppRelease(tag.removePrefix("android-v"), r.optString("html_url"), apk)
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
