package com.w3artists.pacelens

/** Compressed sample PTS in extractor order, not decoded frames or sensor time. */
internal data class NativeRecordingSampleEvidence(
    val sampleCount: Int,
    val minimumPtsUs: Long,
    val maximumPtsUs: Long,
    val nonIncreasingTransitions: Int
) {
    fun toMap(): Map<String, Any> = mapOf(
        "source" to "mediaExtractorCompressedSamplePtsUs",
        "sampleCount" to sampleCount,
        "minimumPtsUs" to minimumPtsUs,
        "maximumPtsUs" to maximumPtsUs,
        "nonIncreasingTransitions" to nonIncreasingTransitions
    )
}

/** Bounded constant-memory scan. The deadline is cooperative, not an
 *  interruption of a blocked native extractor call.
 */
internal object NativeRecordingSampleScan {
    const val MAX_SAMPLES = 12_000
    const val MAX_SCAN_NS = 8_000_000_000L

    fun inspect(
        durationUs: Long, next: () -> CompressedVideoSample?, nowNs: () -> Long = { System.nanoTime() },
        checkActive: () -> Unit = {}
    ): NativeRecordingSampleEvidence {
        require(NativeRecordingBudget.acceptsDurationUs(durationUs))
        val start = nowNs()
        val summary = Accumulator(durationUs)
        while (true) {
            checkDeadline(start, nowNs, checkActive)
            val sample = next()
            checkDeadline(start, nowNs, checkActive)
            if (sample == null) break
            sample.requireComplete()
            summary.observe(sample.ptsUs)
        }
        return summary.finish()
    }

    private fun checkDeadline(start: Long, nowNs: () -> Long, checkActive: () -> Unit) {
        checkActive()
        check(nowNs() - start < MAX_SCAN_NS) { "Compressed sample inspection timed out." }
    }

    private class Accumulator(private val durationUs: Long) {
        private var count = 0
        private var minimum = Long.MAX_VALUE
        private var maximum = Long.MIN_VALUE
        private var previous: Long? = null
        private var nonIncreasing = 0

        fun observe(pts: Long) {
            require(count < MAX_SAMPLES) { "Recording exceeds compressed sample budget." }
            require(pts >= 0 && pts < durationUs) { "Compressed sample PTS outside recording duration." }
            if (previous?.let { pts <= it } == true) nonIncreasing++
            count++
            minimum = minOf(minimum, pts)
            maximum = maxOf(maximum, pts)
            previous = pts
        }

        fun finish(): NativeRecordingSampleEvidence {
            require(count >= 2) { "Recording has fewer than two timestamped video samples." }
            return NativeRecordingSampleEvidence(count, minimum, maximum, nonIncreasing)
        }
    }
}
