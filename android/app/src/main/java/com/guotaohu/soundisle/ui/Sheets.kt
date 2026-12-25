package com.guotaohu.soundisle.ui

import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.guotaohu.soundisle.core.clock
import com.guotaohu.soundisle.library.Library
import com.guotaohu.soundisle.library.Track
import com.guotaohu.soundisle.library.shareSong
import com.guotaohu.soundisle.net.MusicServices
import com.guotaohu.soundisle.net.WikiResult
import com.guotaohu.soundisle.playback.Playback
import kotlinx.coroutines.launch
import java.util.Locale
import kotlin.math.abs

/** Things that lie over any page. */
object Overlays {
    /** The song whose 歌曲信息 are shown. */
    var inspected by mutableStateOf<Track?>(null)
}

@Composable
private fun Sheet(title: String, onClose: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    ModalBottomSheet(onDismissRequest = onClose, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = Color(0xFF1E1C1A), contentColor = Palette.text) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 22.dp).navigationBarsPadding()) {
            Text(title, fontSize = 19.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(bottom = 14.dp))
            content()
            Spacer(Modifier.height(18.dp))
        }
    }
}

/** "手机存储 / Music/周杰伦/七里香.flac" */
private fun place(track: Track): String = runCatching {
    val id = DocumentsContract.getDocumentId(Uri.parse(track.uri))
    (if (id.startsWith("primary:")) "手机存储 / " else "存储卡 / ") + id.substringAfter(':')
}.getOrDefault(track.fileName)

@Composable
fun SongInfoSheet(track: Track, onClose: () -> Unit) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    var confirming by remember { mutableStateOf(false) }
    val facts = listOf(
        "格式" to listOf(track.format, track.codec.takeIf { !it.equals(track.format, true) } ?: "").filter { it.isNotEmpty() }.joinToString(" · "),
        "时长" to clock(track.durationMs / 1000.0),
        "采样率" to (track.sampleRate?.let { "$it Hz" } ?: ""),
        "位深" to (track.bits?.let { "$it bit" } ?: ""),
        "声道" to (track.channels?.toString() ?: ""),
        "码率" to (track.bitRate?.let { "${it / 1000} kbps" } ?: ""),
        "流派" to (track.genre ?: ""), "发行日期" to (track.year ?: ""), "唱片公司" to (track.label ?: ""),
        "位置" to place(track),
    ).filter { it.second.isNotEmpty() }
    Sheet("歌曲信息", onClose) {
        Column(Modifier.heightIn(max = 520.dp).verticalScroll(rememberScrollState())) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Cover(track.artwork, Modifier.size(62.dp), radius = 8.dp)
                Spacer(Modifier.width(14.dp))
                Column {
                    Text(track.title, fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
                    Text("${track.artist} · ${track.album}", color = Palette.secondary, fontSize = 14.sp)
                }
            }
            Spacer(Modifier.height(14.dp))
            SelectionContainer {
                Column {
                    facts.forEach { (name, value) ->
                        Row(Modifier.padding(vertical = 5.dp)) {
                            Text(name, color = Palette.tertiary, fontSize = 14.sp, modifier = Modifier.width(76.dp))
                            Text(value, fontSize = 14.sp)
                        }
                    }
                }
            }
            Spacer(Modifier.height(16.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Pill("分享", Icons.Rounded.Share) { scope.launch { shareSong(context, track) } }
                Pill("移出音乐库") { confirming = true }
            }
        }
    }
    if (confirming) {
        AlertDialog(
            onDismissRequest = { confirming = false }, containerColor = Color(0xFF1E1C1A),
            title = { Text("移出音乐库？") }, text = { Text("手机里的音乐文件会保留。以后可以在设置里找回。") },
            confirmButton = { TextButton(onClick = { Library.hide(track.id); confirming = false; onClose() }) { Text("移出") } },
            dismissButton = { TextButton(onClick = { confirming = false }) { Text("取消") } },
        )
    }
}

/** Move the lyrics earlier or later for this song. */
@Composable
fun LyricTimingSheet(onClose: () -> Unit) = Sheet("歌词时间", onClose) {
    val value = Playback.lyricOffset
    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(if (value == 0.0) "未调整" else (if (value < 0) "提前 " else "延后 ") + String.format(Locale.ROOT, "%.1f 秒", abs(value)),
            fontSize = 22.sp, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.height(16.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(-0.5, -0.1, 0.1, 0.5).forEach { step ->
                Pill((if (step < 0) "早 " else "晚 ") + abs(step)) { Playback.adjustLyrics(step) }
            }
        }
        TextButton(onClick = { Playback.adjustLyrics(0.0) }, enabled = value != 0.0) { Text("恢复原来的时间") }
    }
}

