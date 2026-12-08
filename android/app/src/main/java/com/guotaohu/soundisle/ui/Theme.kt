package com.guotaohu.soundisle.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.abs
import kotlin.math.min
import kotlin.math.roundToInt

/** Dark only, restrained: soft white for emphasis; colour comes from the album covers. */
object Palette {
    val ground = Color(0xFF121110)
    val sidebar = Color(0xFF0E0D0C)
    val accent = Color(0xFFF0F0F0)
    val ink = Color(0xFF1A1817)
    val text = Color(0xFFF2F0ED)
    val secondary = Color(0xFFF2F0ED).copy(alpha = 0.58f)
    val tertiary = Color(0xFFF2F0ED).copy(alpha = 0.34f)
    val hairline = Color.White.copy(alpha = 0.08f)
    val glass = Color.White.copy(alpha = 0.07f)
}

@Composable
fun SoundIsleTheme(content: @Composable () -> Unit) {
    val scheme = darkColorScheme(
        primary = Palette.accent, onPrimary = Palette.ink,
        secondary = Palette.accent, onSecondary = Palette.ink,
        background = Palette.ground, onBackground = Palette.text,
        surface = Color(0xFF1C1A19), onSurface = Palette.text,
        surfaceVariant = Color(0xFF26231F), onSurfaceVariant = Palette.secondary,
        surfaceContainer = Color(0xFF1E1C1A), surfaceContainerHigh = Color(0xFF252220),
        outline = Palette.hairline,
    )
    val type = Typography(
        titleLarge = TextStyle(fontSize = 22.sp, fontWeight = FontWeight.SemiBold),
        titleMedium = TextStyle(fontSize = 17.sp, fontWeight = FontWeight.SemiBold),
        bodyLarge = TextStyle(fontSize = 16.sp),
        bodyMedium = TextStyle(fontSize = 14.sp),
        labelMedium = TextStyle(fontSize = 12.sp, fontWeight = FontWeight.Medium),
    )
    MaterialTheme(colorScheme = scheme, typography = type, content = content)
}

