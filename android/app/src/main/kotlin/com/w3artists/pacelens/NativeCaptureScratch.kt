package com.w3artists.pacelens

import android.content.Context
import java.io.File

/** Session-only media, never an imported user's original or saved recording. */
internal object NativeCaptureScratch {
    private const val DIRECTORY_NAME = "pacelens-native-capture"

    fun directory(context: Context): File {
        val directory = File(context.cacheDir.canonicalFile, DIRECTORY_NAME)
        check(directory.canonicalFile == directory)
        check(directory.isDirectory || directory.mkdir())
        return directory
    }

    // Called only on the process camera worker, behind the reader fence.
    fun recover(context: Context) = recoverDirectory(directory(context))

    internal fun recoverDirectory(directory: File) {
        check(directory.name == DIRECTORY_NAME && directory.isDirectory)
        check(directory.canonicalFile == directory.absoluteFile)
        val files = directory.listFiles() ?: error("Capture cache unavailable.")
        for (file in files) {
            if (isCaptureFile(file)) check(file.delete()) { "Capture scratch deletion failed." }
        }
    }

    private fun isCaptureFile(file: File): Boolean = file.isFile &&
        file.name.startsWith("pacelens-capture-") && file.name.endsWith(".mp4")
}
