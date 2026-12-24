package com.w3artists.pacelens

import android.media.MediaFormat

/** Optional reported sample aspect, not a device or optical calibration. */
internal data class PreviewPixelAspect(val width: Int, val height: Int) {
    init {
        require(width > 0 && height > 0) { "Invalid video pixel aspect ratio." }
    }

    fun payload(): Map<String, Int> = mapOf("width" to width, "height" to height)

    companion object {
        fun from(width: Int?, height: Int?): PreviewPixelAspect? {
            if (width == null && height == null) return null
            require(width != null && height != null) { "Incomplete video pixel aspect ratio." }
            return PreviewPixelAspect(width, height)
        }
    }
}

// Documented MediaFormat keys; using literal keys also supports older API levels
// where the public constant fields are unavailable. Missing is not square.
internal fun MediaFormat.previewPixelAspect(): PreviewPixelAspect? =
    PreviewPixelAspect.from(optionalAspectInt("sar-width"), optionalAspectInt("sar-height"))

private fun MediaFormat.optionalAspectInt(key: String): Int? =
    if (containsKey(key)) getInteger(key) else null

internal data class PreviewDecodeGeometry(val rotation: Int, val trackAspect: PreviewPixelAspect?)
