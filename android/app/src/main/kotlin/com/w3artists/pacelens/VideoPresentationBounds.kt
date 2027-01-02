package com.w3artists.pacelens

internal const val MAX_PREVIEW_DECODE_ITERATIONS = 2400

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
    private val bounds = VideoPresentationBounds(durationUs)
    // False = queued, true = consumed. Retain keys only to reject duplicates
    // within this bounded decode attempt, not to construct a full-file index.
    private val submitted = HashMap<Long, Boolean>()
    var inputEnded = false
        private set

    init {
        bounds.requireTime(request.timestampUs)
    }

    fun recordInputTime(ptsUs: Long) {
        check(!inputEnded) { "Cannot submit samples after input end." }
        bounds.requireTime(ptsUs)
        require(submitted.size < MAX_PREVIEW_DECODE_ITERATIONS) { "Decoder timestamp limit exceeded." }
        require(!submitted.containsKey(ptsUs)) { "Duplicate queued presentation timestamp." }
        submitted[ptsUs] = false
    }

    fun recordInputEnd() {
        check(!inputEnded) { "Duplicate decoder input end." }
        inputEnded = true
    }

    /** A nonempty EOS still consumes its sample before the completed-drain check. */
    fun acceptsOutput(actualUs: Long?, ended: Boolean): Boolean {
        val selected = actualUs?.let(::acceptsOutputTime) ?: false
        if (ended) requireOutputEnd()
        return selected
    }

    private fun requireOutputEnd() {
        check(inputEnded) { "Decoder output ended before input end." }
        check(submitted.values.all { it }) { "Decoder ended with unconsumed queued samples." }
    }

    fun acceptsOutputTime(actualUs: Long): Boolean {
        bounds.requireTime(actualUs)
        require(submitted[actualUs] == false) { "Decoded timestamp has no unique queued sample." }
        submitted[actualUs] = true
        return request.acceptsOutputTime(actualUs)
    }
}
