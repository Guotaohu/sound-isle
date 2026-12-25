package com.guotaohu.soundisle.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material.icons.rounded.Timeline
import androidx.compose.material.icons.rounded.ViewCarousel
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.guotaohu.soundisle.Prefs
import com.guotaohu.soundisle.library.Album
import com.guotaohu.soundisle.library.Library
import com.guotaohu.soundisle.library.LibrarySnapshot
import com.guotaohu.soundisle.library.Track
import com.guotaohu.soundisle.library.shareSong
import com.guotaohu.soundisle.playback.Playback
import kotlinx.coroutines.launch

private val tabs = listOf("专辑", "歌手", "歌曲", "收藏")

/** The menu of a song, the same everywhere. */
@Composable
fun trackActions(track: Track, favorites: Set<String>, nav: Nav): List<TrackAction> {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    return songActions(track, favorites, { nav.open(Screen.AlbumPage(it)) }, { nav.open(Screen.ArtistPage(it)) }) {
        scope.launch { shareSong(context, track) }
    }
}

fun songActions(track: Track, favorites: Set<String>, onAlbum: (String) -> Unit, onArtist: (String) -> Unit, share: () -> Unit) = listOf(
    TrackAction("下一首播放") { Playback.playNext(listOf(track)) },
    TrackAction("添加到播放队列") { Playback.addToQueue(listOf(track)) },
    TrackAction(if (track.id in favorites) "取消收藏" else "收藏") { Library.toggleFavorite(track.id) },
    TrackAction("前往专辑") { onAlbum(track.albumId) },
    TrackAction("前往歌手") { onArtist(track.artistId) },
    TrackAction("分享", share),
    TrackAction("歌曲信息") { Overlays.inspected = track },
)

@Composable
fun HomeScreen(nav: Nav, addFolder: () -> Unit) {
    val snapshot by Library.snapshot.collectAsState()
    val folders by Library.folders.collectAsState()
    val loaded by Library.loaded.collectAsState()
    val scan by Library.scan.collectAsState()
    var tab by rememberSaveable { mutableIntStateOf(0) }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("声屿", color = Palette.text, fontSize = 32.sp, fontWeight = FontWeight.Bold)
                val note = when {
                    scan != null -> "正在读取音乐… ${scan!!.files} 个文件"
                    snapshot.tracks.isNotEmpty() -> "${snapshot.tracks.size} 首歌曲 · ${snapshot.albums.size} 张专辑"
                    else -> ""
                }
                if (note.isNotEmpty()) Text(note, color = Palette.tertiary, fontSize = 12.sp)
            }
            GlyphButton(Icons.Rounded.Search, description = "搜索") { nav.open(Screen.Search) }
            GlyphButton(Icons.Rounded.Settings, description = "设置") { nav.open(Screen.Settings) }
        }

        if (loaded && folders.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                EmptyNote("欢迎使用声屿", "选择手机里存放音乐的文件夹，声屿会读取里面的歌曲、歌词和 CUE 整轨专辑。音乐文件不会被移动或修改。") {
                    Pill("添加音乐文件夹", Icons.Rounded.Add, prominent = true, onClick = addFolder)
                }
            }
            return@Column
        }

        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            tabs.forEachIndexed { i, name ->
                val color by animateColorAsState(if (tab == i) Palette.text else Palette.tertiary, tween(220), label = "tab")
                Text(
                    name, color = color, fontSize = 17.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { tab = i }.padding(horizontal = 8.dp, vertical = 6.dp),
                )
            }
            Spacer(Modifier.weight(1f))
            if (tab == 0) AlbumViewSwitch()
        }

        AnimatedContent(targetState = tab, transitionSpec = { fadeIn(tween(220)).togetherWith(fadeOut(tween(160))) }, label = "tab") { t ->
            when (t) {
                0 -> when (Prefs.albumView.value) {
                    "flow" -> CoverFlowView(snapshot, nav)
                    "timeline" -> TimelineView(snapshot, nav)
                    else -> AlbumGrid(snapshot.albums, nav)
                }
                1 -> ArtistList(snapshot, nav)
                2 -> SongList(snapshot.songs, snapshot, nav, emptyText = "还没有歌曲")
                else -> {
                    val favorites by Library.favorites.collectAsState()
                    SongList(snapshot.songs.filter { it.id in favorites }, snapshot, nav, emptyText = "长按歌曲即可收藏")
                }
            }
        }
    }
}

