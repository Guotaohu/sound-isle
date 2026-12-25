package com.guotaohu.soundisle.playback

import android.content.Context
import android.net.Uri
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.ResolvingDataSource
import com.guotaohu.soundisle.library.Codecs
import com.guotaohu.soundisle.library.Track
import kotlinx.coroutines.flow.MutableStateFlow
import java.io.File
import java.io.IOException
import java.io.InterruptedIOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.locks.ReentrantLock

/**
 * Songs in formats Android can't play. The player gets an address of ours ("isle:<song>"); when it starts to load it,
 * the song is decoded into a file, and the player reads that. The player loads the next song ahead of time,
 * so it is usually ready before the current one ends.
 */
class Decoded(private val context: Context) : ResolvingDataSource.Resolver {
    private val songs = ConcurrentHashMap<String, Track>()
    private val lock = ReentrantLock()
    private val dir = File(context.cacheDir, "decoded")

    /** The song being decoded right now. */
    val working = MutableStateFlow<String?>(null)

    init {
        dir.listFiles()?.forEach { it.delete() }
    }

    fun address(track: Track): Uri {
        songs[track.id] = track
        return Uri.fromParts("isle", track.id, null)
    }

    override fun resolveDataSpec(dataSpec: DataSpec): DataSpec {
        if (dataSpec.uri.scheme != "isle") return dataSpec
        val track = songs[dataSpec.uri.schemeSpecificPart] ?: throw IOException("unknown song")
        return dataSpec.withUri(Uri.fromFile(file(track)))
    }

    private fun file(track: Track): File {
        val target = File(dir, track.id + ".wav")
        try {
            lock.lockInterruptibly()   // skipped songs stop waiting here
        } catch (_: InterruptedException) {
            throw InterruptedIOException()
        }
        try {
            if (!target.exists()) {
                working.value = track.id
                // The current song and the ones next to it stay; whole albums would fill the phone.
                dir.listFiles()?.sortedByDescending { it.lastModified() }?.drop(3)?.forEach { it.delete() }
                Codecs.convert(context, Uri.parse(track.uri), target, track.startMs ?: 0, track.endMs)
            }
            target.setLastModified(System.currentTimeMillis())
            return target
        } finally {
            working.value = null
            lock.unlock()
        }
    }
}
