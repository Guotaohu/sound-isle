package com.guotaohu.soundisle.playback

import android.content.Context
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.ShuffleOrder
import com.guotaohu.soundisle.Prefs
import com.guotaohu.soundisle.core.Lyrics
import com.guotaohu.soundisle.library.Codecs
import com.guotaohu.soundisle.library.Library
import com.guotaohu.soundisle.library.LyricsStore
import com.guotaohu.soundisle.library.Track
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import org.json.JSONArray
import java.io.File

enum class LyricsStatus { Idle, Loading, Searching, Missing, Ready }

/**
 * The one player of the app. The playback service wraps it in a media session (notification, lock screen,
 * headset buttons); the screens read its state from here.
 */
object Playback {
    lateinit var player: ExoPlayer
        private set
    private lateinit var app: Context
    private val scope = MainScope()
    private val known = HashMap<String, Track>()
    private var lyricsJob: Job? = null
    private var initialized = false

    /** Songs in the player's list, in list order. */
    var queue by mutableStateOf<List<Track>>(emptyList())
        private set
    var index by mutableIntStateOf(-1)
        private set
    var isPlaying by mutableStateOf(false)
        private set
    var shuffle by mutableStateOf(false)
        private set
    var repeatMode by mutableIntStateOf(Player.REPEAT_MODE_OFF)
        private set
    var lyrics by mutableStateOf<Lyrics?>(null)
        private set
    var lyricsStatus by mutableStateOf(LyricsStatus.Idle)
        private set
    /** How much later this song's lyrics are shown, in seconds. */
    var lyricOffset by mutableStateOf(0.0)
        private set
    /** The line being sung, for the home screen widget and the cover flow. */
    var line by mutableStateOf("")
        private set
    /** Counts changes of the play order that don't change the queue itself. */
    var orderTurn by mutableIntStateOf(0)
        private set
    /** The current song is being decoded and will start in a moment. */
    var preparing by mutableStateOf(false)
        private set
    var problem by mutableStateOf<String?>(null)
    /** A short confirmation, like 已添加到播放队列. */
    var notice by mutableStateOf<String?>(null)

    private lateinit var decoded: Decoded
    /** Songs Android refused to play, which are decoded from then on. */
    private val refused = HashSet<String>()
    /** Done once the last session is back (or there is none). */
    val restored = CompletableDeferred<Unit>()

    val current: Track? get() = queue.getOrNull(index)

