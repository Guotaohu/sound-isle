package com.guotaohu.soundisle.core

import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction

/** Text in music files as people wrote it. Same rules as the Mac app (macos/Media.swift). */
object TagText {
    private val gb18030: Charset? = runCatching { Charset.forName("GB18030") }.getOrNull()

    /** True when a tag was mangled by a wrong text encoding, e.g. "????????" or U+FFFD marks. */
    fun looksBroken(value: String): Boolean {
        val text = value.trim()
        if (text.isEmpty() || text.contains('\uFFFD') || text.contains("??")) return true
        val questions = text.count { it == '?' }
        return questions >= 2 && questions * 2 >= text.length
    }

    /** Chinese tags saved in GBK but read as Latin-1 look like "Ô­À´ÄãÊ²Ã´". Turns them back into Chinese; null when it isn't one. */
    fun repairMojibake(value: String): String? {
        if (value.any { it.code > 0xFF } || value.count { it.code >= 0x80 } < 2) return null
        val text = runCatching {
            gb18030!!.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(value.toByteArray(Charsets.ISO_8859_1))).toString()
        }.getOrNull() ?: return null
        // Every high byte must have become part of a Chinese character; "Beyoncé Ü" stays as it is.
        return text.takeIf { t -> t.any { it.code in 0x3400..0x9FFF } && t.none { it.code in 0x80..0xFF } }
    }

    /** A usable tag value, or null when it is empty or broken. */
    fun clean(value: String?): String? {
        val text = value?.replace("\u0000", "")?.trim() ?: return null
        return repairMojibake(text) ?: text.takeUnless { looksBroken(it) }
    }

    /** "2/12" → 2 */
    fun number(value: String?): Int? = value?.trim()?.takeWhile { it.isDigit() }?.toIntOrNull()?.takeIf { it > 0 }

    private val fronts = setOf("cover", "folder", "front", "封面", "正面", "album", "albumart", "albumartlarge")
    private val backs = listOf("封底", "背面", "back", "inlay", "inside", "booklet", "内页", "tray", "disc", "cd", "碟")

    /**
     * How likely a picture next to the music is the front cover: "专辑 封面", "cover", "folder" and "front" count;
     * the back, the disc and booklet pages do not. 0 means no.
     */
    fun coverScore(stem: String, songs: Collection<String>, onlyPicture: Boolean): Int {
        val name = stem.trim().lowercase()
        return when {
            name in songs -> 100
            name in fronts -> 90
            backs.any { it in name } -> 0
            listOf("封面", "cover", "front", "folder", "正面").any { it in name } -> 80
            onlyPicture -> 50
            else -> 0
        }
    }

    /** "03 稳稳的幸福.flac", safe as a file name. */
    fun exportName(track: Int?, title: String, ext: String): String {
        val safe = title.replace(Regex("""[/\\:*?"<>|\n\r]"""), " ").trim().take(80).ifEmpty { "未命名" }
        return (if (track != null && track > 0) track.toString().padStart(2, '0') + " " else "") + safe + "." + ext
    }
}
