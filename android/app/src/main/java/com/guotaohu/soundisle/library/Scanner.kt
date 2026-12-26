package com.guotaohu.soundisle.library

import com.guotaohu.soundisle.core.readBounded
import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import com.guotaohu.soundisle.core.CueSheet
import com.guotaohu.soundisle.core.TagText
import com.guotaohu.soundisle.core.TextKeys
import com.guotaohu.soundisle.core.UNKNOWN_ALBUM
import com.guotaohu.soundisle.core.UNKNOWN_ARTIST
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import java.io.File
import java.security.MessageDigest

/** What was read from one audio file last time, so unchanged files are not opened again. */
data class CachedMeta(
    val stamp: String, val track: Track,
    /** The CUE sheet inside the file, for whole albums. */
    val sheet: String? = null,
)

/**
 * Walks the folders the person picked (Storage Access Framework) and turns them into songs.
 * Only folders picked this way let an app read .lrc and .cue files next to the music on Android 10 and later.
 */
class Scanner(private val context: Context, private val onProgress: (Int) -> Unit) {
    private class Entry(val uri: Uri, val name: String, val size: Long, val modified: Long) {
        val ext = name.substringAfterLast('.', "").lowercase()
        val stem = name.substringBeforeLast('.')
        val stamp get() = "$size:$modified"
    }

    companion object {
        val AUDIO = setOf("mp3", "flac", "m4a", "mp4", "aac", "ogg", "oga", "opus", "wav",
            "m4b", "alac", "ape", "wma", "asf", "wv", "aiff", "aif", "aifc", "caf")
        private val IMAGE = setOf("jpg", "jpeg", "png", "webp")

        fun id(uri: String, startMs: Long?): String {
            val digest = MessageDigest.getInstance("SHA-1").digest("$uri#${startMs ?: ""}".toByteArray())
            return digest.take(10).joinToString("") { "%02x".format(it) }
        }
    }

    private val artDir = File(context.filesDir, "art").apply { mkdirs() }
    private var found = 0
    private val gate = Semaphore(4)