@Composable
private fun AlbumViewSwitch() {
    val current = Prefs.albumView.value
    Row {
        listOf(Triple("grid", Icons.Rounded.GridView, "网格"), Triple("flow", Icons.Rounded.ViewCarousel, "封面流"),
            Triple("timeline", Icons.Rounded.Timeline, "时间线"))
            .forEach { (key, icon, name) ->
                val tint by animateColorAsState(if (current == key) Palette.text else Palette.tertiary, tween(220), label = "view")
                GlyphButton(icon, size = 20, tint = tint, description = name) { Prefs.setAlbumView(key) }
            }
    }
}

@Composable
fun AlbumGrid(albums: List<Album>, nav: Nav, header: (@Composable () -> Unit)? = null) {
    LazyVerticalGrid(
        columns = GridCells.Adaptive(150.dp),
        contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 130.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp),
        modifier = Modifier.fillMaxSize(),
    ) {
        if (header != null) item(span = { GridItemSpan(maxLineSpan) }) { header() }
        items(albums, key = { it.id }) { album -> AlbumTile(album) { nav.open(Screen.AlbumPage(album.id)) } }
    }
}

@Composable
fun AlbumTile(album: Album, modifier: Modifier = Modifier, onClick: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    Column(modifier.combinedClickable(onClick = onClick, onLongClick = { menu = true })) {
        Box {
            Cover(album.artwork, Modifier.fillMaxWidth())
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                DropdownMenuItem(text = { Text("播放专辑") }, onClick = { menu = false; Playback.play(album.tracks) })
                DropdownMenuItem(text = { Text("下一首播放") }, onClick = { menu = false; Playback.playNext(album.tracks) })
                DropdownMenuItem(text = { Text("添加到播放队列") }, onClick = { menu = false; Playback.addToQueue(album.tracks) })
            }
        }
        Spacer(Modifier.height(8.dp))
        Text(album.name, color = Palette.text, fontSize = 14.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(album.artist, color = Palette.secondary, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun ArtistList(snapshot: LibrarySnapshot, nav: Nav) {
    LazyColumn(Modifier.fillMaxSize(), contentPadding = ListBottom) {
        items(snapshot.artists, key = { it.id }) { artist ->
            Row(
                Modifier.fillMaxWidth().clickable { nav.open(Screen.ArtistPage(artist.id)) }.padding(horizontal = 20.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Cover(artist.artwork, Modifier.size(52.dp), round = true)
                Spacer(Modifier.width(14.dp))
                Column(Modifier.weight(1f)) {
                    Text(artist.name, color = Palette.text, fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text("${artist.albumCount} 张专辑 · ${artist.tracks.size} 首", color = Palette.secondary, fontSize = 13.sp)
                }
            }
        }
    }
}

@Composable
fun SongList(songs: List<Track>, snapshot: LibrarySnapshot, nav: Nav, emptyText: String) {
    val favorites by Library.favorites.collectAsState()
    if (songs.isEmpty()) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Text(emptyText, color = Palette.tertiary) }
        return
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = ListBottom) {
        item {
            Row(Modifier.padding(horizontal = 20.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Pill("播放", Glyphs.Play, prominent = true) { Playback.play(songs) }
                Pill("随机播放", Icons.Rounded.Shuffle) { Playback.play(songs, shuffled = true) }
            }
        }
        itemsIndexed(songs, key = { _, t -> t.id }) { i, track ->
            TrackRow(track, track.id in favorites, actions = trackActions(track, favorites, nav)) { Playback.play(songs, i) }
        }
    }
}
