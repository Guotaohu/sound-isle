package com.guotaohu.soundisle.library

import com.guotaohu.soundisle.core.readBounded
import android.content.Context
import android.net.Uri
import androidx.media3.common.MediaItem
import androidx.media3.common.Metadata
import androidx.media3.exoplayer.MetadataRetriever
import androidx.media3.extractor.metadata.id3.BinaryFrame
import androidx.media3.extractor.metadata.id3.TextInformationFrame
import androidx.media3.extractor.metadata.vorbis.VorbisComment
import com.guotaohu.soundisle.Prefs
import com.guotaohu.soundisle.core.CueSheet
import com.guotaohu.soundisle.core.Lyrics
import com.guotaohu.soundisle.net.MusicServices
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * Where a song's lyrics come from, in order: lyrics found or picked earlier (kept in the app),
 * an .lrc file next to the song, lyrics inside the file, and — when allowed — a search online.
 */
object LyricsStore {
    private lateinit var dir: File
    private lateinit var app: Context

    fun init(context: Context) {
        app = context.applicationContext
        dir = File(app.filesDir, "lyrics").apply { mkdirs() }
    }

    private fun file(id: String) = File(dir, "$id.json")
    private fun missFile(id: String) = File(dir, "$id.none")

    /** What is on hand without the network. */
    suspend fun local(track: Track): Lyrics? = withContext(Dispatchers.IO) {
        saved(track.id)?.let { return@withContext it }
        track.lrcUri?.let { lrc ->
            runCatching {
                app.contentResolver.openInputStream(Uri.parse(lrc))?.use { stream ->
                    val bytes = stream.readBounded(4 * 1024 * 1024) ?: return@use null
                    Lyrics.parse(CueSheet.decode(bytes), Uri.parse(lrc).lastPathSegment
                        ?.substringAfterLast('/') ?: "LRC")
                }
            }.getOrNull()?.let { return@withContext it }
        }
        if (!track.isCuePart) {
            // MP3 files name the language too: "lyrics-chi".
            Codecs.probe(app, Uri.parse(track.uri))?.tags?.entries
                ?.firstOrNull { Regex("^(un)?(synced)?lyrics.*").matches(it.key) && it.value.isNotBlank() }
                ?.let { found -> Lyrics.parse(found.value, "内嵌歌词")?.let { return@withContext it } }
            embedded(track)?.let { return@withContext it }
        }
        null
    }

    /** Online, for songs without lyrics; remembers misses for a week so it doesn't ask on every play. */
    suspend fun online(track: Track, retry: Boolean = false): Lyrics? {
        if (!Prefs.autoLyrics.value) return null
        val miss = missFile(track.id)
        if (!retry && miss.exists() && System.currentTimeMillis() - miss.lastModified() < TimeUnit.DAYS.toMillis(7)) return null
        val found = try {
            MusicServices.autoLyrics(track.title, track.artist, track.album, track.durationMs / 1000.0)
        } catch (_: MusicServices.Unreachable) {
            return null
        }
        if (!Prefs.autoLyrics.value) return null
        return withContext(Dispatchers.IO) {
            synchronized(this@LyricsStore) {
                if (!retry) saved(track.id)?.let { return@synchronized it }
                if (found != null) keep(track.id, found) else runCatching { miss.writeText("") }
                found
            }
        }
    }

    fun saved(id: String): Lyrics? = runCatching {
        val f = file(id)
        if (!f.exists()) return null
        val o = JSONObject(f.readText())
        Lyrics.parse(o.getString("lrc"), o.optString("source", "LRC"))?.copy(source = o.optString("source", "LRC"))
    }.getOrNull()

    @Synchronized fun keep(id: String, lyrics: Lyrics) {
        runCatching {
            file(id).writeText(JSONObject().put("source", lyrics.source).put("lrc", lyrics.toLrc()).toString())
            missFile(id).delete()
        }
    }

    /** How much later (or, below zero, earlier) a song's lyrics are shown, in seconds. */
    fun offset(id: String): Double = runCatching { File(dir, "$id.offset").takeIf { it.exists() }?.readText()?.toDouble() }.getOrNull() ?: 0.0

    fun setOffset(id: String, value: Double) {
        val f = File(dir, "$id.offset")
        runCatching { if (value == 0.0) f.delete() else f.writeText(value.toString()) }
    }

    /** A lyrics file picked by hand. */
    fun read(uri: Uri): Lyrics? = runCatching {
        app.contentResolver.openInputStream(uri)?.use { stream ->
            stream.readBounded(4 * 1024 * 1024)?.let { Lyrics.parse(CueSheet.decode(it), "导入的歌词") }
        }
    }.getOrNull()

    /** Forget lyrics kept for this song (so the .lrc or a new search is used again). */
    fun forget(id: String) {
        file(id).delete()
        missFile(id).delete()
        setOffset(id, 0.0)
    }

    /** LYRICS / UNSYNCEDLYRICS in FLAC and Ogg, USLT in MP3, ©lyr in M4A. */
    private fun embedded(track: Track): Lyrics? = runCatching {
        val groups = MetadataRetriever.retrieveMetadata(app, MediaItem.fromUri(track.uri)).get(8, TimeUnit.SECONDS)
        for (g in 0 until groups.length) {
            val group = groups[g]
            for (f in 0 until group.length) {
                val metadata: Metadata = group.getFormat(f).metadata ?: continue
                for (i in 0 until metadata.length()) {
                    val text = when (val entry = metadata[i]) {
                        is VorbisComment -> entry.value.takeIf { entry.key.uppercase() in setOf("LYRICS", "UNSYNCEDLYRICS", "UNSYNCED LYRICS") }
                        is BinaryFrame -> if (entry.id == "USLT") uslt(entry.data) else null
                        is TextInformationFrame -> if (entry.id == "USLT" || entry.id == "©lyr") entry.values.firstOrNull() else null
                        else -> null
                    }
                    if (!text.isNullOrBlank()) Lyrics.parse(text, "内嵌歌词")?.let { return@runCatching it }
                }
            }
        }
        null
    }.getOrNull()

    /** USLT: encoding byte, 3-byte language, a description ending in NUL, then the text. */
    private fun uslt(data: ByteArray): String? {
        if (data.size < 5) return null
        val encoding = data[0].toInt()
        val wide = encoding == 1 || encoding == 2
        var i = 4
        if (wide) {
            while (i + 1 < data.size && !(data[i].toInt() == 0 && data[i + 1].toInt() == 0)) i += 2
            i += 2
        } else {
            while (i < data.size && data[i].toInt() != 0) i++
            i += 1
        }
        if (i >= data.size) return null
        val charset = when (encoding) {
            0 -> Charsets.ISO_8859_1
            1 -> Charsets.UTF_16
            2 -> Charsets.UTF_16BE
            else -> Charsets.UTF_8
        }
        return String(data, i, data.size - i, charset).trimEnd('\u0000')
    }
}
