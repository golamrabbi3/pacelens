package com.w3artists.pacelens

import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.SystemClock
import java.io.File
import java.io.FileInputStream
import java.util.TreeSet

/** Compressed sample PTS candidates only; no claim about decoded frame identity. */
internal class VideoTimestampScanner {
    fun scan(file: File): Map<String, Any> {
        val extractor = MediaExtractor()
        try {
            FileInputStream(file).use { extractor.setDataSource(it.fd) }
            val format = selectVideoTrack(extractor)
            val duration = format.getLong(MediaFormat.KEY_DURATION)
            val timestamps = SampleTimestampAccumulator(duration)
            readSamples(extractor, timestamps)
            return timestampPayload(timestamps.finish())
        } finally {
            extractor.release()
        }
    }

    private fun timestampPayload(times: List<Long>): Map<String, Any> = mapOf(
        "timestampsUs" to times,
        "nativeTimes" to times.map { listOf(it, 1_000_000L) }
    )

    private fun readSamples(extractor: MediaExtractor, timestamps: SampleTimestampAccumulator) {
        val deadline = SystemClock.elapsedRealtime() + 8_000L
        while (extractor.sampleTrackIndex >= 0) {
            check(SystemClock.elapsedRealtime() < deadline) { "Timestamp scan timed out." }
            validateFlags(extractor.sampleFlags)
            timestamps.add(extractor.sampleTime)
            if (!extractor.advance()) break
        }
        check(SystemClock.elapsedRealtime() < deadline) { "Timestamp scan timed out." }
    }

    private fun validateFlags(flags: Int) {
        require((flags and MediaExtractor.SAMPLE_FLAG_ENCRYPTED) == 0) { "Encrypted sample." }
        require((flags and MediaExtractor.SAMPLE_FLAG_PARTIAL_FRAME) == 0) { "Partial sample." }
    }
}

internal class SampleTimestampAccumulator(private val durationUs: Long) {
    private val timestamps = TreeSet<Long>()

    init {
        require(durationUs > 0) { "Unknown video duration." }
    }

    fun add(timeUs: Long) {
        require(timeUs >= 0 && timeUs < durationUs) { "Invalid sample timestamp." }
        require(timestamps.size < MAX_SAMPLES) { "Timestamp candidate limit exceeded." }
        require(timestamps.add(timeUs)) { "Duplicate presentation timestamp." }
    }

    fun finish(): List<Long> {
        require(timestamps.isNotEmpty()) { "No video samples found." }
        return timestamps.toList()
    }

    companion object {
        const val MAX_SAMPLES = 12_000
    }
}
