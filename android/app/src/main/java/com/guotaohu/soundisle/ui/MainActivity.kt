package com.guotaohu.soundisle.ui

import android.Manifest
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import com.guotaohu.soundisle.Prefs
import com.guotaohu.soundisle.playback.PlaybackService

class MainActivity : ComponentActivity() {
    private var controller: ListenableFuture<MediaController>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
        )
        super.onCreate(savedInstanceState)
        askForNotifications()
        if (savedInstanceState == null) follow(intent)
        setContent { SoundIsleTheme { AppRoot() } }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        follow(intent)
    }

    private fun follow(intent: Intent?) {
        val open = intent?.getStringExtra(OPEN)
        val file = intent?.data?.takeIf { intent.action == Intent.ACTION_VIEW && it.scheme == "content" }
        if (open != null || file != null) wanted = Wanted(open, file)
    }

    /** What the app was opened for: "shuffle", "favorites", "search" or "player", or a music file. */
    class Wanted(val open: String?, val file: Uri?)

    companion object {
        const val OPEN = "open"
        var wanted by mutableStateOf<Wanted?>(null)
    }

    /** Connecting to the playback service keeps its notification and lock screen controls in step. */
    override fun onStart() {
        super.onStart()
        controller = MediaController.Builder(this, SessionToken(this, ComponentName(this, PlaybackService::class.java))).buildAsync()
    }

    override fun onStop() {
        controller?.let { MediaController.releaseFuture(it) }
        controller = null
        super.onStop()
    }

    /** Android 13 and later only show the playback notification when allowed; asked once. */
    private fun askForNotifications() {
        if (Build.VERSION.SDK_INT < 33) return
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        if (Prefs.string("askedNotifications") != null) return
        Prefs.putString("askedNotifications", "1")
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
    }
}
