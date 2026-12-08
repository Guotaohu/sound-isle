package com.guotaohu.soundisle.core

import android.icu.text.Transliterator
import java.text.Normalizer
import java.util.concurrent.ConcurrentHashMap

/**
 * Names compared the way the Mac app compares them (macos/Models.swift):
 * traditional and simplified spellings are the same name, and search understands pinyin and initials.
 */
object TextKeys {
    private val toSimplified: Transliterator? by lazy { runCatching { Transliterator.getInstance("Hant-Hans") }.getOrNull() }
    private val toTraditional: Transliterator? by lazy { runCatching { Transliterator.getInstance("Hans-Hant") }.getOrNull() }
    private val toLatin: Transliterator? by lazy {
        runCatching { Transliterator.getInstance("Han-Latin; Latin-ASCII") }.getOrNull()
    }
    private val simplifiedCache = ConcurrentHashMap<String, String>()
    private val pinyinCache = ConcurrentHashMap<String, Pair<String, String>>()
    private val marks = Regex("\\p{M}+")

    fun hasHan(value: String): Boolean = value.any { c ->
        val code = c.code
        code in 0x3400..0x9FFF || code in 0xF900..0xFAFF
    }

    /** Case, accents and full-width letters ignored. */
    fun folded(value: String): String =
        Normalizer.normalize(value.trim(), Normalizer.Form.NFKD).replace(marks, "").lowercase()

    /** Traditional Chinese characters turned into simplified ones. */
    fun simplified(value: String): String {
        if (!hasHan(value)) return value
        return simplifiedCache.getOrPut(value) {
            synchronized(this) { toSimplified?.transliterate(value) ?: value }
        }
    }

    fun traditional(value: String): String {
        if (!hasHan(value)) return value
        return synchronized(this) { toTraditional?.transliterate(value) ?: value }
    }

    /** The key two spellings of one name share. */
    fun identity(value: String): String = folded(simplified(value))

    /** Pinyin without tones or spaces, and its initials: "陈奕迅" → ("chenyixun", "cyx"). */
    fun pinyin(value: String): Pair<String, String> {
        if (!hasHan(value)) return folded(value).filter { it.isLetterOrDigit() } to ""
        return pinyinCache.getOrPut(value) {
            val latin = synchronized(this) { toLatin?.transliterate(simplified(value)) ?: value }
            val words = folded(latin).split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }
            words.joinToString("") to words.map { it.first() }.joinToString("")
        }
    }

    /** Sorting key: pinyin for Chinese names, so 陈 sits with C. */
    fun sortKey(value: String): String = if (hasHan(value)) pinyin(value).first else folded(value)

    /** For matching against online catalogues: simplified, folded, edition notes dropped. */
    fun comparable(value: String): String {
        var text = simplified(value)
        for (pattern in listOf(Regex("""\s*[(\[（【].*?[)\]）】]"""), Regex("""(?i)\s+-\s+(EP|Single)$"""))) {
            text = text.replace(pattern, "")
        }
        return folded(text)
    }

    fun sameName(found: String, wanted: String): Boolean {
        val a = comparable(found)
        val b = comparable(wanted)
        return a.isNotEmpty() && b.isNotEmpty() && a == b
    }

    fun sameArtist(found: String, wanted: String): Boolean {
        val a = comparable(found)
        val b = comparable(wanted)
        if (b.isEmpty() || wanted == UNKNOWN_ARTIST) return true
        return a == b || (a.length >= 2 && b.length >= 2 && (a.contains(b) || b.contains(a)))
    }
}

const val UNKNOWN_ARTIST = "未知歌手"
const val UNKNOWN_ALBUM = "未知专辑"

/** What search looks at for one song: the names (simplified), and their pinyin in full and as initials. */
class SearchKey(names: List<String>, extra: String) {
    private val text = TextKeys.identity((names + extra).joinToString(" "))
    private val pinyin: String
    private val initials: String

    init {
        val parts = names.map { TextKeys.pinyin(it) }
        pinyin = parts.joinToString("|") { it.first }
        initials = parts.joinToString("|") { it.second }
    }

    fun matches(query: Query): Boolean {
        if (text.contains(query.text)) return true
        if (!query.latin || query.compact.isEmpty()) return false
        return pinyin.contains(query.compact) || (query.compact.length >= 2 && initials.contains(query.compact))
    }

    class Query(raw: String) {
        val text = TextKeys.identity(raw)
        val compact = text.filter { !it.isWhitespace() }
        val latin = compact.isNotEmpty() && compact.all { it.code < 128 && it.isLetterOrDigit() }
        val isEmpty get() = text.isBlank()
    }
}
