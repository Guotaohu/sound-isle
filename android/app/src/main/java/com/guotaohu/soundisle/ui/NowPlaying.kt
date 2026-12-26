package com.guotaohu.soundisle.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animate
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.DragHandle
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.Fullscreen
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.Repeat
import androidx.compose.material.icons.rounded.RepeatOne
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material.icons.rounded.SpeakerGroup
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.toMutableStateList
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import androidx.media3.common.Player
import androidx.mediarouter.app.SystemOutputSwitcherDialogController
import com.guotaohu.soundisle.Prefs
import com.guotaohu.soundisle.core.clock
import com.guotaohu.soundisle.library.Library
import com.guotaohu.soundisle.library.Track
import com.guotaohu.soundisle.library.shareSong
import com.guotaohu.soundisle.playback.Playback
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Where the song is, in milliseconds, read every frame while playing (for lyrics) or a few times a second. */
@Composable
fun rememberPosition(everyFrame: Boolean = false): State<Long> = produceState(Playback.player.currentPosition, Playback.isPlaying, Playback.index) {
    value = Playback.player.currentPosition
    while (true) {
        if (everyFrame && Playback.isPlaying) withFrameMillis { } else delay(if (Playback.isPlaying) 200 else 500)
        value = Playback.player.currentPosition
    }
}

private fun durationOf(): Long {
    val d = Playback.player.duration
    return if (d > 0) d else Playback.current?.durationMs ?: 0
}

