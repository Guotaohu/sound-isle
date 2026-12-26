package com.guotaohu.soundisle.core

import java.io.ByteArrayOutputStream
import java.io.InputStream

/** Enforce the limit while reading, even when a provider reports the wrong size. */
internal fun InputStream.readBounded(limit: Int): ByteArray? {
    val out = ByteArrayOutputStream()
    val buffer = ByteArray(16384)
    while (true) {
        val n = read(buffer, 0, minOf(buffer.size, limit - out.size() + 1))
        if (n < 0) return out.toByteArray()
        if (out.size() + n > limit) return null
        out.write(buffer, 0, n)
    }
}
