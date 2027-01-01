package com.w3artists.pacelens

/** Selected-track PTS domain; duration itself is metadata, not decoded cadence. */
internal class VideoPresentationBounds(private val durationUs: Long) {
    init {
        require(durationUs > 0) { "Unknown video duration." }
    }

    fun requireTime(timeUs: Long) {
        require(timeUs >= 0 && timeUs < durationUs) { "Invalid sample timestamp." }
    }
}

/** Shared admission for selected decoder requests, inputs and actual frame output. */
internal class PreviewDecodeTiming(val request: PreviewRequest, durationUs: Long) {
    val bounds = VideoPresentationBounds(durationUs)

    init {
        bounds.requireTime(request.timestampUs)
    }

    fun acceptsOutputTime(actualUs: Long): Boolean {
        bounds.requireTime(actualUs)
        return request.acceptsOutputTime(actualUs)
    }
}
