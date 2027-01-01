package com.w3artists.pacelens

import android.media.MediaExtractor
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class InspectionSamplePrefixTest {
    private fun collect(vararg samples: CompressedVideoSample, durationUs: Long? = 100_000L): List<Long> {
        val iterator = samples.iterator()
        return InspectionSamplePrefix.collect(durationUs,
            next = { if (iterator.hasNext()) iterator.next() else null }, nowMs = { 0 })
    }

    @Test
    fun keepsReorderedAndRepeatedPtsInExtractorOrder() {
        val times = collect(CompressedVideoSample(0, 0), CompressedVideoSample(20, 0),
            CompressedVideoSample(10, 0), CompressedVideoSample(20, 0))
        assertEquals(listOf(0L, 20L, 10L, 20L), times)
        val diagnostics = InspectionTimestampDiagnostics(times)
        assertFalse(diagnostics.monotonic)
        assertTrue(diagnostics.duplicated)
        assertNull(diagnostics.averageIntervalUs)
    }

    @Test
    fun reorderingWithoutDuplicatesStillSuppressesIntervalAverage() {
        val diagnostics = InspectionTimestampDiagnostics(listOf(0L, 20L, 10L))
        assertFalse(diagnostics.monotonic)
        assertFalse(diagnostics.duplicated)
        assertNull(diagnostics.averageIntervalUs)
    }

    @Test
    fun adjacentDuplicatesAreNotMonotonic() {
        val diagnostics = InspectionTimestampDiagnostics(listOf(0L, 10L, 10L))
        assertFalse(diagnostics.monotonic)
        assertTrue(diagnostics.duplicated)
        assertNull(diagnostics.averageIntervalUs)
    }

    @Test
    fun orderedSamplesRetainObservedAverageAndIrregularity() {
        val diagnostics = InspectionTimestampDiagnostics(listOf(0L, 10L, 20L, 40L))
        assertTrue(diagnostics.monotonic)
        assertFalse(diagnostics.duplicated)
        assertEquals(13L, diagnostics.averageIntervalUs)
        assertTrue(diagnostics.irregular)
    }

    @Test
    fun rejectsLateInvalidTimestampFlagOrKnownSize() {
        val invalid = listOf(CompressedVideoSample(-1, 0), CompressedVideoSample(100_000, 0),
            CompressedVideoSample(20, MediaExtractor.SAMPLE_FLAG_ENCRYPTED),
            CompressedVideoSample(20, MediaExtractor.SAMPLE_FLAG_PARTIAL_FRAME),
            CompressedVideoSample(20, 0, 0))
        for (sample in invalid) {
            assertThrows(IllegalArgumentException::class.java) {
                collect(CompressedVideoSample(0, 0), sample)
            }
        }
    }

    @Test
    fun stopsAtPrefixLimitWithoutRequestingAnotherSample() {
        var reads = 0
        val times = InspectionSamplePrefix.collect(null, next = {
            CompressedVideoSample((reads++).toLong(), 0)
        }, nowMs = { 0 })
        assertEquals(InspectionSamplePrefix.MAX_SAMPLES, reads)
        assertEquals(reads, times.size)
    }

    @Test
    fun rejectsDeadlineReachedDuringEndOfStreamRead() {
        var time = 0L
        assertThrows(IllegalStateException::class.java) {
            InspectionSamplePrefix.collect(null, next = {
                time = InspectionSamplePrefix.MAX_SCAN_MS
                null
            }, nowMs = { time })
        }
    }
}
