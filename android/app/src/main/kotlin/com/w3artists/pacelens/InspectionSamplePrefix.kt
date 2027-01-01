package com.w3artists.pacelens

import android.os.SystemClock
import kotlin.math.abs

/** Bounded compressed-sample diagnostics, not a decoded frame index. */
internal object InspectionSamplePrefix {
    const val MAX_SAMPLES = 1_800
    const val MAX_SCAN_MS = 8_000L

    fun collect(durationUs: Long?, next: () -> CompressedVideoSample?,
        nowMs: () -> Long = SystemClock::elapsedRealtime): List<Long> {
        val start = nowMs()
        val timestamps = mutableListOf<Long>()
        while (timestamps.size < MAX_SAMPLES) {
            checkDeadline(start, nowMs)
            val sample = next()
            checkDeadline(start, nowMs)
            if (sample == null) break
            sample.requireComplete()
            require(durationUs == null || sample.ptsUs < durationUs) { "Sample PTS outside video duration." }
            timestamps.add(sample.ptsUs)
        }
        return timestamps
    }

    private fun checkDeadline(start: Long, nowMs: () -> Long) {
        check(nowMs() - start < MAX_SCAN_MS) { "Video sample inspection timed out." }
    }
}

internal class InspectionTimestampDiagnostics(timestamps: List<Long>) {
    private val intervals = timestamps.zipWithNext { a, b -> b - a }
    val monotonic = timestamps.size >= 2 && intervals.all { it > 0 }
    val duplicated = timestamps.toSet().size != timestamps.size
    val averageIntervalUs: Long? = if (monotonic) (timestamps.last() - timestamps.first()) / intervals.size else null
    val irregular = isIrregular(intervals.filter { it > 0 })

    private fun isIrregular(positive: List<Long>): Boolean {
        if (positive.isEmpty()) return false
        val median = positive.sorted()[positive.size / 2]
        return positive.any { abs(it - median) > median * 0.35 }
    }
}
