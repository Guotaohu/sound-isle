package com.guotaohu.soundisle.ui

import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.background
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.guotaohu.soundisle.core.SearchKey
import com.guotaohu.soundisle.library.Library
import com.guotaohu.soundisle.playback.Playback

@Composable
fun BackBar(nav: Nav, title: String = "") {
    Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 4.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        GlyphButton(Icons.AutoMirrored.Rounded.ArrowBack, description = "返回") { nav.back() }
        Text(title, color = Palette.text, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
fun AlbumScreen(id: String, nav: Nav) {
    val snapshot by Library.snapshot.collectAsState()
    val favorites by Library.favorites.collectAsState()
    val album = snapshot.albumById[id]
    Column(Modifier.fillMaxSize()) {
        BackBar(nav)
        if (album == null) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Text("这张专辑已不在音乐库里", color = Palette.tertiary) }
            return@Column
        }
        val songs = album.tracks
        val discs = songs.mapNotNull { it.disc }.distinct().size > 1
        LazyColumn(Modifier.fillMaxSize(), contentPadding = ListBottom) {
            item {
                Column(Modifier.fillMaxWidth().padding(horizontal = 40.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Cover(album.artwork, Modifier.fillMaxWidth(0.82f), radius = 14.dp)
                    Spacer(Modifier.height(18.dp))
                    Text(album.name, color = Palette.text, fontSize = 22.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
                    Text(
                        album.artist, color = Palette.secondary, fontSize = 17.sp, textAlign = TextAlign.Center,
                        modifier = Modifier.clickable { nav.open(Screen.ArtistPage(songs.first().artistId)) },
                    )
                    val minutes = (album.durationMs / 60000).coerceAtLeast(1)
                    Text(
                        listOfNotNull(album.year?.toString(), "${songs.size} 首", "$minutes 分钟").joinToString(" · "),
                        color = Palette.tertiary, fontSize = 13.sp, modifier = Modifier.padding(top = 4.dp),
                    )
                    Spacer(Modifier.height(16.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Pill("播放", Glyphs.Play, prominent = true) { Playback.play(songs) }
                        Pill("随机播放", Icons.Rounded.Shuffle) { Playback.play(songs, shuffled = true) }
                    }
                    Spacer(Modifier.height(18.dp))
                }
                Box(Modifier.padding(start = 20.dp, end = 20.dp, bottom = 8.dp)) {
                    ProfileCard("album:$id", "专辑", album.name + " " + album.artist,
                        listOfNotNull(songs.firstNotNullOfOrNull { it.genre }, songs.firstNotNullOfOrNull { it.label }).joinToString(" · "))
                }
            }
            var lastDisc: Int? = null
            songs.forEachIndexed { i, track ->
                if (discs && track.disc != lastDisc) {
                    lastDisc = track.disc
                    val disc = track.disc
                    item(key = "disc-$disc") {
                        Text("第 ${disc ?: 1} 张碟", color = Palette.tertiary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.padding(start = 20.dp, top = 14.dp, bottom = 4.dp))
                    }
                }
                item(key = track.id) {
                    val subtitle = if (track.artistId != com.guotaohu.soundisle.core.TextKeys.identity(album.artist)) track.artist else ""
                    TrackRow(
                        track, track.id in favorites, subtitle = subtitle, number = (track.trackNumber ?: (i + 1)).toString(),
                        showCover = false, actions = trackActions(track, favorites, nav),
                    ) { Playback.play(songs, i) }
                }
            }
        }
    }
}

@Composable
fun ArtistScreen(id: String, nav: Nav) {
    val snapshot by Library.snapshot.collectAsState()
    val favorites by Library.favorites.collectAsState()
    val artist = snapshot.artistById[id]
    Column(Modifier.fillMaxSize()) {
        BackBar(nav)
        if (artist == null) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Text("这位歌手已不在音乐库里", color = Palette.tertiary) }
            return@Column
        }
        val albumIds = artist.tracks.map { it.albumId }.toSet()
        val albums = snapshot.albums.filter { it.id in albumIds }.sortedBy { it.year ?: 9999 }
        val songs = artist.tracks.sortedBy { it.titleSort }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = ListBottom) {
            item {
                Row(Modifier.padding(horizontal = 20.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Cover(artist.artwork, Modifier.size(84.dp), round = true)
                    Spacer(Modifier.width(16.dp))
                    Column {
                        Text(artist.name, color = Palette.text, fontSize = 26.sp, fontWeight = FontWeight.Bold)
                        Text("${albums.size} 张专辑 · ${songs.size} 首", color = Palette.secondary, fontSize = 14.sp)
                    }
                }
                Row(Modifier.padding(horizontal = 20.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Pill("播放", Glyphs.Play, prominent = true) { Playback.play(songs) }
                    Pill("随机播放", Icons.Rounded.Shuffle) { Playback.play(songs, shuffled = true) }
                }
                Box(Modifier.padding(horizontal = 20.dp, vertical = 6.dp)) { ProfileCard("artist:$id", "歌手", artist.name) }
            }
            if (albums.isNotEmpty()) {
                item { SectionTitle("专辑") }
                item {
                    LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        items(albums, key = { it.id }) { album ->
                            AlbumTile(album, Modifier.width(140.dp)) { nav.open(Screen.AlbumPage(album.id)) }
                        }
                    }
                }
            }
            item { SectionTitle("歌曲", Modifier.padding(top = 10.dp)) }
            itemsIndexed(songs, key = { _, t -> t.id }) { i, track ->
                TrackRow(track, track.id in favorites, subtitle = track.album, actions = trackActions(track, favorites, nav)) {
                    Playback.play(songs, i)
                }
            }
        }
    }
}

/** Search across songs, albums and singers: either script, pinyin ("chenyixun") or initials ("cyx"). */
@Composable
fun SearchScreen(nav: Nav) {
    val snapshot by Library.snapshot.collectAsState()
    val favorites by Library.favorites.collectAsState()
    var text by rememberSaveable { mutableStateOf("") }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    val query = remember(text) { SearchKey.Query(text) }
    val songs = remember(text, snapshot) { if (query.isEmpty) emptyList() else snapshot.songs.filter { it.searchKey.matches(query) }.take(200) }
    val albums = remember(text, snapshot) { if (query.isEmpty) emptyList() else snapshot.albums.filter { it.searchKey.matches(query) }.take(30) }
    val artists = remember(text, snapshot) { if (query.isEmpty) emptyList() else snapshot.artists.filter { it.searchKey.matches(query) }.take(20) }

    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 4.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            GlyphButton(Icons.AutoMirrored.Rounded.ArrowBack, description = "返回") { nav.back() }
            Row(
                Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).background(Palette.glass).padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Rounded.Search, null, tint = Palette.tertiary, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Box(Modifier.weight(1f)) {
                    if (text.isEmpty()) Text("歌曲、专辑、歌手，也可以输入拼音", color = Palette.tertiary, fontSize = 15.sp)
                    BasicTextField(
                        value = text, onValueChange = { text = it }, singleLine = true,
                        textStyle = TextStyle(color = Palette.text, fontSize = 15.sp),
                        cursorBrush = SolidColor(Palette.accent),
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                        modifier = Modifier.fillMaxWidth().focusRequester(focus),
                    )
                }
                if (text.isNotEmpty()) {
                    Icon(Icons.Rounded.Close, "清除", tint = Palette.tertiary, modifier = Modifier.size(18.dp).clickable { text = "" })
                }
            }
            Spacer(Modifier.width(12.dp))
        }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = ListBottom) {
            if (artists.isNotEmpty()) {
                item { SectionTitle("歌手") }
                items(artists, key = { "a-" + it.id }) { artist ->
                    Row(
                        Modifier.fillMaxWidth().clickable { nav.open(Screen.ArtistPage(artist.id)) }.padding(horizontal = 20.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Cover(artist.artwork, Modifier.size(44.dp), round = true)
                        Spacer(Modifier.width(14.dp))
                        Text(artist.name, color = Palette.text, fontSize = 16.sp)
                    }
                }
            }
            if (albums.isNotEmpty()) {
                item { SectionTitle("专辑") }
                item {
                    LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        items(albums, key = { it.id }) { album ->
                            AlbumTile(album, Modifier.width(130.dp)) { nav.open(Screen.AlbumPage(album.id)) }
                        }
                    }
                }
            }
            if (songs.isNotEmpty()) {
                item { SectionTitle("歌曲") }
                itemsIndexed(songs, key = { _, t -> "s-" + t.id }) { i, track ->
                    TrackRow(track, track.id in favorites, actions = trackActions(track, favorites, nav)) { Playback.play(songs, i) }
                }
            }
            if (!query.isEmpty && songs.isEmpty() && albums.isEmpty() && artists.isEmpty()) {
                item { Text("没有找到相关的音乐", color = Palette.tertiary, modifier = Modifier.padding(24.dp)) }
            }
        }
    }
}
