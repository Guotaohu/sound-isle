package com.guotaohu.soundisle.library

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import com.guotaohu.soundisle.core.TagText
import com.guotaohu.soundisle.playback.Playback
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/**
 * Hands a song to another app. A song inside a whole-album file goes out as its own lossless FLAC with its name,
 * tags and cover, as when dragging it out of the Mac app.
 */
suspend fun shareSong(context: Context, track: Track) {
    try {
        val uri = if (track.isCuePart) {
            val file = File(File(context.cacheDir, "songs/" + track.id), TagText.exportName(track.trackNumber, track.title, "flac"))
            if (!file.exists()) {
                Playback.notice = "正在把这首歌从整轨里取出来…"
                withContext(Dispatchers.IO) {
                    // One song at a time is kept.
                    File(context.cacheDir, "songs").deleteRecursively()
                    Codecs.convert(context, Uri.parse(track.uri), file, track.startMs ?: 0, track.endMs, mapOf(
                        "title" to track.title, "artist" to track.artist, "album" to track.album, "album_artist" to track.albumArtist,
                        "track" to (track.trackNumber?.toString() ?: ""), "disc" to (track.disc?.toString() ?: ""),
                        "date" to (track.year ?: ""), "genre" to (track.genre ?: ""),
                    ), track.artwork)
                }
            }
            FileProvider.getUriForFile(context, context.packageName + ".files", file)
        } else {
            Uri.parse(track.uri)
        }
        val send = Intent(Intent.ACTION_SEND).setType(if (track.isCuePart) "audio/flac" else "audio/*")
            .putExtra(Intent.EXTRA_STREAM, uri).putExtra(Intent.EXTRA_TITLE, track.title)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        send.clipData = ClipData.newRawUri(track.title, uri)
        context.startActivity(Intent.createChooser(send, track.title).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
    } catch (_: Exception) {
        Playback.notice = "没能分享这首歌。"
    }
}
