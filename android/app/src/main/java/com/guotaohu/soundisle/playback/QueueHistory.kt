package com.guotaohu.soundisle.playback

internal fun previousIndices(order: List<Int>, current: Int): List<Int> =
    order.take(order.indexOf(current).coerceAtLeast(0))