    fun init(context: Context) {
        if (initialized) return
        initialized = true
        app = context.applicationContext
        decoded = Decoded(app)
        player = ExoPlayer.Builder(app)
            .setMediaSourceFactory(DefaultMediaSourceFactory(ResolvingDataSource.Factory(DefaultDataSource.Factory(app), decoded)))
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(),
                true,
            )
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_LOCAL)
            .build()
        player.addListener(object : Player.Listener {
            override fun onTimelineChanged(timeline: Timeline, reason: Int) = sync()
            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                sync()
                saveSession()
            }
            override fun onIsPlayingChanged(playing: Boolean) {
                isPlaying = playing
                updateWidget()
                if (!playing) saveSession()
            }
            override fun onShuffleModeEnabledChanged(enabled: Boolean) { shuffle = enabled; orderTurn++ }
            override fun onRepeatModeChanged(mode: Int) { repeatMode = mode }
            override fun onPlayerError(error: PlaybackException) {
                val track = current
                if (track != null && !decodes(track) && Codecs.ready) {
                    // Android can't play it (a rare codec, a damaged header…): decode it like the Mac app does.
                    refused += track.uri
                    val at = player.currentMediaItemIndex
                    val position = player.currentPosition
                    player.replaceMediaItem(at, item(track))
                    player.seekTo(at, position)
                    player.prepare()
                    return
                }
                problem = "这首歌无法播放（${current?.format ?: "未知格式"}），已跳过。"
                if (player.hasNextMediaItem()) {
                    player.seekToNextMediaItem()
                    player.prepare()
                    player.play()
                }
            }
        })
        scope.launch { Library.favorites.collect { updateWidget() } }
        // Covers and photos found online later reach songs already in the queue.
        scope.launch {
            Library.snapshot.collect { snap ->
                if (queue.isEmpty()) return@collect
                val updated = queue.map { t -> snap.byId[t.id]?.takeIf { it.artwork != t.artwork } ?: t }
                if (updated != queue) {
                    updated.forEach { known[it.id] = it }
                    queue = updated
                    updateWidget()
                }
            }
        }
        scope.launch {
            while (isActive) {
                delay(200)
                if (isPlaying) sing()
            }
        }
        scope.launch { decoded.working.collect { preparing = it != null && it == current?.id } }
        scope.launch {
            while (isActive) {
                delay(5000)
                if (isPlaying) saveSession()
            }
        }
        restoreSession()
    }

    private fun sync() {
        val oldId = current?.id
        val count = player.mediaItemCount
        queue = (0 until count).mapNotNull { known[player.getMediaItemAt(it).mediaId] }
        index = if (count == 0) -1 else player.currentMediaItemIndex
        if (current?.id != oldId || (current != null && lyricsStatus == LyricsStatus.Idle)) loadLyrics()
    }

    private fun decodes(t: Track) = Codecs.ready && (t.needsDecoding || t.uri in refused)

    private fun item(t: Track): MediaItem {
        known[t.id] = t
        val builder = MediaItem.Builder().setMediaId(t.id).setUri(if (decodes(t)) decoded.address(t) else Uri.parse(t.uri))
            .setMediaMetadata(
                MediaMetadata.Builder()
                    .setTitle(t.title).setArtist(t.artist).setAlbumTitle(t.album).setAlbumArtist(t.albumArtist)
                    .setTrackNumber(t.trackNumber)
                    .setArtworkUri(t.artwork?.let { Uri.fromFile(File(it)) })
                    .build(),
            )
        if (t.startMs != null && !decodes(t)) {
            builder.setClippingConfiguration(
                MediaItem.ClippingConfiguration.Builder()
                    .setStartPositionMs(t.startMs)
                    .setEndPositionMs(t.endMs ?: C.TIME_END_OF_SOURCE)
                    .build(),
            )
        }
        return builder.build()
    }

    // MARK: Commands

    fun play(tracks: List<Track>, start: Int = 0, shuffled: Boolean = false) {
        if (tracks.isEmpty()) return
        PlaybackService.start(app)
        player.shuffleModeEnabled = shuffled
        val first = if (shuffled) tracks.indices.random() else start.coerceIn(tracks.indices)
        player.setMediaItems(tracks.map(::item), first, 0)
        player.prepare()
        player.play()
    }

    fun toggle() {
        if (player.mediaItemCount == 0) return
        PlaybackService.start(app)
        if (player.playbackState == Player.STATE_IDLE) player.prepare()
        if (player.playbackState == Player.STATE_ENDED) player.seekTo(player.currentMediaItemIndex, 0)
        if (player.isPlaying) player.pause() else player.play()
    }

    fun next() { if (player.hasNextMediaItem()) player.seekToNextMediaItem() }

    /** Back to the start of the song, or to the previous one in the first three seconds. */
    fun previous() {
        if (player.currentPosition > 3000 || !player.hasPreviousMediaItem()) player.seekTo(0) else player.seekToPreviousMediaItem()
    }

    fun seek(ms: Long) = player.seekTo(ms.coerceAtLeast(0))

    fun jump(queueIndex: Int) {
        if (queueIndex in 0 until player.mediaItemCount) {
            player.seekTo(queueIndex, 0)
            player.play()
        }
    }

    fun playNext(tracks: List<Track>) = insert(tracks, last = false)

    fun addToQueue(tracks: List<Track>) = insert(tracks, last = true)

    private fun insert(tracks: List<Track>, last: Boolean) {
        if (player.mediaItemCount == 0) return play(tracks)
        val songs = tracks.filter { it.id != current?.id }
        if (songs.isEmpty()) return
        // A song waits in the queue only once: asking again moves it.
        val wanted = songs.map { it.id }.toSet()
        for (i in player.mediaItemCount - 1 downTo 0) {
            if (i != player.currentMediaItemIndex && player.getMediaItemAt(i).mediaId in wanted) player.removeMediaItem(i)
        }
        val order = playOrder().toMutableList()
        val at = if (last) player.mediaItemCount else player.currentMediaItemIndex + 1
        player.addMediaItems(at, songs.map(::item))
        // Android would mix them into the shuffled songs somewhere: put them where they were asked for.
        val moved = order.map { if (it >= at) it + songs.size else it }.toMutableList()
        moved.addAll(if (last) moved.size else moved.indexOf(player.currentMediaItemIndex) + 1, songs.indices.map { at + it })
        setOrder(moved)
        val many = songs.size > 1
        notice = if (last) (if (many) "已添加 ${songs.size} 首歌曲到播放队列" else "已添加到播放队列")
            else (if (many) "${songs.size} 首歌曲将接着播放" else "将在下一首播放")
    }

    /** All queue indices in the order they play. */
    private fun playOrder(): List<Int> {
        val timeline = player.currentTimeline
        val result = mutableListOf<Int>()
        var i = timeline.getFirstWindowIndex(player.shuffleModeEnabled)
        while (i != C.INDEX_UNSET) {
            result += i
            i = timeline.getNextWindowIndex(i, Player.REPEAT_MODE_OFF, player.shuffleModeEnabled)
        }
        return result
    }

    private fun setOrder(order: List<Int>) {
        if (player.shuffleModeEnabled) player.setShuffleOrder(ShuffleOrder.DefaultShuffleOrder(order.toIntArray(), System.nanoTime()))
        orderTurn++
        saveSession()
    }

    fun remove(queueIndex: Int) {
        if (queueIndex in 0 until player.mediaItemCount && queueIndex != player.currentMediaItemIndex) {
            player.removeMediaItem(queueIndex)
            saveSession()
        }
    }

    /** Drag to reorder the songs still to come; places are counted from the next song. */
    fun moveUpcoming(from: Int, to: Int) {
        val upcoming = upNext()
        if (from !in upcoming.indices || to !in upcoming.indices || from == to) return
        if (player.shuffleModeEnabled) {
            val order = playOrder().toMutableList()
            val first = order.indexOf(player.currentMediaItemIndex) + 1
            order.add(first + to, order.removeAt(first + from))
            setOrder(order)
        } else {
            player.moveMediaItem(upcoming[from], upcoming[to])
            saveSession()
            orderTurn++
        }
    }

    fun clearUpcoming() {
        val now = player.currentMediaItemIndex
        if (now !in 0 until player.mediaItemCount) return
        if (!player.shuffleModeEnabled) {
            player.removeMediaItems(now + 1, player.mediaItemCount)
            saveSession()
            return
        }
        // Keep the playing MediaItem in place. Reinsert its predecessors in playback order.
        val history = previousIndices(playOrder(), now).map { player.getMediaItemAt(it) }
        player.removeMediaItems(now + 1, player.mediaItemCount)
        player.removeMediaItems(0, now)
        if (history.isNotEmpty()) player.addMediaItems(0, history)
        setOrder((0..history.size).toList())
    }

    fun toggleShuffle() { player.shuffleModeEnabled = !player.shuffleModeEnabled }

    fun cycleRepeat() {
        player.repeatMode = when (player.repeatMode) {
            Player.REPEAT_MODE_OFF -> Player.REPEAT_MODE_ALL
            Player.REPEAT_MODE_ALL -> Player.REPEAT_MODE_ONE
            else -> Player.REPEAT_MODE_OFF
        }
    }

    /** Queue indices of the songs still to come, in the order they will play (shuffle included). */
    fun upNext(): List<Int> {
        val timeline = player.currentTimeline
        if (timeline.isEmpty || index < 0) return emptyList()
        val result = mutableListOf<Int>()
        var i = timeline.getNextWindowIndex(index, Player.REPEAT_MODE_OFF, player.shuffleModeEnabled)
        while (i != C.INDEX_UNSET && result.size < 500) {
            result += i
            i = timeline.getNextWindowIndex(i, Player.REPEAT_MODE_OFF, player.shuffleModeEnabled)
        }
        return result
    }

    // MARK: Lyrics

    private fun loadLyrics() {
        lyricsJob?.cancel()
        val track = current
        lyrics = null
        line = ""
        updateWidget()
        if (track == null) {
            lyricsStatus = LyricsStatus.Idle
            return
        }
        lyricOffset = LyricsStore.offset(track.id)
        lyricsStatus = LyricsStatus.Loading
        lyricsJob = scope.launch {
            val local = LyricsStore.local(track)
            if (local != null) {
                lyrics = local
                lyricsStatus = LyricsStatus.Ready
                lookAhead()
                return@launch
            }
            lyricsStatus = if (Prefs.autoLyrics.value) LyricsStatus.Searching else LyricsStatus.Missing
            val found = LyricsStore.online(track)
            if (current?.id != track.id) return@launch
            lyrics = found
            lyricsStatus = if (found != null) LyricsStatus.Ready else LyricsStatus.Missing
            lookAhead()
        }
    }

    /** The next song's lyrics are looked up ahead of time. */
    private suspend fun lookAhead() {
        val next = upNext().firstOrNull()?.let { queue.getOrNull(it) } ?: return
        if (Prefs.autoLyrics.value && LyricsStore.local(next) == null) LyricsStore.online(next)
    }

    /** Index of the line being sung, with this song's own timing; -1 before the first. */
    fun activeLine(positionMs: Long = player.currentPosition): Int = lyrics?.index(positionMs / 1000.0 - lyricOffset) ?: -1

    private fun sing() {
        val words = lyrics?.takeIf { it.synced } ?: return
        val text = words.lines.getOrNull(activeLine())?.text?.substringBefore('\n') ?: ""
        if (text != line) {
            line = text
            updateWidget()
        }
    }

    /** 调整歌词时间: later (or, below zero, earlier) by this many seconds, up to a minute; 0 puts it back. */
    fun adjustLyrics(delta: Double) {
        val track = current ?: return
        lyricOffset = if (delta == 0.0) 0.0 else (Math.round((lyricOffset + delta) * 10) / 10.0).coerceIn(-60.0, 60.0)
        LyricsStore.setOffset(track.id, lyricOffset)
    }

    fun updateWidget() {
        val track = current ?: return
        MusicWidget.show(app, WidgetState(track.title, track.artist, track.artwork, isPlaying, track.id in Library.favorites.value, line))
    }

    /** Lyrics picked by hand: kept for this song from now on. */
    fun useLyrics(track: Track, value: Lyrics) {
        LyricsStore.forget(track.id)
        LyricsStore.keep(track.id, value)
        if (current?.id == track.id) {
            lyricsJob?.cancel()
            lyricOffset = 0.0
            lyrics = value
            line = ""
            updateWidget()
            lyricsStatus = LyricsStatus.Ready
        }
    }

    fun clearLyrics(track: Track) {
        LyricsStore.forget(track.id)
        if (current?.id == track.id) loadLyrics()
    }

    fun retryLyrics(manual: Boolean = true) {
        val track = current ?: return
        if (!manual) {
            if (lyrics == null) loadLyrics()
            return
        }
        if (!Prefs.autoLyrics.value) {
            notice = "请先在设置中开启自动搜索歌词"
            return
        }
        lyricsJob?.cancel()
        lyricsJob = scope.launch {
            lyricsStatus = LyricsStatus.Searching
            val found = LyricsStore.online(track, retry = true)
            if (!isActive || current?.id != track.id) return@launch
            if (found != null) {
                lyrics = found
                line = ""
                updateWidget()
            } else {
                notice = "未找到匹配的歌词"
                if (lyrics == null) lyrics = LyricsStore.local(track)
            }
            lyricsStatus = if (lyrics == null) LyricsStatus.Missing else LyricsStatus.Ready
        }
    }

    // MARK: Last session

    private fun saveSession() {
        if (!initialized) return
        val ids = JSONArray(queue.map { it.id })
        Prefs.putString("session.queue", ids.toString())
        Prefs.putLong("session.index", index.toLong())
        Prefs.putLong("session.position", player.currentPosition)
    }

    private fun restoreSession() {
        val raw = Prefs.string("session.queue")
        if (!Prefs.resumeLastTrack.value || raw == null) {
            restored.complete(Unit)
            return
        }
        scope.launch {
            Library.loaded.first { it }
            // The songs are grouped a moment after they are loaded.
            val byId = kotlinx.coroutines.withTimeoutOrNull(3000) { Library.snapshot.first { it.tracks.isNotEmpty() } }?.byId ?: emptyMap()
            val ids = runCatching { JSONArray(raw) }.getOrNull() ?: return@launch
            val savedIndex = Prefs.long("session.index").toInt()
            val savedId = ids.optString(savedIndex)
            val tracks = (0 until ids.length()).mapNotNull { byId[ids.optString(it)] }
            if (tracks.isEmpty() || player.mediaItemCount > 0) return@launch
            val start = tracks.indexOfFirst { it.id == savedId }.coerceAtLeast(0)
            // A song that had played to its end starts again, instead of ending at once.
            val position = tracks[start].let { t ->
                Prefs.long("session.position").takeIf { t.id == savedId && (t.durationMs <= 0 || it < t.durationMs - 1500) } ?: 0L
            }
            player.setMediaItems(tracks.map(::item), start, position)
            player.prepare()
        }.invokeOnCompletion { restored.complete(Unit) }
    }
}
