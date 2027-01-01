package com.w3artists.pacelens

import java.io.File
import java.net.URI

/** Direct file/provider access only; no URL data-source fallback. */
internal object AndroidVideoSource {
    fun inspectionUri(raw: String): URI {
        val uri = URI(raw)
        when (uri.scheme) {
            "file" -> requireLocalFileUri(uri)
            "content" -> require(!uri.rawAuthority.isNullOrBlank() && uri.rawFragment == null) {
                "A valid content provider URI is required."
            }
            else -> error("A local file or content provider URI is required.")
        }
        return uri
    }

    fun localFile(uri: URI): File {
        requireLocalFileUri(uri)
        return File(uri).also { require(it.isFile) { "A regular local video file is required." } }
    }

    private fun requireLocalFileUri(uri: URI) {
        require(uri.scheme == "file" && uri.rawAuthority == null && uri.rawQuery == null &&
            uri.rawFragment == null && uri.path?.startsWith("/") == true) {
            "A local file URI is required."
        }
    }

    fun validDescriptorRange(offset: Long, length: Long): Boolean =
        offset >= 0 && ((length == -1L && offset == 0L) ||
            (length > 0 && offset <= Long.MAX_VALUE - length))
}
