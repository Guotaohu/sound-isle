package com.guotaohu.soundisle.library

import android.content.Context
import android.net.Uri
import org.json.JSONObject
import java.io.File
import java.io.IOException

/** What FFmpeg says about a music file. Tag names are in lower case. */
class Probe(
    val durationMs: Long, val codec: String, val sampleRate: Int, val channels: Int, val bits: Int, val bitRate: Int,
    val tags: Map<String, String>,
)

/**
 * The bundled decoder (FFmpeg, audio only; see android/native): reads tags, and decodes the formats Android can't
 * play, like APE, WMA and WavPack.
 */
object Codecs {
    val ready: Boolean = runCatching { System.loadLibrary("isle_codecs") }.isSuccess

    private external fun probe(fd: Int): ByteArray?
    private external fun cover(fd: Int, target: ByteArray): Boolean
    private external fun convert(fd: Int, target: ByteArray, start: Double, end: Double, tags: Array<ByteArray>, picture: ByteArray)

    private fun <T> open(context: Context, uri: Uri, use: (Int) -> T): T {
        if (!ready) throw IOException("decoder missing")
        return (context.contentResolver.openFileDescriptor(uri, "r") ?: throw IOException("file missing")).use { use(it.fd) }
    }

    /** Null when the file can't be read. */
    fun probe(context: Context, uri: Uri): Probe? = runCatching {
        val o = JSONObject(String(open(context, uri) { probe(it) }!!, Charsets.UTF_8))
        val raw = o.getJSONObject("tags")
        Probe(
            o.optLong("duration"), o.optString("codec"), o.optInt("sampleRate"), o.optInt("channels"), o.optInt("bits"), o.optInt("bitRate"),
            raw.keys().asSequence().associate { it.lowercase() to raw.getString(it) },
        )
    }.getOrNull()

    /** The picture inside the file, exactly as stored. */
    fun cover(context: Context, uri: Uri): ByteArray? {
        val temp = File.createTempFile("cover", null, context.cacheDir)
        return try {
            if (open(context, uri) { cover(it, temp.path.toByteArray()) }) temp.readBytes() else null
        } catch (_: Exception) {
            null
        } finally {
            temp.delete()
        }
    }

    /** Decodes part of a file ([endMs] null = to the end) into a .wav or .flac. */
    @Throws(IOException::class)
    fun convert(context: Context, uri: Uri, target: File, startMs: Long, endMs: Long?, tags: Map<String, String> = emptyMap(), picture: String? = null) {
        val pending = File(target.parentFile, "pending-" + target.name)
        target.parentFile?.mkdirs()
        try {
            val list = tags.flatMap { listOf(it.key.toByteArray(), it.value.toByteArray()) }.toTypedArray()
            open(context, uri) {
                convert(it, pending.path.toByteArray(), startMs / 1000.0, (endMs ?: 0) / 1000.0, list, (picture ?: "").toByteArray())
            }
            if (!pending.renameTo(target)) throw IOException("rename")
        } finally {
            pending.delete()
        }
    }
}
