package com.guotaohu.soundisle.update

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.FileProvider
import com.guotaohu.soundisle.BuildConfig
import com.guotaohu.soundisle.Prefs
import com.guotaohu.soundisle.net.AppRelease
import com.guotaohu.soundisle.net.MusicServices
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL

sealed class UpdateState {
    data object Idle : UpdateState()
    data object Checking : UpdateState()
    data object Latest : UpdateState()
    data class Available(val release: AppRelease) : UpdateState()
    data class Downloading(val release: AppRelease, val progress: Float) : UpdateState()
    data class Ready(val release: AppRelease, val file: File) : UpdateState()
    data class Failed(val message: String, val release: AppRelease?) : UpdateState()
}

/**
 * Updates inside the app: look for a newer "android-v…" release on GitHub (once a day, or when asked),
 * download its APK and hand it to Android's installer. Android itself refuses an APK that isn't signed
 * with the same key as the installed app, so only genuine 声屿 releases can replace it.
 */
object Updater {
    private val scope = MainScope()
    private var job: Job? = null

    var state by mutableStateOf<UpdateState>(UpdateState.Idle)
        private set
    /** Whether the update window is showing. */
    var showing by mutableStateOf(false)

    private fun dir(context: Context) = File(context.cacheDir, "update")

    /** Once a day at start, when allowed. Also clears out installers of versions already installed. */
    fun checkDaily(context: Context) {
        scope.launch(Dispatchers.IO) {
            dir(context).listFiles()?.forEach { f ->
                val v = f.name.removePrefix("SoundIsle-").substringBefore("-android")
                if (!MusicServices.isNewer(v, BuildConfig.VERSION_NAME)) f.delete()
            }
        }
        if (!Prefs.checkUpdates.value) return
        if (System.currentTimeMillis() - Prefs.long("lastUpdateCheck") < 20 * 3600 * 1000L) return
        scope.launch { check(manual = false) }
    }

    suspend fun check(manual: Boolean) {
        if (state is UpdateState.Downloading) { showing = true; return }
        state = UpdateState.Checking
        val release = try {
            MusicServices.latestAndroidRelease()
        } catch (_: MusicServices.Unreachable) {
            state = if (manual) UpdateState.Failed("暂时无法检查更新，请检查网络后再试。", null) else UpdateState.Idle
            return
        }
        Prefs.putLong("lastUpdateCheck", System.currentTimeMillis())
        if (release == null || release.apk == null || !MusicServices.isNewer(release.version, BuildConfig.VERSION_NAME)) {
            state = UpdateState.Latest
            return
        }
        state = UpdateState.Available(release)
        if (manual || Prefs.string("skippedVersion") != release.version) showing = true
    }

    fun skip(release: AppRelease) {
        Prefs.putString("skippedVersion", release.version)
        showing = false
    }

    fun download(context: Context, release: AppRelease) {
        val address = release.apk ?: return
        if (job?.isActive == true) return
        val app = context.applicationContext
        job = scope.launch {
            state = UpdateState.Downloading(release, 0f)
            val file = File(dir(app), "SoundIsle-${release.version}-android.apk")
            val ok = try {
                withContext(Dispatchers.IO) { fetch(address, file, release.apkSize) { p -> scope.launch { if (isActive) state = UpdateState.Downloading(release, p) } } }
            } catch (_: IOException) {
                false
            }
            if (!ok) {
                state = UpdateState.Failed("下载没有完成，请检查网络后重试。", release)
                return@launch
            }
            state = UpdateState.Ready(release, file)
            install(app, file)
        }
    }

    private fun fetch(address: String, file: File, expected: Long, progress: (Float) -> Unit): Boolean {
        file.parentFile?.mkdirs()
        val temp = File(file.parentFile, file.name + ".part")
        val connection = URL(address).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 15_000
            connection.readTimeout = 30_000
            connection.instanceFollowRedirects = true
            connection.setRequestProperty("User-Agent", "SoundIsle-Android/" + BuildConfig.VERSION_NAME)
            if (connection.responseCode !in 200..299) return false
            val total = connection.contentLengthLong.takeIf { it > 0 } ?: expected
            var done = 0L
            var shown = -1
            connection.inputStream.use { input ->
                temp.outputStream().use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val n = input.read(buffer)
                        if (n < 0) break
                        output.write(buffer, 0, n)
                        done += n
                        if (total > 0) {
                            val percent = (done * 100 / total).toInt()
                            if (percent != shown) { shown = percent; progress(done.toFloat() / total) }
                        }
                    }
                }
            }
            if (expected > 0 && done != expected) { temp.delete(); return false }
            return temp.renameTo(file)
        } finally {
            connection.disconnect()
        }
    }

    /**
     * Opens Android's installer. The first time, Android asks to allow 声屿 to install apps;
     * after allowing it, tapping 安装 again continues.
     */
    fun install(context: Context, file: File) {
        val pm = context.packageManager
        if (!pm.canRequestPackageInstalls()) {
            val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + context.packageName))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            runCatching { context.startActivity(intent) }
            return
        }
        val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { context.startActivity(intent) }
    }
}
