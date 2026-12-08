package com.guotaohu.soundisle.ui

import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.guotaohu.soundisle.library.Album
import com.guotaohu.soundisle.library.LibrarySnapshot

/** Albums along the years, grouped by decade; albums without a year come last. */
@Composable
fun TimelineView(snapshot: LibrarySnapshot, nav: Nav) {
    val years = remember(snapshot) {
        snapshot.albums.groupBy { it.year }.toList()
            .sortedWith(compareBy<Pair<Int?, List<Album>>> { it.first == null }.thenBy { it.first ?: 0 })
    }
    if (years.isEmpty()) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Text("还没有专辑", color = Palette.tertiary) }
        return
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 130.dp)) {
        var lastDecade: Int? = -1
        for ((year, albums) in years) {
            val decade = year?.let { it / 10 * 10 }
            if (decade != lastDecade) {
                lastDecade = decade
                stickyHeader(key = "d-$decade") {
                    Text(
                        if (decade == null) "年份未知" else "$decade 年代",
                        color = Palette.text, fontSize = 22.sp, fontWeight = FontWeight.Bold,
                        modifier = Modifier.fillMaxWidth().background(Palette.ground.copy(alpha = 0.94f))
                            .padding(start = 20.dp, top = 14.dp, bottom = 8.dp),
                    )
                }
            }
            item(key = "y-$year") { YearRow(year, albums, nav) }
        }
    }
}

@Composable
private fun YearRow(year: Int?, albums: List<Album>, nav: Nav) {
    val line = Palette.hairline
    Row(
        Modifier
            .fillMaxWidth()
            .drawBehind {
                val x = 34.dp.toPx()
                drawLine(line, Offset(x, 0f), Offset(x, size.height), strokeWidth = 1.dp.toPx())
            }
            .padding(vertical = 8.dp),
    ) {
        Column(Modifier.width(68.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Spacer(Modifier.height(4.dp))
            Box(Modifier.padding(start = 0.dp).size(9.dp).clip(CircleShape).background(Palette.accent.copy(alpha = 0.8f)))
        }
        Column(Modifier.weight(1f)) {
            Text(year?.toString() ?: "", color = Palette.secondary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(8.dp))
            LazyRow(contentPadding = PaddingValues(end = 20.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                items(albums, key = { it.id }) { album ->
                    AlbumTile(album, Modifier.width(118.dp)) { nav.open(Screen.AlbumPage(album.id)) }
                }
            }
        }
    }
}
