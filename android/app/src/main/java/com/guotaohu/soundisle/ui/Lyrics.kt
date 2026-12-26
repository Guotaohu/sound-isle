package com.guotaohu.soundisle.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.guotaohu.soundisle.Prefs
import com.guotaohu.soundisle.core.Lyrics
import com.guotaohu.soundisle.core.clock
import com.guotaohu.soundisle.library.LyricsStore
import com.guotaohu.soundisle.library.Track
import com.guotaohu.soundisle.net.LyricCandidate
import com.guotaohu.soundisle.net.MusicServices
import com.guotaohu.soundisle.playback.LyricsStatus
import com.guotaohu.soundisle.playback.Playback
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.isActive
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The background of 正在播放 and 沉浸歌词: soft colour fields from the cover on a dark ground.
 * With [flowing], the fields drift slowly (设置 → 沉浸歌词的背景缓慢流动). When paused, the picture sinks:
 * darker, paler, slower (设置 → 暂停时画面沉下去).
 */
@Composable
fun CoverBackground(artwork: String?, flowing: Boolean) {
    val tint = Prefs.coverTint.value
    val look by rememberCoverLook(if (tint) artwork else null)
    val ground by animateColorAsState(look.ground, tween(900), label = "bgGround")
    val sunk = Prefs.pauseDim.value && !Playback.isPlaying
    val dim by animateFloatAsState(if (sunk) 1f else 0f, tween(1400), label = "dim")
    val flow = flowing && Prefs.flowingBackground.value
    val speed by animateFloatAsState(if (!flow) 0f else if (sunk) 0.25f else 1f, tween(1600), label = "speed")
    var phase by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(flow) {
        if (!flow) return@LaunchedEffect
        var last = 0L
        while (true) {
            withFrameNanos { now ->
                if (last != 0L) phase += (now - last) / 1_000_000_000f * speed
                last = now
            }
        }
    }

    Box(Modifier.fillMaxSize().background(ground)) {
        Crossfade(targetState = look.wash, animationSpec = tween(900), label = "wash") { wash ->
            if (wash != null) {
                val image = remember(wash) { wash.asImageBitmap() }
                val filter = remember(dim) { ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(1f - 0.45f * dim) }) }
                // Each layer is a square as wide as the screen's diagonal (plus a margin), so however it turns
                // or drifts it always covers the whole screen: no edge, and no dark ground showing through.
                BoxWithConstraints(Modifier.fillMaxSize().clipToBounds(), contentAlignment = Alignment.Center) {
                    val side = sqrt(maxWidth.value * maxWidth.value + maxHeight.value * maxHeight.value).dp * 1.3f
                    Image(
                        image, null, contentScale = ContentScale.FillBounds, filterQuality = FilterQuality.High, colorFilter = filter,
                        modifier = Modifier.requiredSize(side).graphicsLayer {
                            val s = 1f + 0.05f * sin(phase * 0.11f)
                            scaleX = s; scaleY = s
                            rotationZ = phase * 1.2f
                            translationX = sin(phase * 0.07f) * size.width * 0.03f
                            translationY = cos(phase * 0.09f) * size.height * 0.03f
                            alpha = 0.6f
                        },
                    )
                    Image(
                        image, null, contentScale = ContentScale.FillBounds, filterQuality = FilterQuality.High, colorFilter = filter,
                        modifier = Modifier.requiredSize(side).graphicsLayer {
                            val s = 1.08f + 0.05f * cos(phase * 0.09f)
                            scaleX = -s; scaleY = s
                            rotationZ = 140f - phase * 0.9f
                            translationX = cos(phase * 0.06f) * size.width * 0.03f
                            translationY = sin(phase * 0.08f) * size.height * 0.03f
                            alpha = 0.35f
                        },
                    )
                }
            }
        }
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.5f + 0.2f * dim)))
    }
}

