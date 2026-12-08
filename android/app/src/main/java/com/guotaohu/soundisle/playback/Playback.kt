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
import androidx.media3.exoplayer.ExoPlayer
import com.guotaohu.soundisle.Prefs
import com.guotaohu.soundisle.core.Lyrics
import com.guotaohu.soundisle.library.Library
import com.guotaohu.soundisle.library.LyricsStore
import com.guotaohu.soundisle.library.Track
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
    var problem by mutableStateOf<String?>(null)

    val current: Track? get() = queue.getOrNull(index)

    fun init(context: Context) {
        if (initialized) return
        initialized = true
        app = context.applicationContext
        player = ExoPlayer.Builder(app)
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
                if (!playing) saveSession()
            }
            override fun onShuffleModeEnabledChanged(enabled: Boolean) { shuffle = enabled }
            override fun onRepeatModeChanged(mode: Int) { repeatMode = mode }
            override fun onPlayerError(error: PlaybackException) {
                problem = "这首歌无法播放（${current?.format ?: "未知格式"}），已跳过。"
                if (player.hasNextMediaItem()) {
                    player.seekToNextMediaItem()
                    player.prepare()
                    player.play()
                }
            }
        })
        // Covers and photos found online later reach songs already in the queue.
        scope.launch {
            Library.snapshot.collect { snap ->
                if (queue.isEmpty()) return@collect
                val updated = queue.map { t -> snap.byId[t.id]?.takeIf { it.artwork != t.artwork } ?: t }
                if (updated != queue) {
                    updated.forEach { known[it.id] = it }
                    queue = updated
                }
            }
        }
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

    private fun item(t: Track): MediaItem {
        known[t.id] = t
        val builder = MediaItem.Builder().setMediaId(t.id).setUri(t.uri)
            .setMediaMetadata(
                MediaMetadata.Builder()
                    .setTitle(t.title).setArtist(t.artist).setAlbumTitle(t.album).setAlbumArtist(t.albumArtist)
                    .setTrackNumber(t.trackNumber)
                    .setArtworkUri(t.artwork?.let { Uri.fromFile(File(it)) })
                    .build(),
            )
        if (t.startMs != null) {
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

    fun playNext(track: Track) {
        if (player.mediaItemCount == 0) return play(listOf(track))
        player.addMediaItem(player.currentMediaItemIndex + 1, item(track))
    }

    fun addToQueue(track: Track) {
        if (player.mediaItemCount == 0) return play(listOf(track))
        player.addMediaItem(item(track))
    }

    fun remove(queueIndex: Int) {
        if (queueIndex in 0 until player.mediaItemCount && queueIndex != player.currentMediaItemIndex) player.removeMediaItem(queueIndex)
    }

    fun move(from: Int, to: Int) {
        val count = player.mediaItemCount
        if (from in 0 until count && to in 0 until count) player.moveMediaItem(from, to)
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
        if (track == null) {
            lyricsStatus = LyricsStatus.Idle
            return
        }
        lyricsStatus = LyricsStatus.Loading
        lyricsJob = scope.launch {
            val local = LyricsStore.local(track)
            if (local != null) {
                lyrics = local
                lyricsStatus = LyricsStatus.Ready
                return@launch
            }
            lyricsStatus = if (Prefs.autoLyrics.value) LyricsStatus.Searching else LyricsStatus.Missing
            val found = LyricsStore.online(track)
            if (current?.id != track.id) return@launch
            lyrics = found
            lyricsStatus = if (found != null) LyricsStatus.Ready else LyricsStatus.Missing
        }
    }

    /** Lyrics picked by hand: kept for this song from now on. */
    fun useLyrics(track: Track, value: Lyrics) {
        LyricsStore.keep(track.id, value)
        if (current?.id == track.id) {
            lyricsJob?.cancel()
            lyrics = value
            lyricsStatus = LyricsStatus.Ready
        }
    }

    fun clearLyrics(track: Track) {
        LyricsStore.forget(track.id)
        if (current?.id == track.id) loadLyrics()
    }

    fun retryLyrics() {
        current?.let { LyricsStore.forget(it.id) }
        loadLyrics()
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
        if (!Prefs.resumeLastTrack.value) return
        val raw = Prefs.string("session.queue") ?: return
        scope.launch {
            Library.loaded.first { it }
            val byId = Library.snapshot.value.byId
            val ids = runCatching { JSONArray(raw) }.getOrNull() ?: return@launch
            val savedIndex = Prefs.long("session.index").toInt()
            val savedId = ids.optString(savedIndex)
            val tracks = (0 until ids.length()).mapNotNull { byId[ids.getString(it)] }
            if (tracks.isEmpty() || player.mediaItemCount > 0) return@launch
            val start = tracks.indexOfFirst { it.id == savedId }.coerceAtLeast(0)
            val position = if (tracks.getOrNull(start)?.id == savedId) Prefs.long("session.position") else 0L
            player.setMediaItems(tracks.map(::item), start, position)
            player.prepare()
        }
    }
}
