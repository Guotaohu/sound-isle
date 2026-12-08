package com.guotaohu.soundisle.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp

/** Transport glyphs drawn after Apple Music: solid, softly rounded triangles and bars. */
object Glyphs {
    private fun glyph(name: String, block: ImageVector.Builder.() -> Unit): ImageVector =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).apply(block).build()

    private val fill = SolidColor(Color.White)

    val Play: ImageVector = glyph("Play") {
        path(fill = fill, stroke = fill, strokeLineWidth = 2.2f, strokeLineJoin = StrokeJoin.Round) {
            moveTo(7.2f, 4.6f)
            lineTo(19.2f, 12f)
            lineTo(7.2f, 19.4f)
            close()
        }
    }

    val Pause: ImageVector = glyph("Pause") {
        path(fill = fill, stroke = fill, strokeLineWidth = 1.6f, strokeLineJoin = StrokeJoin.Round) {
            moveTo(6.4f, 4.4f); lineTo(9.6f, 4.4f); lineTo(9.6f, 19.6f); lineTo(6.4f, 19.6f); close()
            moveTo(14.4f, 4.4f); lineTo(17.6f, 4.4f); lineTo(17.6f, 19.6f); lineTo(14.4f, 19.6f); close()
        }
    }

    val Forward: ImageVector = glyph("Forward") {
        path(fill = fill, stroke = fill, strokeLineWidth = 1.6f, strokeLineJoin = StrokeJoin.Round) {
            moveTo(2.6f, 6.2f); lineTo(11.8f, 12f); lineTo(2.6f, 17.8f); close()
            moveTo(12.2f, 6.2f); lineTo(21.4f, 12f); lineTo(12.2f, 17.8f); close()
        }
    }

    val Backward: ImageVector = glyph("Backward") {
        path(fill = fill, stroke = fill, strokeLineWidth = 1.6f, strokeLineJoin = StrokeJoin.Round) {
            moveTo(21.4f, 6.2f); lineTo(12.2f, 12f); lineTo(21.4f, 17.8f); close()
            moveTo(11.8f, 6.2f); lineTo(2.6f, 12f); lineTo(11.8f, 17.8f); close()
        }
    }

    /** A speech bubble with a quote mark, like Apple Music's lyrics button. */
    val Lyrics: ImageVector = glyph("Lyrics") {
        path(stroke = fill, strokeLineWidth = 1.8f, strokeLineJoin = StrokeJoin.Round, strokeLineCap = StrokeCap.Round) {
            moveTo(5f, 4.5f); lineTo(19f, 4.5f)
            quadTo(20.5f, 4.5f, 20.5f, 6f); lineTo(20.5f, 15f)
            quadTo(20.5f, 16.5f, 19f, 16.5f); lineTo(10f, 16.5f)
            lineTo(6f, 20f); lineTo(6f, 16.5f); lineTo(5f, 16.5f)
            quadTo(3.5f, 16.5f, 3.5f, 15f); lineTo(3.5f, 6f)
            quadTo(3.5f, 4.5f, 5f, 4.5f); close()
        }
        path(fill = fill) {
            moveTo(8.2f, 8.2f); lineTo(11f, 8.2f); lineTo(11f, 11f); lineTo(9.8f, 13.2f); lineTo(8.6f, 13.2f); lineTo(9.6f, 11f); lineTo(8.2f, 11f); close()
            moveTo(13f, 8.2f); lineTo(15.8f, 8.2f); lineTo(15.8f, 11f); lineTo(14.6f, 13.2f); lineTo(13.4f, 13.2f); lineTo(14.4f, 11f); lineTo(13f, 11f); close()
        }
    }
}