/** The bar at the bottom of every page: cover, song, play / pause, next. Tap or swipe up for 正在播放. */
@Composable
fun MiniPlayer(onOpen: () -> Unit) {
    val track = Playback.current ?: return
    val position by rememberPosition()
    val look by rememberCoverLook(track.artwork)
    val tint by animateColorAsState(if (Prefs.coverTint.value) look.ground else Color(0xFF1A1817), tween(700), label = "mini")
    val shape = RoundedCornerShape(18.dp)
    Box(
        Modifier
            .padding(start = 10.dp, end = 10.dp, top = 8.dp, bottom = 14.dp)
            .fillMaxWidth()
            .shadow(18.dp, shape, ambientColor = Color.Black, spotColor = Color.Black)
            .clip(shape)
            .background(Color(0xFF242120).copy(alpha = 0.96f))
            .background(tint.copy(alpha = 0.55f))
            .border(1.dp, Color.White.copy(alpha = 0.09f), shape)
            // Swipe up opens 正在播放, but only a deliberate swipe: at least 56 dp, counted when the finger lifts,
            // so a brush on the way to the system's home gesture or while scrolling the list doesn't open it.
            .pointerInput(Unit) {
                var travelled = 0f
                detectVerticalDragGestures(
                    onDragStart = { travelled = 0f },
                    onDragEnd = { if (travelled < -56.dp.toPx()) onOpen() },
                    onDragCancel = { travelled = 0f },
                    onVerticalDrag = { change, drag -> change.consume(); travelled += drag },
                )
            }
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null, onClick = onOpen)
            .semantics { contentDescription = "迷你播放器" },
    ) {
        Row(Modifier.padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Cover(track.artwork, Modifier.size(46.dp), radius = 8.dp)
            Spacer(Modifier.width(12.dp))
            AnimatedContent(targetState = track, transitionSpec = { fadeIn(tween(260)).togetherWith(fadeOut(tween(180))) },
                modifier = Modifier.weight(1f), label = "miniTrack") { t ->
                Column {
                    Text(t.title, color = Palette.text, fontSize = 15.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(t.artist, color = Palette.secondary, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            GlyphButton(if (Playback.isPlaying) Glyphs.Pause else Glyphs.Play, size = 24) { Playback.toggle() }
            GlyphButton(Glyphs.Forward, size = 24, enabled = Playback.player.hasNextMediaItem()) { Playback.next() }
        }
        val duration = durationOf()
        val fraction = if (duration > 0) (position.toFloat() / duration).coerceIn(0f, 1f) else 0f
        Box(Modifier.align(Alignment.BottomStart).padding(horizontal = 18.dp).fillMaxWidth().height(2.dp)) {
            Box(Modifier.fillMaxWidth(fraction).fillMaxHeight().clip(RoundedCornerShape(1.dp)).background(Palette.accent.copy(alpha = 0.55f)))
        }
    }
}

private enum class Pane { Cover, Lyrics, Queue }

/** 正在播放: big cover, or the lyrics, or the queue; controls below. Swipe down to close. */
@Composable
fun NowPlayingScreen(onClose: () -> Unit, onImmersive: () -> Unit, onAlbum: (String) -> Unit, onArtist: (String) -> Unit) {
    val track = Playback.current ?: return
    var pane by rememberSaveable { mutableStateOf(Pane.Cover) }
    val context = LocalContext.current
    val favorites by Library.favorites.collectAsState()
    var offsetY by remember { mutableFloatStateOf(0f) }
    var rebound by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }
    val scope = rememberCoroutineScope()
    val density = LocalDensity.current.density
    // Keep pointer coordinates on the stationary parent, outside the translated layer.
    val headerBottom = WindowInsets.statusBars.getTop(LocalDensity.current) + (44 + 54 + 16) * density
    var pulling by remember { mutableStateOf(false) }
    val dragState = rememberDraggableState { delta ->
        if (!pulling) return@rememberDraggableState
        offsetY = (offsetY + delta).coerceAtLeast(0f)
    }
    val pullDown = Modifier.draggable(
        state = dragState,
        orientation = Orientation.Vertical,
        onDragStarted = { start ->
            pulling = pane == Pane.Cover || start.y <= headerBottom + offsetY
            if (pulling) rebound?.cancel()
        },
        onDragStopped = { velocity ->
            if (!pulling) return@draggable
            pulling = false
            if (shouldCollapse(offsetY / density, velocity / density)) {
                // AppRoot slides the sheet out from its current position. Never spring back during exit.
                onClose()
            } else if (offsetY > 0f) {
                rebound = scope.launch {
                    animate(offsetY, 0f, initialVelocity = velocity.coerceAtMost(0f),
                        animationSpec = spring(dampingRatio = 1f, stiffness = 420f)) { value, _ ->
                        offsetY = value.coerceAtLeast(0f)
                    }
                }
            }
        },
    )
    val rounded = remember { RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp) }
    Box(
        Modifier.fillMaxSize()
            .then(pullDown)
            .graphicsLayer {
                translationY = offsetY
                shape = rounded
                clip = offsetY > 0f
            },
    ) {
        CoverBackground(track.artwork, flowing = false)
        Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = 24.dp)) {
            Box(Modifier.fillMaxWidth().height(44.dp), contentAlignment = Alignment.Center) {
                Box(Modifier.size(width = 38.dp, height = 5.dp).clip(RoundedCornerShape(3.dp)).background(Color.White.copy(alpha = 0.28f)))
                GlyphButton(Icons.Rounded.KeyboardArrowDown, size = 28, tint = Palette.secondary, modifier = Modifier.align(Alignment.CenterStart),
                    description = "收起") { onClose() }
            }

            // Main area: cover, lyrics or queue.
            Box(Modifier.weight(1f).fillMaxWidth()) {
                AnimatedContent(targetState = pane, transitionSpec = { fadeIn(tween(320)).togetherWith(fadeOut(tween(220))) }, label = "pane") { p ->
                    when (p) {
                        Pane.Cover -> BigCover(track.artwork)
                        Pane.Lyrics -> Column(Modifier.fillMaxSize()) {
                            SmallHeader()
                            LyricsPane(Modifier.weight(1f), Prefs.lyricSize.floatValue)
                        }
                        Pane.Queue -> Column(Modifier.fillMaxSize()) {
                            SmallHeader()
                            QueueList(Modifier.weight(1f))
                        }
                    }
                }
            }

            if (pane == Pane.Cover) {
                Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(track.title, color = Palette.text, fontSize = 21.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(track.artist, color = Palette.secondary, fontSize = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.clickable { onArtist(track.artistId) })
                    }
                    val fav = track.id in favorites
                    GlyphButton(if (fav) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder, size = 22,
                        tint = if (fav) Palette.accent else Palette.secondary) { Library.toggleFavorite(track.id) }
                    MoreMenu(track, favorites, onAlbum, onArtist)
                }
            }
            Spacer(Modifier.height(14.dp))
            ProgressBar()
            if (Playback.preparing) {
                Text("正在解码 ${track.format}…", color = Palette.secondary, fontSize = 12.sp, modifier = Modifier.align(Alignment.CenterHorizontally))
            }
            Spacer(Modifier.height(8.dp))
            Transport()
            Spacer(Modifier.height(10.dp))
            Row(Modifier.fillMaxWidth().padding(bottom = 6.dp), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                val lyricsTint by animateColorAsState(if (pane == Pane.Lyrics) Palette.text else Palette.tertiary, label = "l")
                GlyphButton(Glyphs.Lyrics, size = 22, tint = lyricsTint, description = "歌词") {
                    pane = if (pane == Pane.Lyrics) Pane.Cover else Pane.Lyrics
                }
                GlyphButton(Icons.Rounded.Shuffle, size = 22, tint = if (Playback.shuffle) Palette.text else Palette.tertiary,
                    description = "随机播放") { Playback.toggleShuffle() }
                GlyphButton(if (Playback.repeatMode == Player.REPEAT_MODE_ONE) Icons.Rounded.RepeatOne else Icons.Rounded.Repeat, size = 22,
                    tint = if (Playback.repeatMode != Player.REPEAT_MODE_OFF) Palette.text else Palette.tertiary, description = "重复") { Playback.cycleRepeat() }
                GlyphButton(Icons.Rounded.SpeakerGroup, size = 22, tint = Palette.tertiary, description = "选择播放设备") {
                    if (!SystemOutputSwitcherDialogController.showDialog(context)) Playback.notice = "这部手机不能从这里切换播放设备。"
                }
                GlyphButton(Icons.Rounded.Fullscreen, size = 24, tint = Palette.tertiary, description = "沉浸歌词") { onImmersive() }
                val queueTint by animateColorAsState(if (pane == Pane.Queue) Palette.text else Palette.tertiary, label = "q")
                GlyphButton(Icons.AutoMirrored.Rounded.QueueMusic, size = 22, tint = queueTint, description = "播放队列") {
                    pane = if (pane == Pane.Queue) Pane.Cover else Pane.Queue
                }
            }
        }
    }
}

