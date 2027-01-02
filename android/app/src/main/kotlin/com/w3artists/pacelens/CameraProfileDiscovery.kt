package com.w3artists.pacelens

import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.camera2.params.StreamConfigurationMap
import android.media.MediaRecorder
import android.os.Build
import android.util.Range
import android.util.Size

/** Candidate metadata, not an encoder/session guarantee or measured sensor cadence. */
internal class CameraProfileDiscovery(private val manager: CameraManager) {
    fun profiles(): List<Map<String, Any>> = manager.cameraIdList.flatMap { cameraId ->
        rearProfiles(cameraId, manager.getCameraCharacteristics(cameraId))
    }

    private fun rearProfiles(cameraId: String, c: CameraCharacteristics): List<Map<String, Any>> {
        if (c.get(CameraCharacteristics.LENS_FACING) != CameraCharacteristics.LENS_FACING_BACK) {
            return emptyList()
        }
        val map = c.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP) ?: return emptyList()
        val clock = timestampClock(c)
        return constrainedProfiles(cameraId, c, map, clock) + standardProfiles(cameraId, c, map, clock)
    }

    private fun timestampClock(c: CameraCharacteristics): String =
        if (c.get(CameraCharacteristics.SENSOR_INFO_TIMESTAMP_SOURCE) ==
            CameraCharacteristics.SENSOR_INFO_TIMESTAMP_SOURCE_REALTIME) "androidRealtime" else "unknown"

    private fun constrainedProfiles(
        cameraId: String, c: CameraCharacteristics, map: StreamConfigurationMap, clock: String
    ): List<Map<String, Any>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return emptyList()
        val capabilities = c.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: return emptyList()
        if (!capabilities.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_CONSTRAINED_HIGH_SPEED_VIDEO)) {
            return emptyList()
        }
        return map.highSpeedVideoSizes.flatMap { size ->
            map.getHighSpeedVideoFpsRangesFor(size).filter { it.upper >= 60 }.map { range ->
                profile(cameraId, size, range, true, clock)
            }
        }
    }

    private fun standardProfiles(
        cameraId: String, c: CameraCharacteristics, map: StreamConfigurationMap, clock: String
    ): List<Map<String, Any>> {
        val ranges = c.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES) ?: return emptyList()
        val sizes = map.getOutputSizes(MediaRecorder::class.java) ?: return emptyList()
        return sizes.flatMap { size ->
            val duration = map.getOutputMinFrameDuration(MediaRecorder::class.java, size)
            ranges.filter { CameraProfileRates.fitsSingleStream(duration, it.upper) }.map { range ->
                profile(cameraId, size, range, false, clock)
            }
        }
    }

    private fun profile(
        cameraId: String, size: Size, range: Range<Int>, highSpeed: Boolean, clock: String
    ): Map<String, Any> = mapOf(
        "cameraId" to cameraId,
        "width" to size.width,
        "height" to size.height,
        "minimumFps" to range.lower.toDouble(),
        "maximumFps" to range.upper.toDouble(),
        "isHighSpeed" to highSpeed,
        "supportsStableTimestamps" to false,
        "timestampClock" to clock
    )
}

internal object CameraProfileRates {
    // Permit nanosecond rounding of the requested period; unknown duration fails closed.
    fun fitsSingleStream(minimumDurationNs: Long, maximumFps: Int): Boolean {
        if (minimumDurationNs <= 0 || maximumFps < 60) return false
        val periodCeilingNs = (1_000_000_000L + maximumFps - 1) / maximumFps
        return minimumDurationNs <= periodCeilingNs
    }
}
