package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class NativeRecordingSampleScanTest {
    private fun scan(vararg pts: Long): NativeRecordingSampleEvidence {
        val samples = pts.iterator()
        return NativeRecordingSampleScan.inspect(100_000L,
            next = { if (samples.hasNext()) samples.nextLong() else null },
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
            next = { if (count < limit) (count++).toLong() else null },
            nowNs = { 0L })
        assertEquals(limit, evidence.sampleCount)
        count = 0
        assertThrows(IllegalArgumentException::class.java) {
            NativeRecordingSampleScan.inspect(100_000L, next = { (count++).toLong() }, nowNs = { 0L })
        }
        assertEquals(limit + 1, count)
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
