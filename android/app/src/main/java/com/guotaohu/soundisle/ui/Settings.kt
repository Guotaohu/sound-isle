package com.guotaohu.soundisle.ui

import android.net.Uri
import android.provider.DocumentsContract
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.selection.toggleable
import androidx.compose.ui.semantics.Role
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.TextButton
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.guotaohu.soundisle.BuildConfig
import com.guotaohu.soundisle.Prefs
import com.guotaohu.soundisle.library.Library
import com.guotaohu.soundisle.playback.Playback
import com.guotaohu.soundisle.update.UpdateState
import com.guotaohu.soundisle.update.Updater
import kotlinx.coroutines.launch

/** 设置: the same groups as the Mac app's settings window, for what applies on a phone. */
@Composable
fun SettingsScreen(nav: Nav, addFolder: () -> Unit) {
    val scope = rememberCoroutineScope()
    val folders by Library.folders.collectAsState()
    var showInfo by remember { mutableStateOf(false) }
    val scan by Library.scan.collectAsState()

    if (showInfo) {
        val snapshot by Library.snapshot.collectAsState()
        AlertDialog(
            onDismissRequest = { showInfo = false },
            title = { Text("声屿 " + BuildConfig.VERSION_NAME) },
            text = {
                Column {
                    Text("${snapshot.tracks.size} 首歌曲 · ${snapshot.albums.size} 张专辑 · ${snapshot.artists.size} 位歌手")
                    Spacer(Modifier.height(16.dp))
                    Text("音频解码使用 FFmpeg（LGPL 2.1+）")
                }
            },
            confirmButton = { TextButton(onClick = { showInfo = false }) { Text("关闭") } },
        )
    }

    Column(Modifier.fillMaxSize()) {
        BackBar(nav, "设置")
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
            Group("音乐文件夹") {
                folders.forEachIndexed { i, folder ->
                    if (i > 0) Line()
                    Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(folderName(folder), color = Palette.text, fontSize = 15.sp, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                        GlyphButton(Icons.Rounded.Close, size = 18, tint = Palette.tertiary, description = "移除文件夹") { Library.removeFolder(folder) }
                    }
                }
                if (folders.isNotEmpty()) Line()
                Action("添加音乐文件夹", Icons.Rounded.Add, onClick = addFolder)
                Line()
                Action(if (scan != null) "正在读取… ${scan!!.files} 个文件" else "重新读取音乐文件夹", Icons.Rounded.Refresh) {
                    if (scan == null) Library.rescan()
                }
                val hidden by Library.hidden.collectAsState()
                if (hidden.isNotEmpty()) {
                    Line()
                    Action("找回移出的 ${hidden.size} 首歌曲", null) { Library.showHidden() }
                }
            }
            Group("播放") {
                Toggle("启动时恢复上次播放", "resumeLastTrack", Prefs.resumeLastTrack)
            }
            Group("歌词") {
                Sizes("播放页歌词字号", "lyricSize", Prefs.lyricSize.floatValue, listOf("小" to 19f, "中" to 22f, "大" to 26f))
                Line()
                Sizes("沉浸歌词字号", "immersiveLyricSize", Prefs.immersiveLyricSize.floatValue, listOf("小" to 26f, "中" to 30f, "大" to 36f))
            }
            Group("外观") {
                Toggle("背景随封面变色", "coverTint", Prefs.coverTint)
                Line()
                Toggle("沉浸歌词动态背景", "flowingBackground", Prefs.flowingBackground)
                Line()
                Toggle("暂停时调暗背景", "pauseDim", Prefs.pauseDim)
                Line()
                Toggle("唱片旋转惯性", "discInertia", Prefs.discInertia)
                Line()
                Toggle("轻微振动", "haptics", Prefs.haptics)
            }
            Group("联网") {
                Toggle("优先使用国内音乐源", "domesticFirst", Prefs.domesticFirst)
                Line()
                Toggle("自动搜索歌词", "autoLyrics", Prefs.autoLyrics) {
                    if (it) Playback.retryLyrics(manual = false)
                }
                Line()
                Toggle("自动补全专辑年份", "albumYearsOnline", Prefs.albumYearsOnline) {
                    if (it) Library.findYears(retryMissing = true)
                }
                Line()
                Toggle("自动获取专辑封面", "albumCoversOnline", Prefs.albumCoversOnline) {
                    if (it) Library.findCovers(retryMissing = true)
                }
                Line()
                Toggle("自动获取歌手照片", "artistPhotosOnline", Prefs.artistPhotosOnline) {
                    if (it) Library.findPhotos()
                }
                Line()
                Action("清除并重新获取歌手照片", Icons.Rounded.Refresh) { Library.resetPhotos() }
            }
            Group("版本与更新") {
                Toggle("自动检查更新", "checkUpdates", Prefs.checkUpdates)
                Line()
                Action("检查更新 · v${BuildConfig.VERSION_NAME}", null) {
                    scope.launch { Updater.check(manual = true) }
                }
                when (Updater.state) {
                    UpdateState.Checking -> Note("正在检查…")
                    UpdateState.Latest -> Note("已经是最新版本")
                    is UpdateState.Downloading, is UpdateState.Ready -> Action("查看更新进度", null) { Updater.showing = true }
                    else -> Unit
                }
                Line()
                Action("关于声屿", null) { showInfo = true }
            }
            Spacer(Modifier.height(140.dp))
        }
    }
}