/** An album cover, or a quiet placeholder with a note. */
@Composable
fun Cover(path: String?, modifier: Modifier = Modifier, radius: Dp = 10.dp, round: Boolean = false) {
    val shape: Shape = if (round) CircleShape else RoundedCornerShape(radius)
    Box(
        modifier
            .aspectRatio(1f)
            .clip(shape)
            .background(Brush.linearGradient(listOf(Color(0xFF3A342C), Color(0xFF1F1D1B))))
            .border(1.dp, Color.White.copy(alpha = 0.07f), shape),
        contentAlignment = Alignment.Center,
    ) {
        if (path != null) {
            AsyncImage(model = File(path), contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        } else {
            Icon(
                if (round) Icons.Rounded.Person else Icons.Rounded.MusicNote, null,
                tint = Color(0xFFE8D6B5).copy(alpha = 0.55f), modifier = Modifier.fillMaxSize(0.32f),
            )
        }
    }
}

/** Colours taken from a cover: a dark ground for backgrounds, and a tiny copy that blurs into soft colour fields. */
class CoverLook(val ground: Color, val glow: Color, val wash: Bitmap?)

object CoverLooks {
    private val cache = LruCache<String, CoverLook>(48)
    val neutral = CoverLook(Color(0xFF171513), Color(0xFF3B342D), null)

    suspend fun load(path: String?): CoverLook {
        if (path == null) return neutral
        cache.get(path)?.let { return it }
        return withContext(Dispatchers.Default) {
            val look = runCatching { make(path) }.getOrNull() ?: neutral
            cache.put(path, look)
            look
        }
    }

    private fun make(path: String): CoverLook {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        var sample = 1
        while (min(bounds.outWidth, bounds.outHeight) / (sample * 2) >= 64) sample *= 2
        val source = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample }) ?: return neutral
        val small = Bitmap.createScaledBitmap(source, 40, 40, true)
        val wash = soften(source)
        if (source != small && source != wash) source.recycle()

        // Same idea as the Mac app (Appearance.swift): the most colourful hues, weighted by saturation.
        val scores = DoubleArray(24)
        val sats = DoubleArray(24)
        val vals = DoubleArray(24)
        val hsv = FloatArray(3)
        for (y in 0 until 40) for (x in 0 until 40) {
            val pixel = small.getPixel(x, y)
            android.graphics.Color.colorToHSV(pixel, hsv)
            val s = hsv[1].toDouble()
            val b = hsv[2].toDouble()
            if (android.graphics.Color.alpha(pixel) < 128 || s < 0.16 || b < 0.13) continue
            val bucket = (hsv[0] / 360f * 24).roundToInt() % 24
            val weight = s * s * (0.25 + b)
            scores[bucket] += weight
            sats[bucket] += s * weight
            vals[bucket] += b * weight
        }
        small.recycle()
        val best = scores.indices.maxByOrNull { scores[it] } ?: 0
        if (scores[best] <= 2.5) return CoverLook(neutral.ground, neutral.glow, wash)
        val hue = best / 24f * 360f
        val sat = (sats[best] / scores[best]).toFloat()
        val bright = (vals[best] / scores[best]).toFloat()
        val ground = Color.hsv(hue, (0.10f + sat * 0.22f).coerceIn(0f, 1f), 0.11f)
        val glow = Color.hsv(hue, (0.22f + sat * 0.45f).coerceIn(0f, 1f), (0.22f + bright * 0.16f).coerceIn(0f, 1f))
        return CoverLook(ground, glow, wash)
    }

    /**
     * A tiny copy of the cover, blurred once here: scaled up on screen it turns into soft colour fields,
     * so the background needs no live blur (cheap, and the same on every Android version).
     */
    private fun soften(source: Bitmap): Bitmap {
        val tiny = Bitmap.createScaledBitmap(source, 16, 16, true)
        val size = 64
        val grown = Bitmap.createScaledBitmap(tiny, size, size, true)
        if (tiny != source) tiny.recycle()
        val pixels = IntArray(size * size)
        grown.getPixels(pixels, 0, size, 0, 0, size, size)
        repeat(3) { boxBlur(pixels, size, 5) }
        val out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        out.setPixels(pixels, 0, size, 0, 0, size, size)
        grown.recycle()
        return out
    }

    private fun boxBlur(p: IntArray, n: Int, r: Int) {
        val tmp = IntArray(p.size)
        for (pass in 0..1) {
            val src = if (pass == 0) p else tmp
            val dst = if (pass == 0) tmp else p
            for (line in 0 until n) for (i in 0 until n) {
                var a = 0; var rr = 0; var g = 0; var b = 0; var count = 0
                for (k in -r..r) {
                    val j = (i + k).coerceIn(0, n - 1)
                    val c = if (pass == 0) src[line * n + j] else src[j * n + line]
                    a += c ushr 24; rr += (c shr 16) and 0xFF; g += (c shr 8) and 0xFF; b += c and 0xFF; count++
                }
                val v = ((a / count) shl 24) or ((rr / count) shl 16) or ((g / count) shl 8) or (b / count)
                if (pass == 0) dst[line * n + i] = v else dst[i * n + line] = v
            }
        }
    }

    /** Hue distance helper kept for symmetry with the Mac code. */
    fun hueDistance(a: Int, b: Int) = min(abs(a - b), 24 - abs(a - b))
}

@Composable
fun rememberCoverLook(path: String?): State<CoverLook> =
    produceState(initialValue = CoverLooks.neutral, path) { value = CoverLooks.load(path) }

/** The ground colour of the cover, changing smoothly from song to song. */
@Composable
fun animatedGround(path: String?, enabled: Boolean = true): Color {
    val look by rememberCoverLook(if (enabled) path else null)
    val color by animateColorAsState(look.ground, tween(900), label = "ground")
    return color
}
