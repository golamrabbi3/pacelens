package com.w3artists.pacelens

internal data class CaptureCadenceSummary(
    val resultCount: Long,
    val validTimestampCount: Long,
    val frameDiscontinuities: Long,
    val nonIncreasingTimestamps: Long,
    val failedCaptures: Long,
    val lostBuffers: Long,
    val abortedSequences: Long,
    val adjacentIntervals: Long,
    val minimumIntervalNs: Long?,
    val maximumIntervalNs: Long?,
    val continuousElapsedNs: Long?,
    val continuousResultOffsetsNs: List<Long>? = null
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "source" to "camera2CaptureResult",
        "resultCount" to resultCount,
        "validTimestampCount" to validTimestampCount,
        "frameDiscontinuities" to frameDiscontinuities,
        "nonIncreasingTimestamps" to nonIncreasingTimestamps,
        "failedCaptures" to failedCaptures,
        "lostBuffers" to lostBuffers,
        "abortedSequences" to abortedSequences,
        "adjacentIntervals" to adjacentIntervals,
        "minimumIntervalNs" to minimumIntervalNs,
        "maximumIntervalNs" to maximumIntervalNs,
        "continuousElapsedNs" to continuousElapsedNs,
        "continuousResultOffsetsNs" to continuousResultOffsetsNs
    )
}

/** One accumulator per capture attempt. Fixed memory; never fills missed results. */
internal class CaptureCadenceAccumulator {
    private val offsetsNs = LongArray(2400)
    private var resultCount = 0L
    private var validTimestampCount = 0L
    private var frameDiscontinuities = 0L
    private var nonIncreasingTimestamps = 0L
    private var failedCaptures = 0L
    private var lostBuffers = 0L
    private var abortedSequences = 0L
    private var adjacentIntervals = 0L
    private var minimumIntervalNs: Long? = null
    private var maximumIntervalNs: Long? = null
    private var firstTimestampNs: Long? = null
    private var previousTimestampNs: Long? = null
    private var previousFrame: Long? = null
    private var highestObservedFrame: Long? = null

    @Synchronized
    fun observe(frameNumber: Long, timestampNs: Long?) {
        resultCount++
        retainFrameNumber(frameNumber)
        val consecutive = observeFrameNumber(frameNumber)
        val validTime = timestampNs?.takeIf { it >= 0 }
        if (validTime != null) {
            validTimestampCount++
            if (firstTimestampNs == null) firstTimestampNs = validTime
            observeInterval(validTime, consecutive)
            retainOffset(validTime)
        }
        previousTimestampNs = validTime
    }

    private fun retainOffset(timestampNs: Long) {
        val origin = firstTimestampNs ?: return
        if (resultCount <= offsetsNs.size) {
            offsetsNs[resultCount.toInt() - 1] = timestampNs - origin
        }
    }

    private fun observeFrameNumber(frameNumber: Long): Boolean {
        val previous = previousFrame
        val consecutive = previous != null && frameNumber > previous && frameNumber - previous == 1L
        if (frameNumber < 0 || (previous != null && !consecutive)) frameDiscontinuities++
        previousFrame = frameNumber.takeIf { it >= 0 }
        return consecutive
    }

    private fun observeInterval(timestampNs: Long, consecutive: Boolean) {
        val previous = previousTimestampNs ?: return
        if (timestampNs <= previous) {
            nonIncreasingTimestamps++
            return
        }
        if (!consecutive) return
        val delta = timestampNs - previous
        adjacentIntervals++
        minimumIntervalNs = minOf(minimumIntervalNs ?: delta, delta)
        maximumIntervalNs = maxOf(maximumIntervalNs ?: delta, delta)
    }

    @Synchronized
    fun captureFailed(frameNumber: Long) {
        retainFrameNumber(frameNumber)
        failedCaptures++
        breakContinuity()
    }

    @Synchronized
    fun bufferLost() {
        lostBuffers++
    }

    @Synchronized
    fun sequenceAborted() {
        abortedSequences++
        breakContinuity()
    }

    private fun retainFrameNumber(frameNumber: Long) {
        if (frameNumber < 0) return
        highestObservedFrame = maxOf(highestObservedFrame ?: frameNumber, frameNumber)
    }

    /** Camera2 reports the last frame number of the completed sequence. */
    @Synchronized
    fun matchesTerminalFrame(frameNumber: Long): Boolean =
        frameNumber >= 0 && highestObservedFrame == frameNumber

    private fun breakContinuity() {
        previousFrame = null
        previousTimestampNs = null
    }

    @Synchronized
    fun snapshot(): CaptureCadenceSummary = CaptureCadenceSummary(
        resultCount, validTimestampCount, frameDiscontinuities, nonIncreasingTimestamps,
        failedCaptures, lostBuffers, abortedSequences, adjacentIntervals,
        minimumIntervalNs, maximumIntervalNs, continuousElapsed(), continuousOffsets()
    )

    private fun continuousOffsets(): List<Long>? {
        if (resultCount > offsetsNs.size || continuousElapsed() == null) return null
        return offsetsNs.take(resultCount.toInt())
    }

    private fun continuousElapsed(): Long? {
        if (resultCount < 2 || resultCount != validTimestampCount ||
            adjacentIntervals != resultCount - 1 || frameDiscontinuities > 0 ||
            nonIncreasingTimestamps > 0 || failedCaptures > 0 ||
            lostBuffers > 0 || abortedSequences > 0) return null
        val first = firstTimestampNs ?: return null
        val last = previousTimestampNs ?: return null
        return (last - first).takeIf { it > 0 }
    }
}
