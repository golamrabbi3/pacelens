package com.w3artists.pacelens

import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.SystemClock
import java.io.File

/** Actual container metadata; no inferred sensor or frame cadence. */
internal data class FinalizedNativeRecording(
    val file: File,
    val width: Int,
    val height: Int,
    val durationUs: Long,
    val encodedNominalFps: Int?,
    val samples: NativeRecordingSampleEvidence
)

internal object NativeRecordingFile {
    fun inspect(
        file: File, profile: NativeRecordingProfile, orientationDegrees: Int
    ): FinalizedNativeRecording {
        val deadline = InspectionDeadline { SystemClock.elapsedRealtime() }
        require(file.isFile && NativeRecordingBudget.acceptsFileSize(file.length())) {
            "Recording is empty or exceeds the output budget."
        }
        deadline.checkActive()
        val result = inspectBounded(file, profile, orientationDegrees, deadline)
        deadline.checkActive()
        return result
    }

    private fun inspectBounded(
        file: File, profile: NativeRecordingProfile, orientationDegrees: Int, deadline: InspectionDeadline
    ): FinalizedNativeRecording {
        val extractor = MediaExtractor()
        try {
            deadline.checkActive()
            extractor.setDataSource(file.absolutePath)
            return inspectVideo(extractor, file, profile, orientationDegrees, deadline)
        } finally {
            extractor.release()
        }
    }

    private fun inspectVideo(
        extractor: MediaExtractor, file: File, profile: NativeRecordingProfile,
        orientationDegrees: Int, deadline: InspectionDeadline
    ): FinalizedNativeRecording {
        deadline.checkActive()
        require(extractor.trackCount == 1) { "Expected one silent video track." }
        val format = extractor.getTrackFormat(0)
        require(format.getString(MediaFormat.KEY_MIME) == MediaFormat.MIMETYPE_VIDEO_AVC)
        val rotation = if (format.containsKey(MediaFormat.KEY_ROTATION)) format.getInteger(MediaFormat.KEY_ROTATION) else null
        NativeRecordingSelection.requireRecordedOrientation(orientationDegrees, rotation)
        deadline.checkActive()
        extractor.selectTrack(0)
        return readMetadata(extractor, format, file, profile, deadline)
    }

    private fun readMetadata(
        extractor: MediaExtractor, format: MediaFormat, file: File, profile: NativeRecordingProfile,
        deadline: InspectionDeadline
    ): FinalizedNativeRecording {
        deadline.checkActive()
        val width = format.getInteger(MediaFormat.KEY_WIDTH)
        val height = format.getInteger(MediaFormat.KEY_HEIGHT)
        val duration = format.getLong(MediaFormat.KEY_DURATION)
        require(width == profile.width && height == profile.height && NativeRecordingBudget.acceptsDurationUs(duration)) {
            "Recorded dimensions or duration do not match the output budget."
        }
        val fps = if (format.containsKey(MediaFormat.KEY_FRAME_RATE)) {
            format.getInteger(MediaFormat.KEY_FRAME_RATE).takeIf { it > 0 }
        } else null
        val samples = inspectSamples(extractor, duration, deadline)
        return FinalizedNativeRecording(file, width, height, duration, fps, samples)
    }

    private fun inspectSamples(
        extractor: MediaExtractor, durationUs: Long, deadline: InspectionDeadline
    ): NativeRecordingSampleEvidence {
        deadline.checkActive()
        var hasSample = extractor.sampleTrackIndex != -1
        return NativeRecordingSampleScan.inspect(durationUs, next = {
            if (!hasSample) null else {
                require(extractor.sampleTrackIndex == 0) { "Unexpected compressed sample track." }
                val sample = extractor.currentCompressedVideoSample()
                hasSample = extractor.advance()
                sample
            }
        }, checkActive = deadline::checkActive)
    }
}
