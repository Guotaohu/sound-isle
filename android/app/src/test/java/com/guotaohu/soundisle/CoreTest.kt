package com.guotaohu.soundisle

import com.guotaohu.soundisle.core.CueSheet
import com.guotaohu.soundisle.core.Lyrics
import com.guotaohu.soundisle.core.TagText
import com.guotaohu.soundisle.core.clock
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.charset.Charset

/** The same checks as the Mac app's tests/LyricsSmoke.swift and tests/CueSmoke.swift. */
class CoreTest {
    @Test
    fun lyrics() {
        val lyrics = Lyrics.parse(
            """
            [ti:测试]
            [offset:100]
            [00:01.20][00:03.02]第一句
            [00:02.30]第二句
            [00:03.02]下一行
            [00:04.00]
            """.trimIndent(), "test",
        )!!
        assertEquals(4, lyrics.lines.size)
        assertEquals(1.30, lyrics.lines[0].time, 0.0001)
        assertEquals("第一句\n下一行", lyrics.lines[2].text)
        assertTrue(lyrics.lines[3].text.isEmpty())
        assertNull(lyrics.index(1.0))
        assertEquals(1, lyrics.index(2.5))
        val plain = Lyrics.parse("只是一行\n第三行", "test")!!
        assertTrue(plain.lines.isEmpty() && plain.plain == "只是一行\n第三行")
        assertNull(Lyrics.parse("[ar:演唱者]", "test"))
        assertEquals("1:01:01", clock(3661.0))
        // Kept on disk as LRC and read back the same.
        val again = Lyrics.parse(lyrics.toLrc(), "test")!!
        assertEquals(lyrics.lines.map { it.text }, again.lines.map { it.text })
    }

    @Test
    fun lyricTiming() {
        val lyrics = Lyrics.parse("[00:01.00]第一行\n[00:02.00]第二行", "test")!!
        assertEquals(1.5, lyrics.shifted(0.5).lines[0].time, 0.0001)
        assertEquals(0.0, lyrics.shifted(-3.0).lines[1].time, 0.0001)
    }

    @Test
    fun tagText() {
        val garbled = String("原来你什么都不想要".toByteArray(Charset.forName("GB18030")), Charsets.ISO_8859_1)
        assertEquals("原来你什么都不想要", TagText.clean(garbled))
        for (fine in listOf("Beyoncé", "Sigur Rós – Ágætis byrjun", "Why?", "周杰伦", "Café Déjà Vu")) assertEquals(fine, TagText.clean(fine))
        for (broken in listOf("????????", "  ", "\uFFFD\uFFFD", null)) assertNull(TagText.clean(broken))
        assertEquals(2, TagText.number("2/12"))
        assertNull(TagText.number("A1"))
        assertTrue(TagText.coverScore("陈奕迅 封面", emptySet(), false) > 0)
        assertEquals(0, TagText.coverScore("封底", emptySet(), true))
        assertTrue(TagText.coverScore("IMG_1", emptySet(), true) > 0)
        assertEquals("03 A B  歌.flac", TagText.exportName(3, "A/B: 歌?", "flac"))
    }

    @Test
    fun cueSheet() {
        val text = """
            REM GENRE Pop
            REM DATE 2015
            PERFORMER "陈奕迅"
            TITLE "准备中"
            FILE "陈奕迅.准备中.wav" WAVE
              TRACK 01 AUDIO
                TITLE "第一首"
                INDEX 01 00:00:00
              TRACK 02 AUDIO
                TITLE "第二首"
                PERFORMER "陈奕迅 & 嘉宾"
                INDEX 00 03:58:10
                INDEX 01 04:00:37
              TRACK 03 AUDIO
                TITLE "第三首"
                INDEX 01 08:12:00
        """.trimIndent()
        // Chinese CUE files are usually GBK: it must read the same as UTF-8.
        for (data in listOf(text.toByteArray(Charsets.UTF_8), text.toByteArray(Charset.forName("GB18030")))) {
            val sheet = CueSheet.parse(CueSheet.decode(data))
            assertNotNull(sheet)
            sheet!!
            assertEquals("准备中", sheet.title)
            assertEquals("陈奕迅", sheet.performer)
            assertEquals("2015", sheet.date)
            assertEquals(1, sheet.files.size)
            assertEquals("陈奕迅.准备中.wav", sheet.files[0].name)
            val entries = sheet.files[0].entries
            assertEquals(3, entries.size)
            assertEquals("第二首", entries[1].title)
            assertEquals("陈奕迅 & 嘉宾", entries[1].performer)
            assertEquals(240 + 37.0 / 75, entries[1].start, 0.0001)
            val songs = sheet.songs(sheet.files[0])
            assertEquals(3, songs.size)
            assertEquals(songs[1].start, songs[0].end!!, 0.0)
            assertNull(songs[2].end)
        }
        assertEquals(2, CueSheet.discNumber("陈奕迅 - 准备中 CD2"))
        assertEquals(1, CueSheet.discNumber("Disc 1"))
        assertEquals(2, CueSheet.discNumber("第二张"))
        assertNull(CueSheet.discNumber("准备中"))
    }
}
