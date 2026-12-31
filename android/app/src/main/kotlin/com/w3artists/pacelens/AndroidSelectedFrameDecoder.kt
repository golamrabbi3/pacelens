package com.w3artists.pacelens

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import android.os.SystemClock
import java.io.FileInputStream
import java.nio.ByteBuffer

internal class ExactFrameUnavailableException :
    IllegalStateException("No decoded frame at the exact requested presentation time.")

/** Selected preview only: no frame index, full-resolution transfer or decoded-frame cache. */
internal class AndroidSelectedFrameDecoder {
    private companion object {
        const val MAX_INPUT_BYTES = 32 * 1024 * 1024
        const val MAX_ITERATIONS = 2400
        const val POLL_US = 5_000L
    }

    fun decode(request: PreviewRequest): Map<String, Any> {
        val deadline = PreviewDecodeDeadline(SystemClock::elapsedRealtime)
        val result = decodeFile(request, deadline)
        deadline.checkActive()
        return result
    }

    private fun decodeFile(request: PreviewRequest, deadline: PreviewDecodeDeadline): Map<String, Any> {
        val extractor = MediaExtractor()
        try {
            deadline.checkActive()
            FileInputStream(request.file).use { extractor.setDataSource(it.fd) }
            deadline.checkActive()
            val format = selectVideoTrack(extractor)
            validate(format, request.timestampUs)
            deadline.checkActive()
            extractor.seekTo(request.timestampUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            return decodeTrack(extractor, format, request, deadline)
        } finally {
            extractor.release()
        }
    }

    private fun validate(format: MediaFormat, targetUs: Long) {
        val width = format.getInteger(MediaFormat.KEY_WIDTH)
        val height = format.getInteger(MediaFormat.KEY_HEIGHT)
        require(width in 1..MAX_PREVIEW_SOURCE_DIMENSION && height in 1..MAX_PREVIEW_SOURCE_DIMENSION) {
            "Video dimensions exceed the selected-frame decoder limit."
        }
        validateTimingAndInput(format, targetUs)
    }

    private fun validateTimingAndInput(format: MediaFormat, targetUs: Long) {
        val maxInput = format.optionalInt(MediaFormat.KEY_MAX_INPUT_SIZE, 0)
        require(maxInput in 0..MAX_INPUT_BYTES) { "Compressed video sample limit exceeded." }
        if (format.containsKey(MediaFormat.KEY_DURATION)) {
            require(targetUs < format.getLong(MediaFormat.KEY_DURATION)) {
                "Requested time is outside the video."
            }
        }
    }

    private fun decodeTrack(
        extractor: MediaExtractor, format: MediaFormat, request: PreviewRequest, deadline: PreviewDecodeDeadline
    ): Map<String, Any> {
        deadline.checkActive()
        val rotation = format.optionalInt(MediaFormat.KEY_ROTATION, 0)
        require(rotation in setOf(0, 90, 180, 270)) { "Unsupported video rotation." }
        val geometry = PreviewDecodeGeometry(rotation, format.previewPixelAspect())
        format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
        val codec = MediaCodec.createDecoderByType(requireNotNull(format.getString(MediaFormat.KEY_MIME)))
        try {
            configureAndStart(codec, format, deadline)
            return decodeUntil(codec, extractor, request, geometry, deadline)
        } finally {
            codec.release()
        }
    }

    private fun configureAndStart(codec: MediaCodec, format: MediaFormat, deadline: PreviewDecodeDeadline) {
        deadline.checkActive()
        codec.configure(format, null, null, 0)
        deadline.checkActive()
        codec.start()
    }

    private fun decodeUntil(
        codec: MediaCodec, extractor: MediaExtractor, request: PreviewRequest,
        geometry: PreviewDecodeGeometry, deadline: PreviewDecodeDeadline
    ): Map<String, Any> {
        val info = MediaCodec.BufferInfo()
        var inputEnded = false
        repeat(MAX_ITERATIONS) {
            deadline.checkActive()
            if (!inputEnded) inputEnded = feed(codec, extractor)
            deadline.checkActive()
            val output = consume(codec, info, request, geometry, deadline)
            deadline.checkActive()
            if (output != null) return output
        }
        error("Frame decode exceeded its iteration budget.")
    }

    /** Returns true only after the end-of-stream input has actually been queued. */
    private fun feed(codec: MediaCodec, extractor: MediaExtractor): Boolean {
        val index = codec.dequeueInputBuffer(POLL_US)
        if (index < 0) return false
        val buffer = requireNotNull(codec.getInputBuffer(index))
        check(buffer.capacity() <= MAX_INPUT_BYTES) { "Decoder input buffer exceeds limits." }
        buffer.clear()
        if (extractor.sampleTime < 0L) {
            codec.queueInputBuffer(index, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            return true
        }
        queueSample(codec, extractor, index, buffer)
        return false
    }

    private fun queueSample(
        codec: MediaCodec, extractor: MediaExtractor, index: Int, buffer: ByteBuffer
    ) {
        val pts = extractor.sampleTime
        validateSample(extractor, buffer.capacity())
        val size = extractor.readSampleData(buffer, 0)
        require(size in 1..buffer.capacity()) { "Invalid or oversized video sample." }
        codec.queueInputBuffer(index, 0, size, pts, 0)
        extractor.advance()
    }

    private fun validateSample(extractor: MediaExtractor, capacity: Int) {
        val flags = extractor.sampleFlags
        require((flags and MediaExtractor.SAMPLE_FLAG_ENCRYPTED) == 0) { "Encrypted video is unsupported." }
        require((flags and MediaExtractor.SAMPLE_FLAG_PARTIAL_FRAME) == 0) { "Partial video samples are unsupported." }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            require(extractor.sampleSize in 1L..capacity.toLong()) { "Invalid or oversized video sample." }
        }
    }

    private fun consume(
        codec: MediaCodec, info: MediaCodec.BufferInfo, request: PreviewRequest,
        geometry: PreviewDecodeGeometry, deadline: PreviewDecodeDeadline
    ): Map<String, Any>? {
        val index = codec.dequeueOutputBuffer(info, POLL_US)
        if (index < 0) return null
        try {
            deadline.checkActive()
            if (isSelected(info, request)) return preview(codec, index, info.presentationTimeUs, geometry, deadline)
            if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                if (request.requiresExactTimestamp) throw ExactFrameUnavailableException()
                error("No decoded frame at or after the requested time.")
            }
            return null
        } finally {
            codec.releaseOutputBuffer(index, false)
        }
    }

    private fun isSelected(info: MediaCodec.BufferInfo, request: PreviewRequest): Boolean =
        info.size > 0 && (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0 &&
            request.acceptsOutputTime(info.presentationTimeUs)

    private fun preview(
        codec: MediaCodec, index: Int, pts: Long,
        geometry: PreviewDecodeGeometry, deadline: PreviewDecodeDeadline
    ): Map<String, Any> {
        val image = requireNotNull(codec.getOutputImage(index)) { "Decoder has no accessible YUV image." }
        return try {
            deadline.checkActive()
            val format = codec.getOutputFormat(index)
            deadline.checkActive()
            YuvFramePreview.encode(image, format, geometry, pts)
        } finally {
            image.close()
        }
    }
}

internal fun MediaFormat.optionalInt(key: String, fallback: Int): Int =
    if (containsKey(key)) getInteger(key) else fallback

internal fun selectVideoTrack(extractor: MediaExtractor): MediaFormat {
    for (index in 0 until extractor.trackCount) {
        val format = extractor.getTrackFormat(index)
        if (format.getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true) {
            extractor.selectTrack(index)
            return format
        }
    }
    error("No video track found.")
}