/** Synced lyrics scrolling line by line, plain text, or what to do when there are none. */
@Composable
fun LyricsPane(modifier: Modifier, fontSize: Float, immersive: Boolean = false) {
    val track = Playback.current ?: return
    val lyrics = Playback.lyrics
    var searching by remember { mutableStateOf(false) }
    var timing by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) scope.launch {
            val found = withContext(Dispatchers.IO) { LyricsStore.read(uri) }
            if (found != null) Playback.useLyrics(track, found) else Playback.notice = "这个文件里没有歌词。"
        }
    }
    // .lrc has no type of its own on many phones, so every file can be picked.
    val import = { picker.launch(arrayOf("*/*")) }
    Box(modifier.fillMaxWidth()) {
        when {
            lyrics == null -> Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally) {
                when (Playback.lyricsStatus) {
                    LyricsStatus.Searching -> {
                        CircularProgressIndicator(Modifier.size(22.dp), color = Palette.secondary, strokeWidth = 2.dp)
                        Spacer(Modifier.height(12.dp))
                        Text("正在查找歌词…", color = Palette.secondary, fontSize = 15.sp)
                    }
                    LyricsStatus.Missing -> {
                        Text("没有找到歌词", color = Palette.secondary, fontSize = 16.sp)
                        Spacer(Modifier.height(14.dp))
                        Pill("搜索歌词", Icons.Rounded.Search) { searching = true }
                        Spacer(Modifier.height(10.dp))
                        Pill("导入歌词文件") { import() }
                    }
                    else -> Unit
                }
            }
            !lyrics.synced -> Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(vertical = 16.dp)) {
                Text(lyrics.plain, color = Palette.text.copy(alpha = 0.86f), fontSize = (fontSize * 0.8f).sp, lineHeight = (fontSize * 1.35f).sp)
                Spacer(Modifier.height(16.dp))
                Text("这份歌词没有时间信息，不会随播放滚动", color = Palette.tertiary, fontSize = 12.sp)
                Spacer(Modifier.height(120.dp))
            }
            else -> SyncedLyrics(lyrics, fontSize, immersive)
        }
        if (lyrics != null || Playback.lyricsStatus == LyricsStatus.Missing) {
            LyricsMenu(lyrics, Modifier.align(Alignment.TopEnd), onSearch = { searching = true }, onImport = import, onTiming = { timing = true })
        }
    }
    if (searching) LyricsSearchDialog(track) { searching = false }
    if (timing) LyricTimingSheet { timing = false }
}

@Composable
private fun LyricsMenu(lyrics: Lyrics?, modifier: Modifier, onSearch: () -> Unit, onImport: () -> Unit, onTiming: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        GlyphButton(Icons.Rounded.MoreHoriz, size = 20, tint = Palette.tertiary, description = "歌词选项") { open = true }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            lyrics?.let { DropdownMenuItem(text = { Text("来源：${it.source}", color = Palette.secondary) }, onClick = { open = false }) }
            DropdownMenuItem(text = { Text("搜索其他歌词") }, onClick = { open = false; onSearch() })
            DropdownMenuItem(text = { Text("导入歌词文件") }, onClick = { open = false; onImport() })
            if (lyrics?.synced == true) DropdownMenuItem(text = { Text("调整歌词时间") }, onClick = { open = false; onTiming() })
            DropdownMenuItem(text = { Text("重新自动查找") }, onClick = { open = false; Playback.retryLyrics() })
            Playback.current?.let { t ->
                DropdownMenuItem(text = { Text("清除已保存的歌词") }, onClick = { open = false; Playback.clearLyrics(t) })
            }
        }
    }
}

