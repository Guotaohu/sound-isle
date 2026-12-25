package com.guotaohu.soundisle.core

/** One line of synced lyrics; [time] in seconds. */
data class LyricLine(val time: Double, val text: String)

/**
 * Lyrics of one song: synced lines when the source has timestamps, otherwise plain text.
 * Same rules as the Mac app (macos/Models.swift).
 */
data class Lyrics(
    val lines: List<LyricLine> = emptyList(),
    val plain: String = "",
    val source: String,
) {
    val synced: Boolean get() = lines.isNotEmpty()

    /** The line playing at [position] seconds, or null before the first line. */
    fun index(position: Double): Int? {
        var lower = 0
        var upper = lines.size
        while (lower < upper) {
            val middle = (lower + upper) / 2
            if (lines[middle].time <= position + 0.025) lower = middle + 1 else upper = middle
        }
        return if (lower == 0) null else lower - 1
    }

    /** The same lyrics moved later (or, below zero, earlier) by [seconds]. */
    fun shifted(seconds: Double): Lyrics =
        if (seconds == 0.0) this else copy(lines = lines.map { it.copy(time = maxOf(0.0, it.time + seconds)) })

    /** Back to LRC text, for keeping found lyrics on disk. */
    fun toLrc(): String {
        if (lines.isEmpty()) return plain
        return lines.joinToString("\n") { line ->
            val centis = Math.round(line.time * 100).toInt()
            val stamp = String.format(java.util.Locale.ROOT, "[%02d:%02d.%02d]", centis / 6000, centis / 100 % 60, centis % 100)
            line.text.split("\n").joinToString("\n") { stamp + it }
        }
    }

    companion object {
        private val timestamp = Regex("""\[(\d{1,4}):(\d{1,2})(?:[.:](\d{1,3}))?]""")
        private val offsetPattern = Regex("""(?im)^\s*\[offset\s*:\s*([+-]?\d+)\s*]""")
        private val wordStamp = Regex("""<\d{1,4}:\d{1,2}(?:[.:]\d{1,3})?>""")
        private val tag = Regex("""^\[[a-zA-Z]+\s*:""")

        fun parse(raw: String, source: String): Lyrics? {
            val cleaned = raw.replace("﻿", "")
            val offset = offsetPattern.find(cleaned)?.groupValues?.get(1)?.toDoubleOrNull()?.div(1000) ?: 0.0
            val entries = sortedMapOf<Double, MutableList<String>>()
            val plain = mutableListOf<String>()
            for (piece in cleaned.split("\r\n", "\n", "\r")) {
                val matches = timestamp.findAll(piece).toList()
                val text = piece.replace(timestamp, "").replace(wordStamp, "").trim()
                if (matches.isEmpty()) {
                    if (text.isNotEmpty() && !tag.containsMatchIn(text)) plain += text
                    continue
                }
                for (match in matches) {
                    val minutes = match.groupValues[1].toDoubleOrNull() ?: continue
                    val seconds = match.groupValues[2].toDoubleOrNull() ?: continue
                    val fraction = match.groupValues[3].takeIf { it.isNotEmpty() }?.let { "0.$it".toDouble() } ?: 0.0
                    val time = maxOf(0.0, minutes * 60 + seconds + fraction + offset)
                    val list = entries.getOrPut(time) { mutableListOf() }
                    if (text.isNotEmpty() && text !in list) list += text
                }
            }
            val lines = entries.map { (time, texts) -> LyricLine(time, texts.joinToString("\n")) }
            if (lines.any { it.text.isNotEmpty() }) return Lyrics(lines = lines, source = source)
            val literal = plain.joinToString("\n")
            return if (literal.isEmpty()) null else Lyrics(plain = literal, source = source)
        }
    }
}

/** "3:07", or "1:02:07" past an hour. */
fun clock(seconds: Double): String {
    val value = if (seconds.isFinite()) seconds.coerceIn(0.0, 86_400_000.0).toLong() else 0L
    return if (value >= 3600) String.format(java.util.Locale.ROOT, "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60)
    else String.format(java.util.Locale.ROOT, "%d:%02d", value / 60, value % 60)
}
