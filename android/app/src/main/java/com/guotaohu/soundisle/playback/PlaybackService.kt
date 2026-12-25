package com.guotaohu.soundisle.playback

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.guotaohu.soundisle.R
import com.guotaohu.soundisle.ui.MainActivity

/** Keeps music playing in the background, with the notification, lock screen controls and headset buttons. */
class PlaybackService : MediaSessionService() {
    private var session: MediaSession? = null

    override fun onCreate() {
        super.onCreate()
        Playback.init(this)
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        session = MediaSession.Builder(this, Playback.player).setSessionActivity(open).build()
    }

    /** Started from the home screen widget: Android wants a notification at once; the media one replaces it. */
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == FROM_WIDGET) {
            val channel = DefaultMediaNotificationProvider.DEFAULT_CHANNEL_ID
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(NotificationChannel(channel, "正在播放", NotificationManager.IMPORTANCE_LOW))
            val note = Notification.Builder(this, channel).setSmallIcon(R.drawable.ic_play).setContentTitle("声屿").build()
            startForeground(DefaultMediaNotificationProvider.DEFAULT_NOTIFICATION_ID, note)
        }
        return super.onStartCommand(intent, flags, startId)
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    override fun onTaskRemoved(rootIntent: Intent?) {
        val player = Playback.player
        if (!player.playWhenReady || player.mediaItemCount == 0) stopSelf()
    }

    override fun onDestroy() {
        session?.release()
        session = null
        super.onDestroy()
    }

    companion object {
        private const val FROM_WIDGET = "com.guotaohu.soundisle.FROM_WIDGET"

        /** While the app is in the background; allowed for a moment after a tap on the widget. */
        fun startFromWidget(context: Context) {
            context.startForegroundService(Intent(context, PlaybackService::class.java).setAction(FROM_WIDGET))
        }

        fun start(context: Context) {
            runCatching { context.startService(Intent(context, PlaybackService::class.java)) }
        }
    }
}
