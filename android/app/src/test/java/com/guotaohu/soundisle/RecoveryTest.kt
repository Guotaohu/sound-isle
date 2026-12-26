package com.guotaohu.soundisle

import com.guotaohu.soundisle.core.readBounded
import com.guotaohu.soundisle.net.MusicServices
import com.guotaohu.soundisle.net.firstPicture
import com.guotaohu.soundisle.playback.previousIndices
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import com.guotaohu.soundisle.ui.shouldCollapse

class RecoveryTest {
    @Test fun collapseRequiresDeliberateDownwardMotion() {
        assertFalse(shouldCollapse(5f, 1600f))
        assertFalse(shouldCollapse(60f, 100f))
        assertTrue(shouldCollapse(60f, 1100f))
        assertTrue(shouldCollapse(150f, 0f))
        assertFalse(shouldCollapse(150f, -1000f))
    }

    @Test fun oversizedInputStopsAtFirstExcessByte() {
        val data = ByteArray(50000)
        val stream = data.inputStream()
        assertNull(stream.readBounded(16384))
        assertEquals(50000 - 16385, stream.available())
        assertArrayEquals(data, data.inputStream().readBounded(data.size))
    }

    @Test fun shuffledHistoryUsesPlayOrder() {
        assertEquals(listOf(4, 2), previousIndices(listOf(4, 2, 0, 3, 1), 0))
        assertTrue(previousIndices(listOf(4, 2, 0), 4).isEmpty())
        assertEquals(999, previousIndices((999 downTo 0).toList(), 0).size)
    }

    @Test fun pictureFallbackContinuesUntilSaved() = runBlocking {
        val attempts = mutableListOf<String>()
        val sources = listOf<suspend () -> String?>(
            { null }, { "bad" }, { "bad" }, { "timeout" }, { "broken" }, { "ok" }, { error("must stop") }
        )
        val found = firstPicture(sources, { url ->
            attempts.add(url)
            when (url) {
                "bad" -> null
                "timeout" -> throw MusicServices.Unreachable("timeout")
                else -> url.toByteArray()
            }
        }, { String(it) == "ok" })
        assertTrue(found)
        assertEquals(listOf("bad", "timeout", "broken", "ok"), attempts)
    }

    @Test fun offlineIsNotAPermanentMiss() = runBlocking {
        val missing = firstPicture(listOf({ null }), { null }, { false })
        assertFalse(missing)
        val failure = runCatching {
            firstPicture(listOf({ "image" }, { null }), { throw MusicServices.Unreachable("offline") }, { false })
        }.exceptionOrNull()
        assertTrue(failure is MusicServices.Unreachable)
    }
}