@Composable
private fun SyncedLyrics(lyrics: Lyrics, fontSize: Float, immersive: Boolean) {
    val position by rememberPosition(everyFrame = true)
    val offset = Playback.lyricOffset
    val current = lyrics.index(position / 1000.0 - offset) ?: -1
    val state = rememberLazyListState()
    var lastTouch by remember { mutableLongStateOf(0L) }
    /** The person has scrolled away from the line being sung. */
    var away by remember { mutableStateOf(false) }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val top = maxHeight * (if (immersive) 0.36f else 0.28f)
        LazyColumn(
            state = state,
            contentPadding = PaddingValues(top = top, bottom = maxHeight * 0.62f),
            modifier = Modifier.fillMaxSize()
                .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                .drawWithContent {
                    drawContent()
                    drawRect(
                        Brush.verticalGradient(
                            0f to Color.Transparent, 0.08f to Color.Black, 0.85f to Color.Black, 1f to Color.Transparent,
                        ),
                        blendMode = BlendMode.DstIn,
                    )
                }
                .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    // A tap picks a line; only a real scroll leaves the song.
                    do {
                        val event = awaitPointerEvent(PointerEventPass.Initial)
                        val moved = event.changes.any { abs(it.position.y - down.position.y) > viewConfiguration.touchSlop }
                        if (moved) {
                            away = true
                            lastTouch = System.currentTimeMillis()
                        }
                    } while (event.changes.any { it.pressed })
                }
            },
        ) {
            itemsIndexed(lyrics.lines) { i, line ->
                val active = i == current
                val alpha by animateFloatAsState(if (active) 1f else if (i < current) 0.26f else 0.34f, tween(480), label = "lineAlpha")
                val scale by animateFloatAsState(if (active) 1f else 0.95f, tween(480, easing = FastOutSlowInEasing), label = "lineScale")
                Text(
                    line.text.ifEmpty { "♪" },
                    color = Palette.text.copy(alpha = alpha),
                    fontSize = fontSize.sp,
                    lineHeight = (fontSize * 1.28f).sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .fillMaxWidth()
                        .graphicsLayer { scaleX = scale; scaleY = scale; transformOrigin = TransformOrigin(0f, 0.5f) }
                        .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {
                            Playback.seek(((line.time + offset) * 1000).toLong())
                            if (!Playback.isPlaying) Playback.toggle()
                            away = false
                        }
                        .padding(vertical = (fontSize * 0.42f).dp),
                )
            }
        }
        androidx.compose.animation.AnimatedVisibility(away, Modifier.align(Alignment.BottomCenter).padding(bottom = 18.dp), enter = fadeIn(), exit = fadeOut()) {
            Box(Modifier.clip(RoundedCornerShape(50)).background(Color(0xE6242120))) {
                Pill("回到当前歌词", Icons.Rounded.KeyboardArrowDown) { away = false }
            }
        }
    }

    // Left alone for a while: back to the song.
    LaunchedEffect(away, lastTouch) { if (away) { delay(8000); away = false } }

    // Glide to the line being sung, unless the person is looking around in the lyrics.
    LaunchedEffect(current, lyrics, away) {
        if (away) return@LaunchedEffect
        if (current < 0) {
            state.scrollToItem(0)
            return@LaunchedEffect
        }
        val info = state.layoutInfo.visibleItemsInfo.firstOrNull { it.index == current }
        if (info != null) state.animateScrollBy(info.offset.toFloat(), tween(650, easing = FastOutSlowInEasing))
        else state.animateScrollToItem(current)
    }
}