/** 专辑资料 / 歌手资料: one quiet row that opens into the encyclopedia text. */
@Composable
fun ProfileCard(key: String, kind: String, term: String, facts: String = "") {
    val profiles by Library.profiles.collectAsState()
    val profile = profiles[key]
    var open by rememberSaveable(key) { mutableStateOf(false) }
    var whole by rememberSaveable(key) { mutableStateOf(false) }
    var searching by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val turn by animateFloatAsState(if (open) 180f else 0f, label = "arrow")
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Color.White.copy(alpha = 0.045f)).animateContentSize()) {
        Row(Modifier.fillMaxWidth().clickable { open = !open }.padding(horizontal = 16.dp, vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(kind + "资料", color = Palette.text, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.width(10.dp))
            Text(if (open) "" else profile?.extract?.replace('\n', ' ') ?: facts, color = Palette.secondary, fontSize = 13.sp, maxLines = 1,
                overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
            Icon(Icons.Rounded.KeyboardArrowDown, if (open) "收起" else "展开", tint = Palette.secondary, modifier = Modifier.size(18.dp).rotate(turn))
        }
        if (open) {
            Column(Modifier.padding(start = 16.dp, end = 16.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                if (profile != null) {
                    if (facts.isNotEmpty()) Text(facts, color = Palette.tertiary, fontSize = 13.sp)
                    Text(profile.extract, color = Palette.text.copy(alpha = 0.86f), fontSize = 15.sp, lineHeight = 24.sp,
                        maxLines = if (whole) Int.MAX_VALUE else 9, overflow = TextOverflow.Ellipsis, modifier = Modifier.clickable { whole = !whole })
                    Text("来自维基百科 · ${profile.title} · CC BY-SA 4.0", color = Palette.tertiary, fontSize = 12.sp, modifier = Modifier.clickable {
                        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(profile.link))) }
                    })
                } else {
                    Text("还没有${kind}简介。可以从维基百科联网查找，找到后会保存在这里。", color = Palette.secondary, fontSize = 14.sp, lineHeight = 21.sp)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Pill(if (profile == null) "联网查找简介" else "更换", Icons.Rounded.Search) { searching = true }
                    if (profile != null) Pill("移除简介") { Library.setProfile(key, null) }
                }
            }
        }
    }
    if (searching) WikiSheet(key, term) { searching = false }
}

/** Finds an article on Wikipedia for an album or a singer. */
@Composable
private fun WikiSheet(key: String, term: String, onClose: () -> Unit) = Sheet("查找百科简介", onClose) {
    var query by remember { mutableStateOf(term) }
    var locale by remember { mutableStateOf("zh") }
    var results by remember { mutableStateOf<List<WikiResult>>(emptyList()) }
    var busy by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()

    suspend fun search() {
        if (query.isBlank()) return
        busy = true
        note = null
        val found = runCatching { MusicServices.searchWiki(query, locale) }.getOrNull()
        results = found ?: emptyList()
        note = if (found == null) "暂时无法连接维基百科。" else if (found.isEmpty()) "没有找到条目，可尝试切换语言。" else null
        busy = false
    }
    LaunchedEffect(locale) { search() }

    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        BasicTextField(
            value = query, onValueChange = { query = it }, singleLine = true,
            textStyle = TextStyle(color = Palette.text, fontSize = 15.sp), cursorBrush = SolidColor(Palette.accent),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search), keyboardActions = KeyboardActions(onSearch = { scope.launch { search() } }),
            modifier = Modifier.weight(1f).clip(RoundedCornerShape(10.dp)).background(Palette.glass).padding(horizontal = 12.dp, vertical = 12.dp),
        )
        Pill(if (locale == "zh") "中文" else "English") { locale = if (locale == "zh") "en" else "zh" }
    }
    Spacer(Modifier.height(10.dp))
    if (busy) CircularProgressIndicator(Modifier.padding(16.dp).size(22.dp), color = Palette.secondary, strokeWidth = 2.dp)
    note?.let { Text(it, color = Palette.tertiary, fontSize = 14.sp, modifier = Modifier.padding(vertical = 10.dp)) }
    LazyColumn(Modifier.fillMaxWidth().heightIn(max = 360.dp)) {
        items(results, key = { it.pageId }) { result ->
            Text(result.title, fontSize = 16.sp, modifier = Modifier.fillMaxWidth().clickable(enabled = !busy) {
                scope.launch {
                    busy = true
                    val profile = runCatching { MusicServices.wikiProfile(result, locale) }
                    busy = false
                    profile.getOrNull()?.let { Library.setProfile(key, it); onClose() }
                        ?: run { note = if (profile.isFailure) "暂时无法连接维基百科。" else "这个条目没有可用简介。" }
                }
            }.padding(vertical = 13.dp))
        }
    }
}
