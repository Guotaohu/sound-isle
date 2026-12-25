package com.guotaohu.soundisle.library

import com.guotaohu.soundisle.core.SearchKey
import com.guotaohu.soundisle.core.TextKeys
import org.json.JSONObject

/**
 * One song. For a song inside a whole-album file (CUE sheet), [startMs] / [endMs] say where it sits in that file.
 * [id] stays the same across rescans, so favourites and found lyrics stay with the song.
 */
data class Track(
    val id: String,
    val uri: String,
    val fileName: String,
    val title: String,
    val artist: String,
    val album: String,
    val albumArtist: String,
    val durationMs: Long,
    val trackNumber: Int? = null,
    val disc: Int? = null,
    val year: String? = null,
    val genre: String? = null,
    val format: String = "",
    val sampleRate: Int? = null,
    val bitRate: Int? = null,
    val artwork: String? = null,
    val lrcUri: String? = null,
    val startMs: Long? = null,
    val endMs: Long? = null,
    val added: Long = System.currentTimeMillis(),
    val codec: String = "",
    val channels: Int? = null,
    val bits: Int? = null,
    val label: String? = null,
) {
    /** Formats Android's own decoders can't open; they are decoded first. */
    val needsDecoding: Boolean get() = codec == "alac" || format in setOf("APE", "WMA", "ASF", "WV", "AIFF", "AIF", "AIFC", "CAF")

    /** Traditional and simplified spellings are the same singer and the same album. */
    val albumId: String by lazy { TextKeys.identity(albumArtist) + "\u001F" + TextKeys.identity(album) }
    val artistId: String by lazy { TextKeys.identity(artist) }
    val searchKey: SearchKey by lazy { SearchKey(listOf(title, artist, album, albumArtist), "$fileName $format") }
    val titleSort: String by lazy { TextKeys.sortKey(title) }
    val isCuePart: Boolean get() = startMs != null

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id); put("uri", uri); put("file", fileName); put("title", title); put("artist", artist)
        put("album", album); put("albumArtist", albumArtist); put("duration", durationMs)
        trackNumber?.let { put("track", it) }; disc?.let { put("disc", it) }; year?.let { put("year", it) }
        genre?.let { put("genre", it) }; put("format", format); sampleRate?.let { put("rate", it) }
        bitRate?.let { put("bitRate", it) }; artwork?.let { put("art", it) }; lrcUri?.let { put("lrc", it) }
        startMs?.let { put("start", it) }; endMs?.let { put("end", it) }; put("added", added); put("codec", codec)
        channels?.let { put("channels", it) }; bits?.let { put("bits", it) }; label?.let { put("label", it) }
    }

    companion object {
        fun fromJson(o: JSONObject): Track = Track(
            id = o.getString("id"), uri = o.getString("uri"), fileName = o.optString("file"),
            title = o.getString("title"), artist = o.getString("artist"), album = o.getString("album"),
            albumArtist = o.getString("albumArtist"), durationMs = o.optLong("duration"),
            trackNumber = o.optIntOrNull("track"), disc = o.optIntOrNull("disc"), year = o.optStringOrNull("year"),
            genre = o.optStringOrNull("genre"), format = o.optString("format"), sampleRate = o.optIntOrNull("rate"),
            bitRate = o.optIntOrNull("bitRate"), artwork = o.optStringOrNull("art"), lrcUri = o.optStringOrNull("lrc"),
            startMs = if (o.has("start")) o.getLong("start") else null,
            endMs = if (o.has("end")) o.getLong("end") else null,
            added = o.optLong("added", System.currentTimeMillis()),
            codec = o.optString("codec"), channels = o.optIntOrNull("channels"), bits = o.optIntOrNull("bits"), label = o.optStringOrNull("label"),
        )
    }
}

fun JSONObject.optIntOrNull(key: String): Int? = if (has(key)) optInt(key) else null
fun JSONObject.optStringOrNull(key: String): String? = if (has(key)) optString(key).takeIf { it.isNotEmpty() } else null

/** The spelling most songs use; the first one on a tie. */
fun mostCommon(values: List<String>): String {
    val first = values.firstOrNull() ?: return ""
    if (values.all { it == first }) return first
    val counts = values.groupingBy { it }.eachCount()
    var best = first
    for (value in values) if (counts.getValue(value) > counts.getValue(best)) best = value
    return best
}

class Album(val id: String, val tracks: List<Track>, onlineYear: Int?) {
    val name: String = mostCommon(tracks.map { it.album })
    val artist: String = mostCommon(tracks.map { it.albumArtist })
    val artwork: String? = tracks.firstNotNullOfOrNull { it.artwork }
    /** The year from the files; otherwise the one found online. */
    val year: Int? = tracks.firstNotNullOfOrNull { yearOf(it.year) } ?: onlineYear
    val durationMs: Long = tracks.sumOf { it.durationMs }
    val sortKey: String = TextKeys.sortKey(name)
    val searchKey = SearchKey(listOf(name, artist), "")

    companion object {
        private val yearPattern = Regex("""(1[89]\d\d|20\d\d)""")
        fun yearOf(value: String?): Int? = value?.let { yearPattern.find(it)?.value?.toIntOrNull() }
    }
}

class Artist(val id: String, val tracks: List<Track>, photo: String? = null) {
    val name: String = mostCommon(tracks.map { it.artist })
    /** A photo of the singer found online; otherwise one of their covers. */
    val artwork: String? = photo ?: tracks.firstNotNullOfOrNull { it.artwork }
    val hasPhoto: Boolean = photo != null
    val albumCount: Int = tracks.map { it.albumId }.distinct().size
    val sortKey: String = TextKeys.sortKey(name)
    val searchKey = SearchKey(listOf(name), "")
}

/** Songs of an album in play order: disc, then track number, then name. */
fun List<Track>.inAlbumOrder(): List<Track> =
    sortedWith(compareBy<Track>({ it.disc ?: 1 }, { it.trackNumber ?: Int.MAX_VALUE }, { it.startMs ?: 0 }, { it.titleSort }))