/** Search LRCLIB and NetEase by hand; the picked lyrics stay with the song. */
@Composable
fun LyricsSearchDialog(track: Track, onDone: () -> Unit) {
    var query by remember { mutableStateOf("${track.title} ${if (track.artist == "未知歌手") "" else track.artist}".trim()) }
    var results by remember { mutableStateOf<List<LyricCandidate>>(emptyList()) }
    var busy by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()

    var selectionJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }
    var searchJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }
    fun search() {
        selectionJob?.cancel()
        searchJob?.cancel()
        val term = query
        results = emptyList()
        busy = true
        note = null
        searchJob = scope.launch {
            val domestic = Prefs.domesticFirst.value
            var lrclib: List<LyricCandidate>? = null
            var netease: List<LyricCandidate>? = null
            fun publish() {
                results = if (domestic) netease.orEmpty() + lrclib.orEmpty() else lrclib.orEmpty() + netease.orEmpty()
            }
            val first = launch {
                lrclib = runCatching { MusicServices.searchLrclib(term) }.getOrNull()?.sortedByDescending { it.synced }
                if (isActive) publish()
            }
            val second = launch {
                netease = runCatching { MusicServices.searchNetease(term) }.getOrNull()
                if (isActive) publish()
            }
            first.join()
            second.join()
            note = when {
                lrclib == null && netease == null -> "暂时无法连接歌词服务"
                results.isEmpty() -> "没有找到，换个关键词试试"
                else -> null
            }
            busy = false
        }
    }
    LaunchedEffect(Unit) { search() }

    AlertDialog(
        onDismissRequest = onDone,
        containerColor = Color(0xFF1E1C1A),
        title = { Text("搜索歌词") },
        text = {
            Column {
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(Palette.glass).padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    BasicTextField(
                        value = query, onValueChange = { query = it }, singleLine = true,
                        textStyle = TextStyle(color = Palette.text, fontSize = 15.sp), cursorBrush = SolidColor(Palette.accent),
                        modifier = Modifier.weight(1f),
                    )
                    GlyphButton(Icons.Rounded.Search, size = 18, tint = Palette.secondary) { search() }
                }
                Spacer(Modifier.height(10.dp))
                when {
                    busy && results.isEmpty() -> Box(Modifier.fillMaxWidth().height(80.dp), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(Modifier.size(22.dp), color = Palette.secondary, strokeWidth = 2.dp)
                    }
                    note != null -> Text(note!!, color = Palette.tertiary, fontSize = 14.sp, modifier = Modifier.padding(vertical = 16.dp))
                    else -> LazyColumn(Modifier.heightIn(max = 360.dp)) {
                        items(results) { c ->
                            Column(
                                Modifier.fillMaxWidth().clickable {
                                    selectionJob?.cancel()
                                    selectionJob = scope.launch {
                                        val lyrics = runCatching { MusicServices.resolve(c) }.getOrNull()
                                        if (!isActive) return@launch
                                        if (lyrics != null) {
                                            Playback.useLyrics(track, lyrics.copy(source = c.source))
                                            onDone()
                                        } else {
                                            note = "这首没有可用的歌词"
                                        }
                                    }
                                }.padding(vertical = 8.dp),
                            ) {
                                Text(c.title, color = Palette.text, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                val bits = listOfNotNull(
                                    c.artist.takeIf { it.isNotEmpty() }, c.source,
                                    c.durationSec?.let { clock(it) }, if (c.lyrics != null && !c.synced) "纯文本" else null,
                                )
                                Text(bits.joinToString(" · "), color = Palette.secondary, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDone) { Text("关闭") } },
    )
}

/** 沉浸歌词: the whole screen for the lyrics over the flowing cover colours. Tap to show the controls. */
@Composable
fun ImmersiveLyrics(onClose: () -> Unit) {
    val track = Playback.current ?: return
    var controls by remember { mutableStateOf(false) }
    val view = LocalView.current
    DisposableEffect(Unit) {
        view.keepScreenOn = true
        onDispose { view.keepScreenOn = false }
    }
    LaunchedEffect(controls) { if (controls) { delay(4500); controls = false } }

    Box(
        Modifier.fillMaxSize().clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { controls = !controls },
    ) {
        CoverBackground(track.artwork, flowing = true)
        Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = 28.dp)) {
            Row(Modifier.fillMaxWidth().padding(top = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                Cover(track.artwork, Modifier.size(44.dp), radius = 6.dp)
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text(track.title, color = Palette.text, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(track.artist, color = Palette.secondary, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                GlyphButton(Icons.Rounded.Close, size = 22, tint = Palette.secondary, description = "退出沉浸歌词") { onClose() }
            }
            // An unfolded phone or a tablet: the cover beside the lyrics, as on the Mac.
            val wide = LocalConfiguration.current.screenWidthDp >= 600
            Row(Modifier.weight(1f).fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                if (wide) {
                    Cover(track.artwork, Modifier.fillMaxWidth(0.4f), radius = 20.dp)
                    Spacer(Modifier.width(32.dp))
                }
                LyricsPane(Modifier.weight(1f), Prefs.immersiveLyricSize.floatValue, immersive = true)
            }
            AnimatedVisibility(visible = controls, enter = fadeIn(tween(260)), exit = fadeOut(tween(400))) {
                Column(Modifier.padding(bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    ProgressBar(light = true)
                    Transport(compact = true)
                }
            }
        }
    }
}
