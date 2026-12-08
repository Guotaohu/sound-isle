package com.guotaohu.soundisle

import android.app.Application
import com.guotaohu.soundisle.library.Library
import com.guotaohu.soundisle.library.LyricsStore
import com.guotaohu.soundisle.playback.Playback

class SoundIsleApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Prefs.init(this)
        LyricsStore.init(this)
        Library.init(this)
        Playback.init(this)
    }
}
