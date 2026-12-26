package com.guotaohu.soundisle.ui

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.material3.AlertDialog
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import com.guotaohu.soundisle.BuildConfig
import com.guotaohu.soundisle.Prefs
import com.guotaohu.soundisle.library.Library
import com.guotaohu.soundisle.net.MusicServices
import com.guotaohu.soundisle.playback.Playback
import com.guotaohu.soundisle.update.UpdateState
import com.guotaohu.soundisle.update.Updater
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull

/** Where the person is in the app. Overlays (正在播放, 沉浸歌词) sit above these. */
sealed class Screen {
    data object Home : Screen()
    data class AlbumPage(val id: String) : Screen()
    data class ArtistPage(val id: String) : Screen()
    data object Search : Screen()
    data object Settings : Screen()
}

class Nav(private val get: () -> List<Screen>, private val set: (List<Screen>) -> Unit) {
    var forward = true
        private set
    fun open(screen: Screen) { forward = true; set(get() + screen) }
    fun back(): Boolean {
        val stack = get()
        if (stack.size <= 1) return false
        forward = false
        set(stack.dropLast(1))
        return true
    }
    fun home() { forward = false; set(listOf(Screen.Home)) }
}

@Composable
fun AppRoot() {
    var stack by remember { mutableStateOf(listOf<Screen>(Screen.Home)) }
    val nav = remember { Nav({ stack }, { stack = it }) }
    var nowPlaying by rememberSaveable { mutableStateOf(false) }
    var immersive by rememberSaveable { mutableStateOf(false) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri: Uri? ->
        if (uri != null) Library.addFolder(uri)
    }
    // The picker starts in the Music folder, where most people keep their songs.
    val addFolder = { picker.launch(Uri.parse("content://com.android.externalstorage.documents/document/primary%3AMusic")) }
    val context = LocalContext.current
    val current = Playback.current
    val ground = animatedGround(current?.artwork, Prefs.coverTint.value)

    BackHandler(enabled = immersive || nowPlaying || stack.size > 1) {
        when {
            immersive -> immersive = false
            nowPlaying -> nowPlaying = false
            else -> nav.back()
        }
    }

    Box(
        Modifier
            .fillMaxSize()
            .background(Palette.ground)
            .background(Brush.verticalGradient(listOf(ground, Palette.ground, Palette.ground))),
    ) {
        AnimatedContent(
            targetState = stack.last(),
            transitionSpec = {
                val dir = if (nav.forward) 1 else -1
                (slideInHorizontally(tween(320)) { it / 5 * dir } + fadeIn(tween(260)))
                    .togetherWith(slideOutHorizontally(tween(320)) { -it / 8 * dir } + fadeOut(tween(180)))
            },
            label = "screens",
        ) { screen ->
            when (screen) {
                Screen.Home -> HomeScreen(nav, addFolder)
                is Screen.AlbumPage -> AlbumScreen(screen.id, nav)
                is Screen.ArtistPage -> ArtistScreen(screen.id, nav)
                Screen.Search -> SearchScreen(nav)
                Screen.Settings -> SettingsScreen(nav, addFolder)
            }
        }

        AnimatedVisibility(
            visible = current != null && !nowPlaying,
            enter = slideInVertically(tween(320)) { it } + fadeIn(),
            exit = slideOutVertically(tween(280)) { it } + fadeOut(),
            modifier = Modifier.align(Alignment.BottomCenter).navigationBarsPadding(),
        ) {
            MiniPlayer(onOpen = { nowPlaying = true })
        }

        AnimatedVisibility(
            visible = nowPlaying && current != null,
            enter = slideInVertically(tween(380)) { it } + fadeIn(tween(200)),
            exit = slideOutVertically(tween(280, easing = androidx.compose.animation.core.LinearOutSlowInEasing)) { it } + fadeOut(tween(240)),
        ) {
            NowPlayingScreen(
                onClose = { nowPlaying = false },
                onImmersive = { immersive = true },
                onAlbum = { id -> nowPlaying = false; nav.open(Screen.AlbumPage(id)) },
                onArtist = { id -> nowPlaying = false; nav.open(Screen.ArtistPage(id)) },
            )
        }

        AnimatedVisibility(visible = immersive && current != null, enter = fadeIn(tween(500)), exit = fadeOut(tween(400))) {
            ImmersiveLyrics(onClose = { immersive = false })
        }
    }

    // A song that cannot be played: a short note, then it goes away.
    val problem = Playback.problem
    if (problem != null) {
        LaunchedEffect(problem) { delay(3500); Playback.problem = null }
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) { Toast(problem) }
    }

    // A short confirmation, like 已添加到播放队列.
    val notice = Playback.notice
    if (notice != null && problem == null) {
        LaunchedEffect(notice) { delay(2200); Playback.notice = null }
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) { Toast(notice) }
    }
    Overlays.inspected?.let { song -> SongInfoSheet(song) { Overlays.inspected = null } }

    // Why the app was opened: a shortcut on its icon, the widget, or a file from another app.
    val wanted = MainActivity.wanted
    LaunchedEffect(wanted) {
        if (wanted == null) return@LaunchedEffect
        MainActivity.wanted = null
        if (wanted.file != null) {
            val track = runCatching { Library.openFile(wanted.file) }.getOrNull()
            if (track != null) { Playback.play(listOf(track)); nowPlaying = true }
            return@LaunchedEffect
        }
        if (wanted.open == "player") {
            withTimeoutOrNull(4000) { Playback.restored.await() }
            nowPlaying = Playback.current != null
            return@LaunchedEffect
        }
        val songs = withTimeoutOrNull(4000) { Library.snapshot.first { it.songs.isNotEmpty() } }?.songs ?: return@LaunchedEffect
        when (wanted.open) {
            "shuffle" -> Playback.play(songs, shuffled = true)
            "favorites" -> Playback.play(songs.filter { it.id in Library.favorites.value }, shuffled = true)
            "search" -> { immersive = false; nowPlaying = false; if (stack.last() != Screen.Search) nav.open(Screen.Search) }
        }
    }

    // Updates: checked once a day when allowed; the window shows progress and opens the installer.
    LaunchedEffect(Unit) { Updater.checkDaily(context) }
    if (Updater.showing) UpdateDialog()

    // Keep the folder list in mind so a first run lands on the welcome note.
    val folders by Library.folders.collectAsState()
    LaunchedEffect(folders.isEmpty()) { if (folders.isEmpty()) nav.home() }
}