    suspend fun scan(trees: List<Uri>, cache: Map<String, CachedMeta>): Pair<List<Track>, Map<String, CachedMeta>> =
        withContext(Dispatchers.IO) {
            val tracks = mutableListOf<Track>()
            val newCache = HashMap<String, CachedMeta>()
            val visited = mutableSetOf<Pair<String?, String>>()
            for (tree in trees) {
                val root = runCatching { DocumentsContract.getTreeDocumentId(tree) }.getOrNull() ?: continue
                val pending = ArrayDeque<Pair<String, String>>()   // document id, folder name
                pending += root to (root.substringAfterLast('/').substringAfterLast(':'))
                while (pending.isNotEmpty()) {
                    ensureActive()
                    val (folderId, folderName) = pending.removeFirst()
                    // Parent and child folders may both have been granted to the app.
                    if (!visited.add(tree.authority to folderId)) continue
                    val files = mutableListOf<Entry>()
                    list(tree, folderId) { docId, name, mime, size, modified ->
                        if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                            if (!name.startsWith(".")) pending += docId to name
                        } else {
                            files += Entry(DocumentsContract.buildDocumentUriUsingTree(tree, docId), name, size, modified)
                        }
                    }
                    if (files.isNotEmpty()) tracks += folder(files, folderName, cache, newCache)
                }
            }
            tracks.distinctBy { it.id } to newCache
        }

    private fun list(tree: Uri, folderId: String, each: (String, String, String, Long, Long) -> Unit) {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, folderId)
        val columns = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE, DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        runCatching {
            context.contentResolver.query(children, columns, null, null, null)?.use { c ->
                while (c.moveToNext()) {
                    val docId = c.getString(0)
                    if (docId != null) {
                        each(docId, c.getString(1) ?: "", c.getString(2) ?: "",
                            if (c.isNull(3)) 0L else c.getLong(3), if (c.isNull(4)) 0L else c.getLong(4))
                    }
                }
            }
        }
    }

    /** All songs of one folder: CUE albums split into songs, the rest one song per file. */
    private suspend fun folder(files: List<Entry>, folderName: String, cache: Map<String, CachedMeta>,
                               newCache: MutableMap<String, CachedMeta>): List<Track> = coroutineScope {
        val audio = files.filter { it.ext in AUDIO }
        if (audio.isEmpty()) return@coroutineScope emptyList()
        val lyrics = files.filter { it.ext == "lrc" }
        val pictures = files.filter { it.ext in IMAGE }
        val stems = audio.map { it.stem.trim().lowercase() }.toSet()
        val cover = pictures.map { it to TagText.coverScore(it.stem, stems, pictures.size == 1) }
            .filter { it.second > 0 }.maxByOrNull { it.second }?.first

        // Read every audio file (or take it from the cache), four at a time.
        val metas = audio.map { entry ->
            async {
                gate.withPermit {
                    val cached = cache[entry.uri.toString()]
                    val meta = if (cached != null && cached.stamp == entry.stamp) cached else read(entry)
                    synchronized(newCache) { newCache[entry.uri.toString()] = meta }
                    synchronized(this@Scanner) { found += 1; onProgress(found) }
                    entry to meta
                }
            }
        }.awaitAll().toMap()
        val bases = metas.mapValues { it.value.track }

        val result = mutableListOf<Track>()
        val consumed = mutableSetOf<Uri>()

        // CUE sheets: one big file per album (or per disc).
        for (cueEntry in files.filter { it.ext == "cue" && it.size in 1..(512 * 1024) }) {
            val text = runCatching {
                context.contentResolver.openInputStream(cueEntry.uri)?.use { it.readBounded(512 * 1024)?.let { bytes -> CueSheet.decode(bytes) } }
            }.getOrNull() ?: continue
            val sheet = CueSheet.parse(text) ?: continue
            sheet.files.forEachIndexed { index, file ->
                val target = audioFor(file.name, cueEntry, audio, sheet.files.size == 1) ?: return@forEachIndexed
                val base = bases[target] ?: return@forEachIndexed
                if (!consumed.add(target.uri)) return@forEachIndexed
                val disc = sheet.disc ?: CueSheet.discNumber(cueEntry.stem) ?: CueSheet.discNumber(folderName)
                    ?: if (sheet.files.size > 1) index + 1 else null
                result += split(sheet, file, base, disc, lyrics)
            }
        }

        for (entry in audio) {
            if (entry.uri in consumed) continue
            val base = bases[entry] ?: continue
            // A long file may carry its own CUE sheet inside.
            val inside = metas[entry]?.sheet?.let { CueSheet.parse(it) }
            if (inside != null && inside.files[0].entries.size > 1) {
                val disc = inside.disc ?: CueSheet.discNumber(entry.stem) ?: CueSheet.discNumber(folderName)
                result += split(inside, inside.files[0], base, disc, lyrics)
                continue
            }
            val lrc = lyrics.firstOrNull { it.stem.equals(entry.stem, ignoreCase = true) }
                ?: lyrics.firstOrNull { TextKeys.folded(it.stem) == TextKeys.folded(entry.stem) }
            result += base.copy(lrcUri = lrc?.uri?.toString())
        }

        // Covers: one picture per album in this folder, kept small on disk.
        result.groupBy { it.albumId }.flatMap { (albumKey, songs) ->
            val art = artwork(songs.first(), albumKey, cover, audio, bases)
            songs.map { it.copy(artwork = art) }
        }
    }

    /** The songs of one whole-album file. */
    private fun split(sheet: CueSheet, file: CueSheet.File, base: Track, disc: Int?, lyrics: List<Entry>): List<Track> =
        sheet.songs(file).map { song ->
            val startMs = (song.start * 1000).toLong()
            val endMs = song.end?.let { (it * 1000).toLong() }
            val title = song.title ?: "第 ${song.number} 首"
            val folded = TextKeys.folded(title)
            val lrc = lyrics.firstOrNull { folded.isNotEmpty() && TextKeys.folded(it.stem).contains(folded) }
            base.copy(
                id = id(base.uri, startMs),
                title = title,
                artist = song.performer ?: sheet.performer ?: base.artist,
                album = sheet.title ?: base.album,
                albumArtist = sheet.performer ?: song.performer ?: base.albumArtist,
                trackNumber = song.number,
                disc = disc ?: base.disc,
                year = sheet.date ?: base.year,
                genre = sheet.genre ?: base.genre,
                startMs = startMs,
                endMs = endMs,
                durationMs = maxOf(0L, (endMs ?: base.durationMs) - startMs),
                lrcUri = lrc?.uri?.toString(),
            )
        }

    /** The audio file a FILE line means; rips often say "album.wav" while the file is now "album.flac". */
    private fun audioFor(name: String, cue: Entry, audio: List<Entry>, onlyFile: Boolean): Entry? {
        audio.firstOrNull { it.name.equals(name, ignoreCase = true) }?.let { return it }
        val stem = name.substringBeforeLast('.')
        audio.firstOrNull { it.stem.equals(stem, ignoreCase = true) }?.let { return it }
        audio.firstOrNull { it.stem.equals(cue.stem, ignoreCase = true) }?.let { return it }
        if (onlyFile) {
            val big = audio.filter { it.size > 60_000_000 }
            if (big.size == 1) return big[0]
        }
        return null
    }

    private fun read(entry: Entry): CachedMeta {
        val found = Codecs.probe(context, entry.uri)?.let { describe(entry, it) } ?: readWithSystem(entry)
        return found.copy(stamp = entry.stamp)
    }

    /** A song opened from another app: it plays without becoming part of the library. */
    fun single(uri: Uri, name: String): Track {
        val entry = Entry(uri, name, 0, 0)
        val track = read(entry).track
        return track.copy(artwork = artwork(track, track.albumId, null, listOf(entry), mapOf(entry to track)))
    }

    /** "陈奕迅 - 十年.ape" without tags still says who sings what. */
    private fun named(entry: Entry): Pair<String?, String> {
        val dash = entry.stem.indexOf(" - ")
        return if (dash > 0) entry.stem.substring(0, dash).trim() to entry.stem.substring(dash + 3).trim() else null to entry.stem
    }

    private fun describe(entry: Entry, probe: Probe): CachedMeta {
        fun tag(vararg names: String) = names.firstNotNullOfOrNull { TagText.clean(probe.tags[it]) }
        val uri = entry.uri.toString()
        val (singer, name) = named(entry)
        val artist = tag("artist", "author") ?: singer ?: UNKNOWN_ARTIST
        val track = Track(
            id = id(uri, null), uri = uri, fileName = entry.name,
            title = tag("title") ?: name, artist = artist, album = tag("album") ?: UNKNOWN_ALBUM,
            albumArtist = tag("album_artist", "albumartist", "album artist") ?: artist,
            durationMs = probe.durationMs,
            trackNumber = TagText.number(tag("track", "tracknumber")), disc = TagText.number(tag("disc", "discnumber")),
            year = tag("date", "year"), genre = tag("genre"), format = entry.ext.uppercase(),
            sampleRate = probe.sampleRate.takeIf { it > 0 }, bitRate = probe.bitRate.takeIf { it > 0 },
            added = entry.modified.takeIf { it > 0 } ?: System.currentTimeMillis(),
            codec = probe.codec, channels = probe.channels.takeIf { it > 0 }, bits = probe.bits.takeIf { it > 0 },
            label = tag("label", "publisher", "organization"),
        )
        return CachedMeta(entry.stamp, track, probe.tags["cuesheet"]?.takeIf { probe.durationMs > 600_000 })
    }

    /** Files the decoder can't read: what Android's own reader says. */
    private fun readWithSystem(entry: Entry): CachedMeta {
        val uri = entry.uri.toString()
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(context, entry.uri)
            fun key(k: Int) = runCatching { retriever.extractMetadata(k) }.getOrNull().let { TagText.clean(it) }
            val artist = key(MediaMetadataRetriever.METADATA_KEY_ARTIST) ?: UNKNOWN_ARTIST
            val year = key(MediaMetadataRetriever.METADATA_KEY_YEAR)
                ?: key(MediaMetadataRetriever.METADATA_KEY_DATE)?.take(4)?.takeIf { it.all(Char::isDigit) }
            return CachedMeta(entry.stamp, Track(
                id = id(uri, null), uri = uri, fileName = entry.name,
                title = key(MediaMetadataRetriever.METADATA_KEY_TITLE) ?: entry.stem,
                artist = artist,
                album = key(MediaMetadataRetriever.METADATA_KEY_ALBUM) ?: UNKNOWN_ALBUM,
                albumArtist = key(MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST) ?: artist,
                durationMs = key(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0,
                trackNumber = key(MediaMetadataRetriever.METADATA_KEY_CD_TRACK_NUMBER)?.substringBefore('/')?.trim()?.toIntOrNull(),
                disc = key(MediaMetadataRetriever.METADATA_KEY_DISC_NUMBER)?.substringBefore('/')?.trim()?.toIntOrNull(),
                year = year,
                genre = key(MediaMetadataRetriever.METADATA_KEY_GENRE),
                format = entry.ext.uppercase(),
                sampleRate = if (Build.VERSION.SDK_INT >= 31) key(MediaMetadataRetriever.METADATA_KEY_SAMPLERATE)?.toIntOrNull() else null,
                bitRate = key(MediaMetadataRetriever.METADATA_KEY_BITRATE)?.toIntOrNull(),
                added = entry.modified.takeIf { it > 0 } ?: System.currentTimeMillis(),
            ))
        } catch (_: Exception) {
            return CachedMeta(entry.stamp, Track(id = id(uri, null), uri = uri, fileName = entry.name, title = entry.stem, artist = UNKNOWN_ARTIST,
                album = UNKNOWN_ALBUM, albumArtist = UNKNOWN_ARTIST, durationMs = 0, format = entry.ext.uppercase()))
        } finally {
            runCatching { retriever.release() }
        }
    }

    private fun artwork(first: Track, albumKey: String, cover: Entry?, audio: List<Entry>, bases: Map<Entry, Track>): String? {
        val source = audio.firstOrNull { bases[it]?.uri == first.uri } ?: return null
        val key = id(first.uri.substringBeforeLast('/') + "\u001F" + albumKey, null) + "-" + (cover?.stamp ?: source.stamp).hashCode().toUInt()
        val file = File(artDir, "$key.jpg")
        if (file.exists()) return file.absolutePath
        val bytes = Codecs.cover(context, source.uri) ?: embeddedPicture(source.uri) ?: cover?.let {
            runCatching { context.contentResolver.openInputStream(it.uri)?.use { s -> s.readBounded(15_000_000) } }.getOrNull()
        } ?: return null
        return if (save(bytes, file)) file.absolutePath else null
    }

    private fun embeddedPicture(uri: Uri): ByteArray? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(context, uri)
            retriever.embeddedPicture
        } catch (_: Exception) {
            null
        } finally {
            runCatching { retriever.release() }
        }
    }

    private fun save(bytes: ByteArray, file: File): Boolean = Images.save(bytes, file)
}
