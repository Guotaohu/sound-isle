package com.guotaohu.soundisle.core

import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction

/**
 * A CUE sheet: one big audio file (or one per disc) holding a whole album, with the start of each song.
 * Same rules as the Mac app (macos/CueSheet.swift): every entry becomes its own song pointing into the big file.
 */
data class CueSheet(
    val title: String? = null,
    val performer: String? = null,
    val date: String? = null,
    val genre: String? = null,
    val disc: Int? = null,
    val files: List<File> = emptyList(),
) {
    data class Entry(val number: Int, val title: String?, val performer: String?, val start: Double)
    data class File(val name: String, val entries: List<Entry>)

    /** One song of a side: start and (unless it is the last) end in seconds. */
    data class Song(val number: Int, val title: String?, val performer: String?, val start: Double, val end: Double?)

    companion object {
        /** CUE files are often not UTF-8: Chinese ones are usually GBK, Taiwanese Big5, Japanese Shift-JIS. */
        fun decode(data: ByteArray): String {
            var bytes = data
            if (bytes.size >= 3 && bytes[0] == 0xEF.toByte() && bytes[1] == 0xBB.toByte() && bytes[2] == 0xBF.toByte()) {
                bytes = bytes.copyOfRange(3, bytes.size)
            }
            if (bytes.size >= 2 && ((bytes[0] == 0xFF.toByte() && bytes[1] == 0xFE.toByte()) ||
                    (bytes[0] == 0xFE.toByte() && bytes[1] == 0xFF.toByte()))) {
                return String(bytes, Charsets.UTF_16)
            }
            for (name in listOf("UTF-8", "GB18030", "Big5", "Shift_JIS", "EUC-KR")) {
                strict(bytes, name)?.let { return it }
            }
            return String(bytes, Charsets.UTF_8)
        }

        private fun strict(bytes: ByteArray, name: String): String? = try {
            Charset.forName(name).newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(bytes)).toString()
        } catch (_: Exception) {
            null
        }

        fun parse(text: String): CueSheet? {
            var title: String? = null
            var performer: String? = null
            var date: String? = null
            var genre: String? = null
            var disc: Int? = null
            val files = mutableListOf<Pair<String, MutableList<Entry>>>()
            var entry: Entry? = null

            fun closeEntry() {
                val done = entry
                if (done != null && files.isNotEmpty()) files.last().second += done
                entry = null
            }

            for (raw in text.split("\r\n", "\n", "\r")) {
                val line = raw.trim()
                val space = line.indexOf(' ')
                if (space < 0) continue
                val command = line.substring(0, space).uppercase()
                val rest = line.substring(space + 1).trim()
                when (command) {
                    "FILE" -> {
                        closeEntry()
                        files += quoted(rest, dropLastWord = true) to mutableListOf()
                    }
                    "TRACK" -> {
                        closeEntry()
                        val parts = rest.split(" ").filter { it.isNotEmpty() }
                        val number = parts.firstOrNull()?.toIntOrNull()
                        // Only audio tracks; data tracks on enhanced CDs are skipped.
                        if (number != null && (parts.size < 2 || parts[1].uppercase() == "AUDIO")) {
                            entry = Entry(number, null, null, -1.0)
                        }
                    }
                    "TITLE" -> {
                        val value = clean(quoted(rest))
                        if (entry != null) entry = entry!!.copy(title = value) else title = value
                    }
                    "PERFORMER" -> {
                        val value = clean(quoted(rest))
                        if (entry != null) entry = entry!!.copy(performer = value) else performer = value
                    }
                    "INDEX" -> {
                        val parts = rest.split(" ").filter { it.isNotEmpty() }
                        if (parts.size >= 2 && parts[0].toIntOrNull() == 1) {
                            time(parts[1])?.let { seconds -> entry = entry?.copy(start = seconds) }
                        }
                    }
                    "REM" -> {
                        val parts = rest.split(" ", limit = 2)
                        if (parts.size == 2) {
                            val value = clean(quoted(parts[1].trim()))
                            when (parts[0].uppercase()) {
                                "DATE" -> date = value
                                "GENRE" -> genre = value
                                "DISCNUMBER" -> disc = value?.split("/")?.firstOrNull()?.trim()?.toIntOrNull()
                            }
                        }
                    }
                }
            }
            closeEntry()
            val cleanFiles = files
                .map { (name, entries) -> File(name, entries.filter { it.start >= 0 }.sortedBy { it.start }) }
                .filter { it.entries.isNotEmpty() }
            if (cleanFiles.isEmpty()) return null
            return CueSheet(title, performer, date, genre, disc, cleanFiles)
        }

        /** mm:ss:ff, with 75 frames a second. */
        private fun time(value: String): Double? {
            val parts = value.split(":").mapNotNull { it.toDoubleOrNull() }
            if (parts.size != 3) return null
            return parts[0] * 60 + parts[1] + parts[2] / 75
        }

        private fun quoted(value: String, dropLastWord: Boolean = false): String {
            val first = value.indexOf('"')
            val last = value.lastIndexOf('"')
            if (first >= 0 && last > first) return value.substring(first + 1, last)
            // FILE name WAVE  →  name
            if (dropLastWord) {
                val space = value.lastIndexOf(' ')
                if (space > 0) return value.substring(0, space)
            }
            return value
        }

        private fun clean(value: String?): String? = value?.trim()?.takeIf { it.isNotEmpty() }

        private val discPattern = Regex("""(?i)(?:cd|disc|disk)[\s._-]*0?(\d{1,2})""")
        private val chineseDisc = Regex("""第([一二三四五六])张""")

        /** "CD2", "Disc 2", "disk2", "第二张" in a name. */
        fun discNumber(name: String): Int? {
            discPattern.find(name)?.let { return it.groupValues[1].toIntOrNull() }
            val chinese = mapOf("一" to 1, "二" to 2, "三" to 3, "四" to 4, "五" to 5, "六" to 6)
            return chineseDisc.find(name)?.let { chinese[it.groupValues[1]] }
        }
    }

    /** The songs of one FILE, with each song ending where the next starts. */
    fun songs(file: File): List<Song> = file.entries.mapIndexed { i, e ->
        Song(e.number, e.title, e.performer, e.start, file.entries.getOrNull(i + 1)?.start)
    }
}
