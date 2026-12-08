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
import com.guotaohu.soundisle.net.AppRelease
import com.guotaohu.soundisle.net.MusicServices
import com.guotaohu.soundisle.playback.Playback
import kotlinx.coroutines.delay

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
    var update by remember { mutableStateOf<AppRelease?>(null) }
    val context = LocalContext.current
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri: Uri? ->
        if (uri != null) Library.addFolder(uri)
    }
    // The picker starts in the Music folder, where most people keep their songs.
    val addFolder = { picker.launch(Uri.parse("content://com.android.externalstorage.documents/document/primary%3AMusic")) }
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
            exit = slideOutVertically(tween(320)) { it } + fadeOut(tween(260)),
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

    // Updates: once a day, when allowed.
    LaunchedEffect(Unit) {
        if (!Prefs.checkUpdates.value) return@LaunchedEffect
        if (System.currentTimeMillis() - Prefs.long("lastUpdateCheck") < 20 * 3600 * 1000L) return@LaunchedEffect
        val release = runCatching { MusicServices.latestAndroidRelease() }.getOrNull() ?: return@LaunchedEffect
        Prefs.putLong("lastUpdateCheck", System.currentTimeMillis())
        if (MusicServices.isNewer(release.version, BuildConfig.VERSION_NAME) && Prefs.string("skippedVersion") != release.version) {
            update = release
        }
    }
    update?.let { release ->
        AlertDialog(
            onDismissRequest = { update = null },
            containerColor = Color(0xFF1E1C1A),
            title = { Text("声屿安卓版 ${release.version} 可以更新了") },
            text = { Text("下载新的安装包后打开即可覆盖安装，音乐库、收藏和设置都会保留。") },
            confirmButton = {
                TextButton(onClick = {
                    update = null
                    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(release.apk ?: release.page)))
                }) { Text("下载更新") }
            },
            dismissButton = {
                TextButton(onClick = { Prefs.putString("skippedVersion", release.version); update = null }) { Text("跳过这个版本") }
            },
        )
    }

    // Keep the folder list in mind so a first run lands on the welcome note.
    val folders by Library.folders.collectAsState()
    LaunchedEffect(folders.isEmpty()) { if (folders.isEmpty()) nav.home() }
}
