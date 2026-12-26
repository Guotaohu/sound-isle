package com.guotaohu.soundisle.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PageSize
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Casino
import androidx.compose.material.icons.rounded.Flip
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import com.guotaohu.soundisle.core.clock
import com.guotaohu.soundisle.library.Album
import com.guotaohu.soundisle.library.LibrarySnapshot
import com.guotaohu.soundisle.playback.Playback
import kotlin.math.abs
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch

/**
 * Albums as a row of covers turned toward the middle, as in the Mac app. Tapping the middle cover plays the album:
 * its disc slides out from behind the cover and turns. 「抽一张」 spins to a random album and plays it.
 */
@Composable
fun CoverFlowView(snapshot: LibrarySnapshot, nav: Nav) {
    val albums = snapshot.albums
    if (albums.isEmpty()) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Text("还没有专辑", color = Palette.tertiary) }
        return
    }
    val pager = rememberPagerState(initialPage = remember { albums.indexOfFirst { it.id == Playback.current?.albumId }.coerceAtLeast(0) }) { albums.size }
    val view = LocalView.current
    var flipped by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val latestAlbums by rememberUpdatedState(albums)
    var draw by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }

    LaunchedEffect(pager) { snapshotFlow { pager.currentPage }.drop(1).collect { tick(view) } }
    LaunchedEffect(albums.getOrNull(pager.currentPage)?.id) { if (albums.getOrNull(pager.currentPage)?.id != flipped) flipped = null }

    fun stopDraw() {
        val active = draw?.takeIf { it.isActive } ?: return
        active.cancel()
        val page = pager.currentPage
        scope.launch { pager.animateScrollToPage(page) }
    }

    fun press(album: Album) {
        stopDraw()
        if (album.id == Playback.current?.albumId) Playback.toggle() else Playback.play(album.tracks)
    }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val cover = min(min(maxWidth * 0.56f, maxHeight * 0.42f), 340.dp)
        val side = (maxWidth - cover) / 2
        Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
            Spacer(Modifier.weight(0.6f))
            HorizontalPager(
                state = pager,
                pageSize = PageSize.Fixed(cover),
                contentPadding = PaddingValues(horizontal = side),
                beyondViewportPageCount = 3,
                modifier = Modifier.fillMaxWidth().height(cover + 40.dp),
                key = { albums[it].id },
            ) { page ->
                val album = albums[page]
                val offset = (pager.currentPage - page) + pager.currentPageOffsetFraction
                val clamped = offset.coerceIn(-1.5f, 1.5f)
                val here = album.id == Playback.current?.albumId
                val reveal by animateFloatAsState(if (here && flipped != album.id) 1f else 0f,
                    spring(dampingRatio = 0.85f, stiffness = 160f), label = "disc")
                // Retract before the neighbouring cover takes the foreground.
                val focus = (1f - 2f * abs(offset)).coerceIn(0f, 1f)
                val out = reveal.coerceIn(0f, 1f) * focus * focus * (3f - 2f * focus)
                Box(
                    Modifier
                        .zIndex(10f - abs(offset))
                        .graphicsLayer {
                            rotationY = clamped.coerceIn(-1f, 1f) * 50f
                            val s = 1f - 0.16f * abs(clamped).coerceAtMost(1f)
                            scaleX = s
                            scaleY = s
                            translationX = offset * size.width * 0.36f
                            alpha = 1f - 0.3f * abs(clamped).coerceAtMost(1f)
                            // Group alpha otherwise clips the protruding disc to the page bounds.
                            compositingStrategy = CompositingStrategy.ModulateAlpha
                            cameraDistance = size.width * 4f
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    if (out > 0.01f) {
                        Disc(album.artwork, turning = here && Playback.isPlaying, modifier = Modifier.fillMaxWidth(0.94f).graphicsLayer {
                            translationX = out * size.width * 0.44f
                            alpha = out
                        })
                    }
                    FlipCard(
                        modifier = Modifier.graphicsLayer { translationX = -out * size.width * 0.2f },
                        album = album,
                        flipped = flipped == album.id,
                        onTap = {
                            if (page != pager.currentPage) scope.launch { pager.animateScrollToPage(page) }
                            else if (flipped != null) flipped = null
                            else press(album)
                        },
                        onLong = { nav.open(Screen.AlbumPage(album.id)) },
                    )
                }
            }
            Spacer(Modifier.height(18.dp))
            val album = albums.getOrNull(pager.currentPage)
            AnimatedContent(
                targetState = album,
                transitionSpec = { fadeIn(tween(240)).togetherWith(fadeOut(tween(160))) },
                label = "flowInfo",
            ) { a ->
                Column(Modifier.fillMaxWidth().padding(horizontal = 32.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(a?.name ?: "", color = Palette.text, fontSize = 19.sp, fontWeight = FontWeight.SemiBold,
                        maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
                    Text(listOfNotNull(a?.artist, a?.year?.toString()).joinToString(" · "), color = Palette.secondary,
                        fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
                }
            }
            Spacer(Modifier.height(18.dp))
            val playingHere = album != null && album.id == Playback.current?.albumId && Playback.isPlaying
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                GlyphButton(Icons.Rounded.Casino, size = 22, tint = Palette.secondary, enabled = albums.size > 1, description = "抽一张唱片") {
                    var target = albums.indices.random()
                    while (target == pager.currentPage) target = albums.indices.random()
                    val targetId = albums[target].id
                    draw?.cancel()
                    draw = scope.launch {
                        flipped = null
                        val far = abs(target - pager.currentPage)
                        // animateScrollToPage jumps close to distant targets before animating.
                        val distance = (target - pager.currentPage - pager.currentPageOffsetFraction) * pager.layoutInfo.pageSize
                        pager.animateScrollBy(distance, tween((1100 + far * 40).coerceAtMost(2600), easing = FastOutSlowInEasing))
                        if (pager.currentPage != target) return@launch
                        val selected = latestAlbums.getOrNull(target) ?: return@launch
                        if (selected.id != targetId) return@launch
                        if (selected.id != Playback.current?.albumId || !Playback.isPlaying) Playback.play(selected.tracks)
                    }
                }
                Pill(if (playingHere) "暂停" else "播放", if (playingHere) Glyphs.Pause else Glyphs.Play, prominent = true) { album?.let { press(it) } }
                Pill("查看专辑") { album?.let { nav.open(Screen.AlbumPage(it.id)) } }
                GlyphButton(Icons.Rounded.Flip, size = 22, tint = Palette.secondary, description = if (flipped != null) "翻回正面" else "翻到背面") {
                    stopDraw()
                    flipped = if (flipped != null) null else album?.id
                }
            }
            // The line being sung, when the song is from this album.
            Text(if (album?.id == Playback.current?.albumId) Playback.line else "", color = Palette.text.copy(alpha = 0.92f), fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 18.dp, start = 32.dp, end = 32.dp))
            Spacer(Modifier.weight(1f))
            Spacer(Modifier.height(110.dp))
        }
    }
}

