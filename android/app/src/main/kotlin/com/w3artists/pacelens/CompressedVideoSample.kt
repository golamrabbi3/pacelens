package com.w3artists.pacelens

import android.media.MediaExtractor

/** Reject samples that cannot represent one accessible complete compressed sample. */
internal fun requireCompleteVideoSample(flags: Int) {
    require((flags and MediaExtractor.SAMPLE_FLAG_ENCRYPTED) == 0) {
        "Encrypted video samples are unsupported."
    }
    require((flags and MediaExtractor.SAMPLE_FLAG_PARTIAL_FRAME) == 0) {
        "Partial video samples are unsupported."
    }
}

internal data class CompressedVideoSample(val ptsUs: Long, val flags: Int)