/** The cover shrinks a little while paused, like a record set down. */
@Composable
private fun BigCover(artwork: String?) {
    val scale by animateFloatAsState(if (Playback.isPlaying) 1f else 0.84f, spring(dampingRatio = 0.72f, stiffness = 220f), label = "cover")
    BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        val side = if (maxWidth < maxHeight) maxWidth else maxHeight
        val shadow by animateDpAsState(if (Playback.isPlaying) 30.dp else 12.dp, tween(500), label = "shadow")
        Box(
            Modifier
                .size(side)
                .graphicsLayer { scaleX = scale; scaleY = scale }
                .shadow(shadow, RoundedCornerShape(14.dp), ambientColor = Color.Black, spotColor = Color.Black),
        ) {
            Cover(artwork, Modifier.fillMaxSize(), radius = 14.dp)
        }
    }
}

@Composable
private fun SmallHeader() {
    val track = Playback.current ?: return
    Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Cover(track.artwork, Modifier.size(54.dp), radius = 8.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(track.title, color = Palette.text, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(track.artist, color = Palette.secondary, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
private fun MoreMenu(track: Track, favorites: Set<String>, onAlbum: (String) -> Unit, onArtist: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    Box {
        GlyphButton(Icons.Rounded.MoreHoriz, size = 22, tint = Palette.secondary, description = "更多") { open = true }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            songActions(track, favorites, onAlbum, onArtist) { scope.launch { shareSong(context, track) } }.drop(2).forEach { action ->
                DropdownMenuItem(text = { Text(action.label) }, onClick = { open = false; action.run() })
            }
        }
    }
}

/** A thin line that thickens while dragged, with the times underneath. */
@Composable
fun ProgressBar(light: Boolean = false) {
    val position by rememberPosition()
    val duration = durationOf()
    var dragging by remember { mutableStateOf(false) }
    var dragFraction by remember { mutableFloatStateOf(0f) }
    val fraction = if (dragging) dragFraction else if (duration > 0) (position.toFloat() / duration).coerceIn(0f, 1f) else 0f
    val thickness by animateDpAsState(if (dragging) 8.dp else 4.dp, tween(160), label = "bar")
    Column(Modifier.fillMaxWidth()) {
        Box(
            Modifier
                .fillMaxWidth()
                .height(24.dp)
                .pointerInput(duration) {
                    detectTapGestures { offset ->
                        if (duration > 0) Playback.seek((offset.x / size.width * duration).toLong())
                    }
                }
                .pointerInput(duration) {
                    detectHorizontalDragGestures(
                        onDragStart = { offset -> dragging = true; dragFraction = (offset.x / size.width).coerceIn(0f, 1f) },
                        onDragEnd = { if (duration > 0) Playback.seek((dragFraction * duration).toLong()); dragging = false },
                        onDragCancel = { dragging = false },
                        onHorizontalDrag = { change, _ -> change.consume(); dragFraction = (change.position.x / size.width).coerceIn(0f, 1f) },
                    )
                },
            contentAlignment = Alignment.CenterStart,
        ) {
            Box(Modifier.fillMaxWidth().height(thickness).clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = if (light) 0.14f else 0.18f)))
            Box(Modifier.fillMaxWidth(fraction).height(thickness).clip(RoundedCornerShape(50)).background(Palette.accent.copy(alpha = if (dragging) 1f else 0.85f)))
        }
        Row(Modifier.fillMaxWidth()) {
            val shown = if (dragging) (dragFraction * duration).toLong() else position
            Text(clock(shown / 1000.0), color = Palette.tertiary, fontSize = 12.sp)
            Spacer(Modifier.weight(1f))
            Text("-" + clock((duration - shown).coerceAtLeast(0) / 1000.0), color = Palette.tertiary, fontSize = 12.sp)
        }
    }
}

@Composable
fun Transport(compact: Boolean = false) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly, verticalAlignment = Alignment.CenterVertically) {
        GlyphButton(Glyphs.Backward, size = if (compact) 26 else 34, description = "上一首") { Playback.previous() }
        AnimatedContent(
            targetState = Playback.isPlaying,
            transitionSpec = { (fadeIn(tween(160))).togetherWith(fadeOut(tween(120))) },
            label = "playPause",
        ) { playing ->
            GlyphButton(if (playing) Glyphs.Pause else Glyphs.Play, size = if (compact) 34 else 46, description = if (playing) "暂停" else "播放") {
                Playback.toggle()
            }
        }
        GlyphButton(Glyphs.Forward, size = if (compact) 26 else 34, enabled = Playback.player.hasNextMediaItem(), description = "下一首") { Playback.next() }
    }
}

