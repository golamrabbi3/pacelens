package com.w3artists.pacelens

import android.media.MediaExtractor
import android.os.Build

/** Actual extractor metadata; size is unavailable on Android versions before API 28. */
internal data class CompressedVideoSample(val ptsUs: Long, val flags: Int, val sizeBytes: Long? = null) {
    fun requireComplete(maxBytes: Long = Long.MAX_VALUE) {
        require(ptsUs >= 0) { "Invalid video sample timestamp." }
        require((flags and MediaExtractor.SAMPLE_FLAG_ENCRYPTED) == 0) {
            "Encrypted video samples are unsupported."
        }
        require((flags and MediaExtractor.SAMPLE_FLAG_PARTIAL_FRAME) == 0) {
            "Partial video samples are unsupported."
        }
        require(sizeBytes == null || sizeBytes in 1L..maxBytes) {
            "Invalid or oversized video sample."
        }
    }

    fun requireReadSize(bytes: Int, capacity: Int) {
        require(bytes in 1..capacity) { "Invalid or oversized video sample." }
        require(sizeBytes == null || sizeBytes == bytes.toLong()) { "Video sample size changed during read." }
    }
}

internal fun MediaExtractor.currentCompressedVideoSample(): CompressedVideoSample {
    val size = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) sampleSize else null
    return CompressedVideoSample(sampleTime, sampleFlags, size)
}
