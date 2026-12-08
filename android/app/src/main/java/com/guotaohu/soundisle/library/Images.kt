package com.guotaohu.soundisle.library

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.File
import java.io.FileOutputStream

/** Pictures kept by the app: covers and singer photos, stored small as JPEG. */
object Images {
    /** Down to at most ~[limit] px on the shorter side, as JPEG. */
    fun save(bytes: ByteArray, file: File, limit: Int = 900): Boolean {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return false
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= limit && bounds.outHeight / (sample * 2) >= limit) sample *= 2
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
            ?: return false
        return try {
            file.parentFile?.mkdirs()
            val temp = File(file.parentFile, file.name + ".tmp")
            FileOutputStream(temp).use { bitmap.compress(Bitmap.CompressFormat.JPEG, 90, it) }
            temp.renameTo(file)
        } catch (_: Exception) {
            false
        } finally {
            bitmap.recycle()
        }
    }
}
