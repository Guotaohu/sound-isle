package com.guotaohu.soundisle.net

/** An address is only a candidate. Continue until an image has actually been saved. */
internal suspend fun firstPicture(
    sources: List<suspend () -> String?>,
    download: suspend (String) -> ByteArray?,
    save: suspend (ByteArray) -> Boolean,
): Boolean {
    var failure: MusicServices.Unreachable? = null
    val tried = mutableSetOf<String>()
    for (source in sources) {
        try {
            val url = source() ?: continue
            if (!tried.add(url)) continue
            val bytes = download(url) ?: continue
            if (save(bytes)) return true
        } catch (e: MusicServices.Unreachable) {
            failure = e
        }
    }
    // A transient failure must not become a permanent negative cache entry.
    failure?.let { throw it }
    return false
}
