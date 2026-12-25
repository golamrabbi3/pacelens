package com.w3artists.pacelens

import android.content.Context
import java.io.File

/** Session-only media, never an imported user's original or saved recording. */
internal object NativeCaptureScratch {
    private var recovered = false

    fun directory(context: Context): File {
        val directory = File(context.cacheDir, "pacelens-native-capture")
        check(directory.isDirectory || directory.mkdir())
        return directory
    }

    // Called on the process camera worker before its first capture.
    fun recover(context: Context) {
        if (recovered) return
        val files = directory(context).listFiles() ?: error("Capture cache unavailable.")
        for (file in files) {
            if (file.isFile && file.name.startsWith("pacelens-capture-") &&
                file.name.endsWith(".mp4")) check(file.delete())
        }
        recovered = true
    }
}
