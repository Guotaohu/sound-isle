package com.guotaohu.soundisle.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.guotaohu.soundisle.core.clock
import com.guotaohu.soundisle.library.Track
import com.guotaohu.soundisle.playback.Playback

/** Capsule buttons: soft white for the main action, faint glass for the rest. */
@Composable
fun Pill(text: String, icon: ImageVector? = null, prominent: Boolean = false, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.96f else 1f, tween(120), label = "pill")
    val shape = RoundedCornerShape(50)
    Row(
        modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(shape)
            .background(if (prominent) Palette.accent else Palette.glass)
            .then(if (prominent) Modifier else Modifier.border(1.dp, Palette.hairline, shape))
            .clickable(interactionSource = source, indication = null, onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
    ) {
        val color = if (prominent) Palette.ink else Palette.text
        if (icon != null) {
            Icon(icon, null, tint = color, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp))
        }
        Text(text, color = color, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}

/** A round icon button without a box around it; it dims a little while pressed. */
@Composable
fun GlyphButton(icon: ImageVector, size: Int = 24, tint: Color = Palette.text, enabled: Boolean = true,
                modifier: Modifier = Modifier, description: String? = null, onClick: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.86f else 1f, tween(120), label = "glyph")
    Box(
        modifier
            .size((size + 20).dp)
            .clip(CircleShape)
            .clickable(interactionSource = source, indication = null, enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            icon, description, tint = if (enabled) tint else tint.copy(alpha = 0.3f),
            modifier = Modifier.size(size.dp).graphicsLayer { scaleX = scale; scaleY = scale; alpha = if (pressed) 0.7f else 1f },
        )
    }
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier) {
    Text(text, color = Palette.text, fontSize = 20.sp, fontWeight = FontWeight.Bold, modifier = modifier.padding(horizontal = 20.dp, vertical = 8.dp))
}

/** One action of a song's menu. */
data class TrackAction(val label: String, val run: () -> Unit)

/**
 * A song in a list. Tap plays; long-press opens the song's menu.
 * [leading] is a track number or a small cover, depending on where the list is.
 */
@Composable
fun TrackRow(
    track: Track,
    favorite: Boolean,
    subtitle: String = "${track.artist} · ${track.album}",
    number: String? = null,
    showCover: Boolean = true,
    actions: List<TrackAction> = emptyList(),
    onClick: () -> Unit,
) {
    var menu by remember { mutableStateOf(false) }
    val playing = Playback.current?.id == track.id
    Box {
        Row(
            Modifier
                .fillMaxWidth()
                .combinedClickable(onClick = onClick, onLongClick = { if (actions.isNotEmpty()) menu = true })
                .padding(horizontal = 20.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            when {
                showCover -> Cover(track.artwork, Modifier.size(46.dp), radius = 6.dp)
                number != null -> Box(Modifier.width(28.dp), contentAlignment = Alignment.CenterStart) {
                    if (playing) Icon(Icons.Rounded.GraphicEq, null, tint = Palette.accent, modifier = Modifier.size(18.dp))
                    else Text(number, color = Palette.tertiary, fontSize = 14.sp)
                }
            }
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    track.title, color = if (playing) Palette.accent else Palette.text, fontSize = 16.sp,
                    fontWeight = if (playing) FontWeight.SemiBold else FontWeight.Normal,
                    maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
                if (subtitle.isNotEmpty()) {
                    Text(subtitle, color = Palette.secondary, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            if (favorite) {
                Spacer(Modifier.width(8.dp))
                Icon(Icons.Rounded.Favorite, null, tint = Palette.secondary, modifier = Modifier.size(14.dp))
            }
            Spacer(Modifier.width(10.dp))
            Text(clock(track.durationMs / 1000.0), color = Palette.tertiary, fontSize = 13.sp)
        }
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
            actions.forEach { action ->
                DropdownMenuItem(text = { Text(action.label) }, onClick = { menu = false; action.run() })
            }
        }
    }
}

@Composable
fun EmptyNote(title: String, note: String, modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit = {}) {
    Column(modifier.padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(title, color = Palette.text, fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.height(8.dp))
        Text(note, color = Palette.secondary, fontSize = 14.sp, lineHeight = 20.sp)
        Spacer(Modifier.height(20.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), content = content)
    }
}

val ListBottom = PaddingValues(bottom = 120.dp)