/** "Music/周杰伦" from a folder's address. */
private fun folderName(uri: String): String = runCatching {
    val id = DocumentsContract.getTreeDocumentId(Uri.parse(uri))
    val volume = id.substringBefore(':')
    val path = id.substringAfter(':', "")
    val place = if (volume == "primary") "手机存储" else "存储卡"
    if (path.isEmpty()) place else "$place / $path"
}.getOrDefault(uri)

@Composable
private fun Group(title: String, content: @Composable ColumnScope.() -> Unit) {
    Text(title, color = Palette.secondary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 8.dp, top = 18.dp, bottom = 8.dp))
    val shape = RoundedCornerShape(14.dp)
    Column(Modifier.fillMaxWidth().clip(shape).background(Color.White.copy(alpha = 0.045f)).border(1.dp, Color.White.copy(alpha = 0.05f), shape), content = content)
}

@Composable
private fun Line() = HorizontalDivider(Modifier.padding(start = 16.dp), color = Color.White.copy(alpha = 0.06f))

@Composable
private fun Note(text: String) {
    Text(text, color = Palette.tertiary, fontSize = 12.sp, lineHeight = 17.sp, modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp))
}

@Composable
private fun Toggle(title: String, key: String, state: MutableState<Boolean>, changed: (Boolean) -> Unit = {}) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 52.dp)
            .toggleable(value = state.value, role = Role.Switch) {
                Prefs.set(key, state, it)
                changed(it)
            }
            .padding(horizontal = 16.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, color = Palette.text, fontSize = 15.sp, modifier = Modifier.weight(1f))
        Spacer(Modifier.width(12.dp))
        Switch(
            checked = state.value,
            onCheckedChange = null,
            colors = SwitchDefaults.colors(
                checkedThumbColor = Palette.ink, checkedTrackColor = Palette.accent,
                uncheckedThumbColor = Palette.secondary, uncheckedTrackColor = Color.White.copy(alpha = 0.08f),
                uncheckedBorderColor = Color.White.copy(alpha = 0.12f),
            ),
        )
    }
}

@Composable
private fun Sizes(title: String, key: String, value: Float, choices: List<Pair<String, Float>>) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, color = Palette.text, fontSize = 15.sp, modifier = Modifier.weight(1f))
        Row(Modifier.clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.06f)).padding(3.dp)) {
            choices.forEach { (label, size) ->
                val selected = value == size
                Text(
                    label, color = if (selected) Palette.ink else Palette.secondary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.clip(RoundedCornerShape(50)).background(if (selected) Palette.accent else Color.Transparent)
                        .clickable { Prefs.setSize(key, size) }.padding(horizontal = 14.dp, vertical = 6.dp),
                )
            }
        }
    }
}

@Composable
private fun Action(title: String, icon: androidx.compose.ui.graphics.vector.ImageVector?, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 13.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, color = Palette.text, fontSize = 15.sp, modifier = Modifier.weight(1f))
        if (icon != null) androidx.compose.material3.Icon(icon, null, tint = Palette.secondary, modifier = Modifier.padding(start = 8.dp))
    }
}
