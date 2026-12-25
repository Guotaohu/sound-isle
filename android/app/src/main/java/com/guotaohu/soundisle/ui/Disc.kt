package com.guotaohu.soundisle.ui

import android.view.HapticFeedbackConstants
import android.view.View
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.dp
import com.guotaohu.soundisle.Prefs
import kotlin.math.exp

/** A light tap in the hand, like a record edge passing under the finger. */
fun tick(view: View) {
    if (Prefs.haptics.value) view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
}

/**
 * The album's disc, turning while the music plays. It has weight: it slows to a stop when the music pauses and
 * speeds up again when it plays. The light on it stays still, like on a real CD. As in the Mac app.
 */
@Composable
fun Disc(artwork: String?, turning: Boolean, modifier: Modifier = Modifier) {
    var angle by remember { mutableFloatStateOf(0f) }
    var speed by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(turning) {
        var last = 0L
        while (turning || speed > 0.01f) {
            withFrameNanos { now ->
                if (last != 0L) {
                    val passed = ((now - last) / 1e9f).coerceAtMost(0.1f)
                    val settle = if (!Prefs.discInertia.value) 0.001f else if (turning) 0.45f else 0.7f
                    speed += ((if (turning) 1f else 0f) - speed) * (1 - exp(-passed / settle))
                    angle = (angle + passed * 40f * speed) % 360f
                }
                last = now
            }
        }
        speed = 0f
    }
    Box(modifier.aspectRatio(1f).shadow(14.dp, CircleShape), contentAlignment = Alignment.Center) {
        Cover(artwork, Modifier.fillMaxSize().graphicsLayer { rotationZ = angle }, round = true)
        // Turned half round, so the place where the gradient begins and ends lies behind the cover.
        Box(Modifier.fillMaxSize().graphicsLayer { rotationZ = 180f }.clip(CircleShape).background(Brush.sweepGradient(listOf(
            Color.Transparent, Color.Cyan.copy(alpha = 0.20f), Color.Transparent, Color(0xFFFF80C0).copy(alpha = 0.16f), Color.Transparent,
            Color.Yellow.copy(alpha = 0.14f), Color.Transparent, Color.White.copy(alpha = 0.18f), Color.Transparent))))
        Box(Modifier.fillMaxSize(0.34f).clip(CircleShape).background(Color.White.copy(alpha = 0.24f)).border(1.dp, Color.White.copy(alpha = 0.38f), CircleShape))
        Box(Modifier.fillMaxSize(0.22f).border(1.dp, Color.White.copy(alpha = 0.2f), CircleShape))
        Box(Modifier.fillMaxSize(0.105f).clip(CircleShape).background(Palette.ground))
    }
}