private val QueueRow = 58.dp

/** 接下来: the songs still to come, in the order they will play. Drag the handle to change it. */
@Composable
private fun QueueList(modifier: Modifier) {
    val queue = Playback.queue
    // Made anew whenever the queue changes, even if the same places come next.
    val shown = remember(queue, Playback.index, Playback.shuffle, Playback.orderTurn) { Playback.upNext().toMutableStateList() }
    val list = rememberLazyListState()
    var dragged by remember { mutableStateOf<Int?>(null) }
    var origin by remember { mutableIntStateOf(0) }
    var pull by remember { mutableFloatStateOf(0f) }
    val view = LocalView.current
    val row = with(LocalDensity.current) { QueueRow.toPx() }
    Column(modifier) {
        Row(Modifier.fillMaxWidth().height(44.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(if (shown.isEmpty()) "接下来" else "接下来 · ${shown.size} 首", color = Palette.text, fontSize = 17.sp, fontWeight = FontWeight.SemiBold,
                modifier = Modifier.weight(1f))
            if (shown.isNotEmpty()) Text("清空", color = Palette.secondary, fontSize = 14.sp, modifier = Modifier.clickable { Playback.clearUpcoming() }.padding(8.dp))
        }
        if (shown.isEmpty()) {
            Text("这首播完就结束了。\n长按歌曲，可以选「下一首播放」或「添加到播放队列」。", color = Palette.tertiary, fontSize = 14.sp, lineHeight = 22.sp)
            return@Column
        }
        LazyColumn(Modifier.fillMaxSize(), state = list) {
            items(shown, key = { it.toString() + "#" + queue.getOrNull(it)?.id }) { i ->
                val t = queue.getOrNull(i) ?: return@items
                val held = dragged == i
                Row(
                    (if (held) Modifier.zIndex(1f).graphicsLayer { translationY = pull } else Modifier.animateItem())
                        .fillMaxWidth().height(QueueRow)
                        .background(if (held) Color(0xFF2A2725) else Color.Transparent, RoundedCornerShape(10.dp))
                        .clickable { Playback.jump(i) },
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Cover(t.artwork, Modifier.size(42.dp), radius = 6.dp)
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(t.title, color = Palette.text, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(t.artist, color = Palette.secondary, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    GlyphButton(Icons.Rounded.Close, size = 18, tint = Palette.tertiary, description = "移出队列") { Playback.remove(i) }
                    Icon(Icons.Rounded.DragHandle, "拖动排序", tint = Palette.tertiary, modifier = Modifier.size(22.dp).pointerInput(shown) {
                        fun drop() {
                            val to = shown.indexOf(i)
                            dragged = null
                            pull = 0f
                            if (to >= 0) Playback.moveUpcoming(origin, to)
                        }
                        detectVerticalDragGestures(
                            onDragStart = { dragged = i; origin = shown.indexOf(i); pull = 0f; tick(view) },
                            onDragEnd = { drop() },
                            onDragCancel = { drop() },
                            onVerticalDrag = { change, amount ->
                                change.consume()
                                pull += amount
                                val at = shown.indexOf(i)
                                val to = (at + (pull / row).roundToInt()).coerceIn(shown.indices)
                                if (at >= 0 && to != at) {
                                    // Without this the list would scroll along with its first song.
                                    list.requestScrollToItem(list.firstVisibleItemIndex, list.firstVisibleItemScrollOffset)
                                    shown.add(to, shown.removeAt(at))
                                    pull -= (to - at) * row
                                    tick(view)
                                }
                            },
                        )
                    })
                }
            }
        }
    }
}

/** A short note at the top of the screen. */
@Composable
fun Toast(text: String) {
    Box(
        Modifier
            .statusBarsPadding()
            .padding(top = 12.dp, start = 24.dp, end = 24.dp)
            .clip(RoundedCornerShape(50))
            .background(Color(0xFF2A2725).copy(alpha = 0.96f))
            .border(1.dp, Palette.hairline, RoundedCornerShape(50))
            .padding(horizontal = 18.dp, vertical = 10.dp),
    ) {
        Text(text, color = Palette.text, fontSize = 14.sp)
    }
}

/** Keeps a composable's last value around a moment so quick flickers don't show. */
@Composable
fun <T> debounced(value: T, ms: Long = 300): T {
    var shown by remember { mutableStateOf(value) }
    LaunchedEffect(value) { delay(ms); shown = value }
    return shown
}
