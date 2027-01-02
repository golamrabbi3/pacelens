package com.w3artists.pacelens

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.SystemClock
import java.io.FileInputStream
import java.nio.ByteBuffer

internal class ExactFrameUnavailableException :
    IllegalStateException("No decoded frame at the exact requested presentation time.")

/** Selected preview only: no frame index, full-resolution transfer or decoded-frame cache. */
internal class AndroidSelectedFrameDecoder {
    private companion object {
        const val MAX_INPUT_BYTES = 32 * 1024 * 1024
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
            val format = selectVideoTrack(extractor, deadline::checkActive)
            val timing = validate(format, request)
            deadline.checkActive()
            extractor.seekTo(request.timestampUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            return decodeTrack(extractor, format, timing, deadline)
        } finally {
            extractor.release()
        }
    }

    private fun validate(format: MediaFormat, request: PreviewRequest): PreviewDecodeTiming {
        val width = format.getInteger(MediaFormat.KEY_WIDTH)
        val height = format.getInteger(MediaFormat.KEY_HEIGHT)
        require(width in 1..MAX_PREVIEW_SOURCE_DIMENSION && height in 1..MAX_PREVIEW_SOURCE_DIMENSION) {
            "Video dimensions exceed the selected-frame decoder limit."
        }
        val maxInput = format.optionalInt(MediaFormat.KEY_MAX_INPUT_SIZE, 0)
        require(maxInput in 0..MAX_INPUT_BYTES) { "Compressed video sample limit exceeded." }
        require(format.containsKey(MediaFormat.KEY_DURATION)) { "Unknown video duration." }
        return PreviewDecodeTiming(request, format.getLong(MediaFormat.KEY_DURATION))
    }

    private fun decodeTrack(
        extractor: MediaExtractor, format: MediaFormat, timing: PreviewDecodeTiming, deadline: PreviewDecodeDeadline
    ): Map<String, Any> {
        deadline.checkActive()
        val rotation = format.optionalInt(MediaFormat.KEY_ROTATION, 0)
        require(rotation in setOf(0, 90, 180, 270)) { "Unsupported video rotation." }
        val geometry = PreviewDecodeGeometry(rotation, format.previewPixelAspect())
        format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
        val codec = MediaCodec.createDecoderByType(requireNotNull(format.getString(MediaFormat.KEY_MIME)))
        try {
            configureAndStart(codec, format, deadline)
            return decodeUntil(codec, extractor, timing, geometry, deadline)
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
        codec: MediaCodec, extractor: MediaExtractor, timing: PreviewDecodeTiming,
        geometry: PreviewDecodeGeometry, deadline: PreviewDecodeDeadline
    ): Map<String, Any> {
        val info = MediaCodec.BufferInfo()
        repeat(MAX_PREVIEW_DECODE_ITERATIONS) {
            deadline.checkActive()
            if (!timing.inputEnded) feed(codec, extractor, timing)
            deadline.checkActive()
            val output = consume(codec, info, timing, geometry, deadline)
            deadline.checkActive()
            if (output != null) return output
        }
        error("Frame decode exceeded its iteration budget.")
    }

    /** Record end-of-stream only after its input buffer has actually been queued. */
    private fun feed(
        codec: MediaCodec, extractor: MediaExtractor, timing: PreviewDecodeTiming
    ) {
        val index = codec.dequeueInputBuffer(POLL_US)
        if (index < 0) return
        val buffer = requireNotNull(codec.getInputBuffer(index))
        check(buffer.capacity() <= MAX_INPUT_BYTES) { "Decoder input buffer exceeds limits." }
        buffer.clear()
        if (extractor.sampleTrackIndex < 0) {
            codec.queueInputBuffer(index, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            timing.recordInputEnd()
            return
        }
        queueSample(codec, extractor, index, buffer, timing)
    }

    private fun queueSample(
        codec: MediaCodec, extractor: MediaExtractor, index: Int, buffer: ByteBuffer, timing: PreviewDecodeTiming
    ) {
        val sample = extractor.currentCompressedVideoSample()
        sample.requireComplete(buffer.capacity().toLong())
        timing.recordInputTime(sample.ptsUs)
        val size = extractor.readSampleData(buffer, 0)
        sample.requireReadSize(size, buffer.capacity())
        codec.queueInputBuffer(index, 0, size, sample.ptsUs, 0)
        extractor.advance()
    }

    private fun consume(
        codec: MediaCodec, info: MediaCodec.BufferInfo, timing: PreviewDecodeTiming,
        geometry: PreviewDecodeGeometry, deadline: PreviewDecodeDeadline
    ): Map<String, Any>? {
        val index = codec.dequeueOutputBuffer(info, POLL_US)
        if (index < 0) return null
        try {
            deadline.checkActive()
            val ended = (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
            val selected = timing.acceptsOutput(outputTime(info), ended)
            if (selected) return preview(codec, index, info.presentationTimeUs, geometry, deadline)
            if (ended) unavailable(timing.request)
            return null
        } finally {
            codec.releaseOutputBuffer(index, false)
        }
    }

    private fun unavailable(request: PreviewRequest): Nothing {
        if (request.requiresExactTimestamp) throw ExactFrameUnavailableException()
        error("No decoded frame at or after the requested time.")
    }

    private fun outputTime(info: MediaCodec.BufferInfo): Long? =
        if (info.size > 0 && (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0)
            info.presentationTimeUs else null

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

/** Admit exactly one video track before selecting it; retain its original format snapshot. */
internal fun selectVideoTrack(extractor: MediaExtractor, checkActive: () -> Unit = {}): MediaFormat {
    checkActive()
    val selected = findSingleVideoTrack(extractor.trackCount, { index ->
        checkActive()
        val format = extractor.getTrackFormat(index)
        checkActive()
        format
    }, { it.getString(MediaFormat.KEY_MIME) })
    checkActive()
    extractor.selectTrack(selected.index)
    checkActive()
    return selected.value
}

/** The read seam permits host tests without constructing Android MediaFormat objects. */
internal fun <T> findSingleVideoTrack(
    trackCount: Int, formatAt: (Int) -> T, mimeOf: (T) -> String?
): IndexedValue<T> {
    var selected: IndexedValue<T>? = null
    for (index in 0 until trackCount) {
        val format = formatAt(index)
        val mime = requireNotNull(mimeOf(format)?.takeIf { it.isNotBlank() }) {
            "Track media type is unavailable."
        }
        if (!mime.startsWith("video/", ignoreCase = true)) continue
        require(selected == null) { "Multiple video tracks are unsupported." }
        selected = IndexedValue(index, format)
    }
    return requireNotNull(selected) { "No video track found." }
}
