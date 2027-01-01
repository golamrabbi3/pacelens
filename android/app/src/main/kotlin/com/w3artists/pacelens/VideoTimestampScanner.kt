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
        val deadline = InspectionDeadline { SystemClock.elapsedRealtime() }
        val times = scanFile(file, deadline)
        deadline.checkActive()
        val payload = timestampPayload(times)
        deadline.checkActive()
        return payload
    }

    private fun scanFile(file: File, deadline: InspectionDeadline): List<Long> {
        val extractor = MediaExtractor()
        try {
            FileInputStream(file).use { extractor.setDataSource(it.fd) }
            deadline.checkActive()
            val format = selectVideoTrack(extractor, deadline::checkActive)
            val duration = format.getLong(MediaFormat.KEY_DURATION)
            return collectTimestampCandidates(duration, deadline,
                { readSample(extractor) }, extractor::advance)
        } finally {
            extractor.release()
        }
    }

    private fun timestampPayload(times: List<Long>): Map<String, Any> = mapOf(
        "timestampsUs" to times,
        "nativeTimes" to times.map { listOf(it, 1_000_000L) }
    )

    private fun readSample(extractor: MediaExtractor): CompressedVideoSample? =
        if (extractor.sampleTrackIndex < 0) null else extractor.currentCompressedVideoSample()
}

internal fun collectTimestampCandidates(
    durationUs: Long, deadline: InspectionDeadline,
    readSample: () -> CompressedVideoSample?, advance: () -> Boolean
): List<Long> {
    val checkSample = deadline.startSampleScan()
    val timestamps = SampleTimestampAccumulator(durationUs)
    while (true) {
        checkSample()
        val sample = readSample()
        checkSample()
        if (sample == null) break
        sample.requireComplete()
        timestamps.add(sample.ptsUs)
        val hasNext = advance()
        checkSample()
        if (!hasNext) break
    }
    return timestamps.finish()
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
