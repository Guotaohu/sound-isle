package com.guotaohu.soundisle.playback

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Shader
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import com.guotaohu.soundisle.R
import com.guotaohu.soundisle.library.Library
import com.guotaohu.soundisle.ui.MainActivity
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

data class WidgetState(val title: String, val artist: String, val art: String?, val playing: Boolean, val favorite: Boolean, val line: String)

/** The home screen widget: cover, song, the line being sung, and the buttons. */
class MusicWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = ids.forEach { draw(context, manager, it) }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) = draw(context, manager, id)

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (!action.startsWith(PREFIX)) return super.onReceive(context, intent)
        // The app may have just been started by this tap: wait until the last session is back.
        val pending = goAsync()
        MainScope().launch {
            try {
                withTimeoutOrNull(8000) {
                    Playback.restored.await()
                    if (Playback.current != null) press(context, action.removePrefix(PREFIX))
                }
            } finally {
                pending.finish()
            }
        }
    }

    private fun press(context: Context, button: String) {
        if (button == "favorite") {
            Playback.current?.let { Library.toggleFavorite(it.id) }
            return
        }
        if (button == "toggle" && !Playback.isPlaying) runCatching { PlaybackService.startFromWidget(context) }.onFailure { return }
        when (button) {
            "toggle" -> Playback.toggle()
            "next" -> Playback.next()
            "previous" -> Playback.previous()
        }
    }

    companion object {
        private const val PREFIX = "com.guotaohu.soundisle.widget."
        private var state: WidgetState? = null
        private var picture: Bitmap? = null

        /** Called whenever the song, the line or the state changes. */
        fun show(context: Context, now: WidgetState) {
            if (now == state) return
            if (now.art != state?.art || picture == null) picture = now.art?.let { runCatching { rounded(it) }.getOrNull() }
            state = now
            val manager = AppWidgetManager.getInstance(context) ?: return
            manager.getAppWidgetIds(ComponentName(context, MusicWidget::class.java)).forEach { draw(context, manager, it) }
        }

        private fun draw(context: Context, manager: AppWidgetManager, id: Int) {
            val small = manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 300) < 220
            val views = RemoteViews(context.packageName, if (small) R.layout.widget_small else R.layout.widget_wide)
            val now = state
            views.setTextViewText(R.id.title, now?.title ?: "声屿")
            views.setTextViewText(R.id.words, now?.let { if (it.playing && it.line.isNotEmpty()) it.line else it.artist } ?: "点一下，继续听歌")
            if (picture != null) views.setImageViewBitmap(R.id.cover, picture) else views.setImageViewResource(R.id.cover, R.drawable.widget_cover)
            val playing = now?.playing == true
            views.setImageViewResource(R.id.toggle, if (playing) R.drawable.ic_pause else R.drawable.ic_play)
            views.setContentDescription(R.id.toggle, if (playing) "暂停" else "播放")
            fun button(view: Int, name: String) = views.setOnClickPendingIntent(view, PendingIntent.getBroadcast(
                context, 0, Intent(context, MusicWidget::class.java).setAction(PREFIX + name),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            button(R.id.toggle, "toggle")
            if (!small) {
                button(R.id.previous, "previous")
                button(R.id.next, "next")
                button(R.id.favorite, "favorite")
                views.setImageViewResource(R.id.favorite, if (now?.favorite == true) R.drawable.ic_heart_fill else R.drawable.ic_heart)
                views.setViewVisibility(R.id.favorite, if (now == null) View.INVISIBLE else View.VISIBLE)
            }
            val open = Intent(context, MainActivity::class.java).putExtra(MainActivity.OPEN, "player").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            views.setOnClickPendingIntent(R.id.card, PendingIntent.getActivity(context, 1, open,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            runCatching { manager.updateAppWidget(id, views) }
        }

        /** A small square cover with round corners, light enough to send to the launcher. */
        private fun rounded(path: String): Bitmap? {
            val side = 280
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            val short = minOf(bounds.outWidth, bounds.outHeight)
            if (short <= 0) return null
            val source = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = maxOf(1, short / side) }) ?: return null
            val edge = minOf(source.width, source.height)
            val square = Bitmap.createBitmap(source, (source.width - edge) / 2, (source.height - edge) / 2, edge, edge)
            val scaled = Bitmap.createScaledBitmap(square, side, side, true)
            val out = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = BitmapShader(scaled, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP) }
            Canvas(out).drawRoundRect(0f, 0f, side.toFloat(), side.toFloat(), 30f, 30f, paint)
            return out
        }
    }
}
