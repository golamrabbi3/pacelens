package com.w3artists.pacelens

import android.media.MediaExtractor
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class NativeRecordingSampleScanTest {
    private fun scan(vararg pts: Long): NativeRecordingSampleEvidence {
        val samples = pts.iterator()
        return NativeRecordingSampleScan.inspect(100_000L,
            next = { if (samples.hasNext()) CompressedVideoSample(samples.nextLong(), 0) else null },
            nowNs = { 0L })
    }

    @Test
    fun scansEntireCompressedSequenceIncludingReorderedPts() {
        val result = scan(4_000L, 20_000L, 8_000L, 8_000L, 36_000L)
        assertEquals(5, result.sampleCount)
        assertEquals(4_000L, result.minimumPtsUs)
        assertEquals(36_000L, result.maximumPtsUs)
        assertEquals(2, result.nonIncreasingTransitions)
        assertEquals("mediaExtractorCompressedSamplePtsUs", result.toMap()["source"])
    }

    @Test
    fun rejectsInsufficientOrInvalidLateSampleRatherThanOnlyCheckingFirstTwo() {
        assertThrows(IllegalArgumentException::class.java) { scan() }
        assertThrows(IllegalArgumentException::class.java) { scan(0L) }
        assertThrows(IllegalArgumentException::class.java) { scan(0L, 10L, -1L) }
        assertThrows(IllegalArgumentException::class.java) { scan(0L, 10L, 100_000L) }
    }

    @Test
    fun permitsExactCountLimitAndRejectsAdditionalSample() {
        var count = 0
        val limit = NativeRecordingSampleScan.MAX_SAMPLES
        val evidence = NativeRecordingSampleScan.inspect(100_000L,
            next = { if (count < limit) CompressedVideoSample((count++).toLong(), 0) else null },
            nowNs = { 0L })
        assertEquals(limit, evidence.sampleCount)
        count = 0
        assertThrows(IllegalArgumentException::class.java) {
            NativeRecordingSampleScan.inspect(100_000L, next = { CompressedVideoSample((count++).toLong(), 0) }, nowNs = { 0L })
        }
        assertEquals(limit + 1, count)
    }

    @Test
    fun acceptsSyncAndOrdinarySamples() {
        val samples = listOf(CompressedVideoSample(0L, MediaExtractor.SAMPLE_FLAG_SYNC),
            CompressedVideoSample(8_000L, 0)).iterator()
        val evidence = NativeRecordingSampleScan.inspect(100_000L,
            next = { if (samples.hasNext()) samples.next() else null }, nowNs = { 0L })
        assertEquals(2, evidence.sampleCount)
        assertEquals(8_000L, evidence.maximumPtsUs)
    }

    @Test
    fun rejectsEncryptedAndPartialSamplesEvenAfterValidPrefix() {
        for (flag in listOf(MediaExtractor.SAMPLE_FLAG_ENCRYPTED, MediaExtractor.SAMPLE_FLAG_PARTIAL_FRAME)) {
            rejectLateFlag(flag)
            rejectLateFlag(flag or MediaExtractor.SAMPLE_FLAG_SYNC)
        }
    }

    private fun rejectLateFlag(flag: Int) {
        val samples = listOf(CompressedVideoSample(0L, 0), CompressedVideoSample(8_000L, 0),
            CompressedVideoSample(16_000L, flag)).iterator()
        assertThrows(IllegalArgumentException::class.java) {
            NativeRecordingSampleScan.inspect(100_000L,
                next = { if (samples.hasNext()) samples.next() else null }, nowNs = { 0L })
        }
    }

    @Test
    fun rejectsInvalidKnownSampleSizesAfterValidPrefix() {
        for (size in listOf(0L, -1L)) {
            val samples = listOf(CompressedVideoSample(0L, 0, 20),
                CompressedVideoSample(8_000L, 0, 20), CompressedVideoSample(16_000L, 0, size)).iterator()
            assertThrows(IllegalArgumentException::class.java) {
                NativeRecordingSampleScan.inspect(100_000L,
                    next = { if (samples.hasNext()) samples.next() else null }, nowNs = { 0L })
            }
        }
    }

    @Test
    fun totalInspectionDeadlinePreventsReadingAfterSetup() {
        var now = 0L
        val deadline = InspectionDeadline { now }
        now = InspectionDeadline.MAX_TOTAL_MS
        var reads = 0
        assertThrows(IllegalStateException::class.java) {
            NativeRecordingSampleScan.inspect(100_000L, next = {
                reads++
                null
            }, nowNs = { 0L }, checkActive = deadline::checkActive)
        }
        assertEquals(0, reads)
    }

    @Test
    fun totalInspectionDeadlineRejectsSuccessfulEndOfStream() {
        var now = 0L
        val deadline = InspectionDeadline { now }
        val samples = listOf(CompressedVideoSample(0L, 0), CompressedVideoSample(8_000L, 0)).iterator()
        assertThrows(IllegalStateException::class.java) {
            NativeRecordingSampleScan.inspect(100_000L, next = {
                if (samples.hasNext()) samples.next() else {
                    now = InspectionDeadline.MAX_TOTAL_MS
                    null
                }
            }, nowNs = { 0L }, checkActive = deadline::checkActive)
        }
    }

    @Test
    fun rejectsDeadlineExceededDuringReadIncludingEndOfStream() {
        var time = 0L
        var reads = 0
        assertThrows(IllegalStateException::class.java) {
            NativeRecordingSampleScan.inspect(100_000L, next = {
                reads++
                time = NativeRecordingSampleScan.MAX_SCAN_NS
                null
            }, nowNs = { time })
        }
        assertEquals(1, reads)
    }
}