/** A cover with its back: the songs of the album, tap one to play from there. */
@Composable
private fun FlipCard(modifier: Modifier, album: Album, flipped: Boolean, onTap: () -> Unit, onLong: () -> Unit) {
    val turn by animateFloatAsState(if (flipped) 180f else 0f, tween(560, easing = FastOutSlowInEasing), label = "flip")
    Box(
        modifier
            .fillMaxSize()
            .graphicsLayer {  
                rotationY = if (turn <= 90f) turn else turn - 180f
                cameraDistance = size.width * 4f
            }
            .combinedClickable(interactionSource = remember { MutableInteractionSource() }, indication = null, onClick = onTap, onLongClick = onLong),
    ) {
        if (turn <= 90f) {
            Cover(album.artwork, Modifier.fillMaxSize().padding(vertical = 20.dp), radius = 12.dp)
        } else {
            val shape = RoundedCornerShape(12.dp)
            Column(
                Modifier
                    .fillMaxSize()
                    .padding(vertical = 20.dp)
                    .clip(shape)
                    .background(Color(0xFF1B1917))
                    .border(1.dp, Palette.hairline, shape)
                    .padding(vertical = 10.dp),
            ) {
                Text(album.name, color = Palette.text, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1,
                    overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 14.dp, vertical = 4.dp))
                LazyColumn(Modifier.weight(1f)) {
                    itemsIndexed(album.tracks, key = { _, t -> t.id }) { i, track ->
                        Row(
                            Modifier.fillMaxWidth().clickable { Playback.play(album.tracks, i) }.padding(horizontal = 14.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text("${track.trackNumber ?: (i + 1)}", color = Palette.tertiary, fontSize = 12.sp, modifier = Modifier.width(24.dp))
                            Text(track.title, color = if (Playback.current?.id == track.id) Palette.accent else Palette.text, fontSize = 13.sp,
                                maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                            Spacer(Modifier.size(6.dp))
                            Text(clock(track.durationMs / 1000.0), color = Palette.tertiary, fontSize = 12.sp)
                        }
                    }
                }
            }
        }
    }
}