@Composable
private fun UpdateDialog() {
    val context = LocalContext.current
    val state = Updater.state
    val close = { Updater.showing = false }
    AlertDialog(
        onDismissRequest = close,
        containerColor = Color(0xFF1E1C1A),
        title = {
            Text(
                when (state) {
                    is UpdateState.Available -> "声屿安卓版 ${state.release.version} 可以更新了"
                    is UpdateState.Downloading -> "正在下载 ${state.release.version}"
                    is UpdateState.Ready -> "${state.release.version} 已下载完成"
                    is UpdateState.Failed -> "更新没有完成"
                    else -> "检查更新"
                },
            )
        },
        text = {
            when (state) {
                is UpdateState.Available -> Text("更新后音乐库、收藏和设置都会保留。" +
                    if (state.release.apkSize > 0) "安装包约 ${(state.release.apkSize + 524_288) / 1_048_576} MB。" else "")
                is UpdateState.Downloading -> Column {
                    LinearProgressIndicator(
                        progress = { state.progress }, color = Palette.accent, trackColor = Color.White.copy(alpha = 0.12f),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    Spacer(Modifier.height(10.dp))
                    Text("${(state.progress * 100).toInt()}%  ·  可以先关掉这个窗口，下载会在后台继续", color = Palette.secondary, fontSize = 13.sp)
                }
                is UpdateState.Ready -> Text("点「安装」打开系统的安装界面。第一次更新时，安卓会请你允许声屿安装应用，允许后返回声屿再点一次「安装」。")
                is UpdateState.Failed -> Text(state.message)
                else -> Text("正在检查…")
            }
        },
        confirmButton = {
            when (state) {
                is UpdateState.Available -> TextButton(onClick = { Updater.download(context, state.release) }) { Text("立即更新") }
                is UpdateState.Ready -> TextButton(onClick = { Updater.install(context, state.file) }) { Text("安装") }
                is UpdateState.Failed -> state.release?.let { r -> TextButton(onClick = { Updater.download(context, r) }) { Text("重试") } }
                    ?: TextButton(onClick = close) { Text("好") }
                else -> TextButton(onClick = close) { Text("关闭") }
            }
        },
        dismissButton = {
            when (state) {
                is UpdateState.Available -> TextButton(onClick = { Updater.skip(state.release) }) { Text("跳过这个版本") }
                is UpdateState.Ready, is UpdateState.Failed -> TextButton(onClick = close) { Text("稍后") }
                else -> {}
            }
        },
    )
}
