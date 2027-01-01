package com.w3artists.pacelens

import kotlin.math.abs

/** Track metadata and sampled compressed-buffer cadence, never sensor timing. */
internal class InspectionFrameRate(track: Double?, capture: Double?, averageIntervalUs: Long?) {
    val trackFps = validFps(track)
    val captureFps = validFps(capture)
    private val prefixFps = averageIntervalUs?.takeIf { it > 0 }?.let { validFps(1_000_000.0 / it) }
    val nominalFps = trackFps ?: prefixFps ?: 0.0
    val usesPrefix = trackFps == null && prefixFps != null
    val likelyReencoded = trackFps != null && captureFps != null && abs(trackFps - captureFps) > 5.0

    private fun validFps(value: Double?): Double? =
        value?.takeIf { it.isFinite() && it >= 1.0 }
}
