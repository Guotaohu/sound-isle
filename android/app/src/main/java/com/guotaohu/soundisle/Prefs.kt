package com.guotaohu.soundisle

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf

/** Settings people can change (设置). Each one is kept on disk and observable from the UI. */
object Prefs {
    private lateinit var store: SharedPreferences

    fun init(context: Context) {
        store = context.getSharedPreferences("settings", Context.MODE_PRIVATE)
        resumeLastTrack.value = store.getBoolean("resumeLastTrack", true)
        lyricSize.floatValue = store.getFloat("lyricSize", 22f)
        immersiveLyricSize.floatValue = store.getFloat("immersiveLyricSize", 30f)
        flowingBackground.value = store.getBoolean("flowingBackground", true)
        pauseDim.value = store.getBoolean("pauseDim", true)
        coverTint.value = store.getBoolean("coverTint", true)
        discInertia.value = store.getBoolean("discInertia", true)
        haptics.value = store.getBoolean("haptics", true)
        domesticFirst.value = store.getBoolean("domesticFirst", java.util.TimeZone.getDefault().id in setOf("Asia/Shanghai", "Asia/Urumqi", "Asia/Chongqing", "PRC"))
        autoLyrics.value = store.getBoolean("autoLyrics", true)
        albumYearsOnline.value = store.getBoolean("albumYearsOnline", true)
        albumCoversOnline.value = store.getBoolean("albumCoversOnline", true)
        artistPhotosOnline.value = store.getBoolean("artistPhotosOnline", true)
        checkUpdates.value = store.getBoolean("checkUpdates", true)
        albumView.value = store.getString("albumView", "grid") ?: "grid"
    }

    val resumeLastTrack = mutableStateOf(true)
    val lyricSize = mutableFloatStateOf(22f)
    val immersiveLyricSize = mutableFloatStateOf(30f)
    val flowingBackground = mutableStateOf(true)
    val pauseDim = mutableStateOf(true)
    val coverTint = mutableStateOf(true)
    val discInertia = mutableStateOf(true)
    val haptics = mutableStateOf(true)
    val domesticFirst = mutableStateOf(false)
    val autoLyrics = mutableStateOf(true)
    val albumYearsOnline = mutableStateOf(true)
    val albumCoversOnline = mutableStateOf(true)
    val artistPhotosOnline = mutableStateOf(true)
    val checkUpdates = mutableStateOf(true)
    /** "grid", "flow" or "timeline". */
    val albumView = mutableStateOf("grid")

    fun set(key: String, state: MutableState<Boolean>, value: Boolean) {
        state.value = value
        store.edit().putBoolean(key, value).apply()
    }

    fun setSize(key: String, value: Float) {
        if (key == "lyricSize") lyricSize.floatValue = value else immersiveLyricSize.floatValue = value
        store.edit().putFloat(key, value).apply()
    }

    fun setAlbumView(value: String) {
        checkUpdates.value = store.getBoolean("checkUpdates", true)
        albumView.value = value
        store.edit().putString("albumView", value).apply()
    }

    // Small bits of state that are not settings.
    fun string(key: String): String? = store.getString(key, null)
    fun putString(key: String, value: String?) = store.edit().putString(key, value).apply()
    fun long(key: String): Long = store.getLong(key, 0)
    fun putLong(key: String, value: Long) = store.edit().putLong(key, value).apply()
}
