package com.w3artists.pacelens

import android.media.MediaExtractor
import android.media.MediaFormat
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
    fun inspect(file: File, profile: NativeRecordingProfile): FinalizedNativeRecording {
        require(file.isFile && NativeRecordingBudget.acceptsFileSize(file.length())) {
            "Recording is empty or exceeds the output budget."
        }
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(file.absolutePath)
            return inspectVideo(extractor, file, profile)
        } finally {
            extractor.release()
        }
    }

    private fun inspectVideo(
        extractor: MediaExtractor, file: File, profile: NativeRecordingProfile
    ): FinalizedNativeRecording {
        require(extractor.trackCount == 1) { "Expected one silent video track." }
        val format = extractor.getTrackFormat(0)
        require(format.getString(MediaFormat.KEY_MIME) == MediaFormat.MIMETYPE_VIDEO_AVC)
        extractor.selectTrack(0)
        return readMetadata(extractor, format, file, profile)
    }

    private fun readMetadata(
        extractor: MediaExtractor, format: MediaFormat, file: File, profile: NativeRecordingProfile
    ): FinalizedNativeRecording {
        val width = format.getInteger(MediaFormat.KEY_WIDTH)
        val height = format.getInteger(MediaFormat.KEY_HEIGHT)
        val duration = format.getLong(MediaFormat.KEY_DURATION)
        require(width == profile.width && height == profile.height && NativeRecordingBudget.acceptsDurationUs(duration)) {
            "Recorded dimensions or duration do not match the output budget."
        }
        val fps = if (format.containsKey(MediaFormat.KEY_FRAME_RATE)) {
            format.getInteger(MediaFormat.KEY_FRAME_RATE).takeIf { it > 0 }
        } else null
        val samples = inspectSamples(extractor, duration)
        return FinalizedNativeRecording(file, width, height, duration, fps, samples)
    }

    private fun inspectSamples(extractor: MediaExtractor, durationUs: Long): NativeRecordingSampleEvidence {
        var hasSample = extractor.sampleTrackIndex != -1
        return NativeRecordingSampleScan.inspect(durationUs, next = {
            if (!hasSample) null else {
                require(extractor.sampleTrackIndex == 0) { "Unexpected compressed sample track." }
                val sample = CompressedVideoSample(extractor.sampleTime, extractor.sampleFlags)
                hasSample = extractor.advance()
                sample
            }
        })
    }
}
