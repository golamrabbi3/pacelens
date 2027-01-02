package com.w3artists.pacelens

import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.net.Uri

internal data class NativeCaptureConfiguration(
    val orientation: Int,
    val clock: String
) {
    companion object {
        fun resolve(context: Context, profile: NativeRecordingProfile, displayDegrees: Int): NativeCaptureConfiguration {
            val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            val characteristics = manager.getCameraCharacteristics(profile.cameraId)
            require(characteristics.get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK)
            val sensor = checkNotNull(characteristics.get(CameraCharacteristics.SENSOR_ORIENTATION))
            val clock = if (characteristics.get(CameraCharacteristics.SENSOR_INFO_TIMESTAMP_SOURCE) ==
                CameraCharacteristics.SENSOR_INFO_TIMESTAMP_SOURCE_REALTIME) "androidRealtime" else "unknown"
            return NativeCaptureConfiguration(NativeRecordingSelection.orientation(sensor, displayDegrees), clock)
        }
    }
}

internal data class NativeCaptureDelivery(
    val result: NativeCaptureResult,
    val profile: NativeRecordingProfile,
    val config: NativeCaptureConfiguration
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "uri" to Uri.fromFile(result.recording.file).toString(),
        "width" to result.recording.width,
        "height" to result.recording.height,
        "nominalFps" to result.recording.encodedNominalFps,
        "durationUs" to result.recording.durationUs,
        "durationMs" to (result.recording.durationUs / 1000L),
        "platform" to "android",
        "cameraProfile" to profileMap(),
        "captureCadence" to result.cadence.toMap(),
        "encodedSampleInspection" to result.recording.samples.toMap()
    )

    private fun profileMap(): Map<String, Any> = mapOf(
        "cameraId" to profile.cameraId,
        "width" to profile.width,
        "height" to profile.height,
        "minimumFps" to profile.fps.toDouble(),
        "maximumFps" to profile.fps.toDouble(),
        "isHighSpeed" to profile.constrained,
        "supportsStableTimestamps" to false,
        "timestampClock" to config.clock
    )
}
