package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CaptureCadenceAccumulatorTest {
    @Test
    fun continuousResultsPreserveNanosecondIntervals() {
        val accumulator = CaptureCadenceAccumulator()
        accumulator.observe(100, 5_000_000_000L)
        accumulator.observe(101, 5_004_166_667L)
        accumulator.observe(102, 5_008_333_333L)
        val report = accumulator.snapshot()
        assertEquals(3L, report.resultCount)
        assertEquals(2L, report.adjacentIntervals)
        assertEquals(4_166_666L, report.minimumIntervalNs)
        assertEquals(4_166_667L, report.maximumIntervalNs)
        assertEquals(8_333_333L, report.continuousElapsedNs)
        assertEquals(listOf(0L, 4_166_667L, 8_333_333L), report.continuousResultOffsetsNs)
    }

    @Test
    fun missingTimestampAndFrameGapNeverBridged() {
        val accumulator = CaptureCadenceAccumulator()
        accumulator.observe(10, 1000)
        accumulator.observe(11, null)
        accumulator.observe(12, 3000)
        accumulator.observe(14, 5000)
        accumulator.observe(15, 6000)
        val report = accumulator.snapshot()
        assertEquals(5L, report.resultCount)
        assertEquals(4L, report.validTimestampCount)
        assertEquals(1L, report.frameDiscontinuities)
        assertEquals(1L, report.adjacentIntervals)
        assertEquals(1000L, report.minimumIntervalNs)
        assertNull(report.continuousElapsedNs)
        assertNull(report.continuousResultOffsetsNs)
    }

    @Test
    fun duplicateAndReversedTimestampsAreNotAcceptedIntervals() {
        val accumulator = CaptureCadenceAccumulator()
        accumulator.observe(1, 100)
        accumulator.observe(2, 100)
        accumulator.observe(3, 90)
        val report = accumulator.snapshot()
        assertEquals(2L, report.nonIncreasingTimestamps)
        assertEquals(0L, report.adjacentIntervals)
        assertNull(report.minimumIntervalNs)
        assertNull(report.continuousElapsedNs)
        assertNull(report.continuousResultOffsetsNs)
    }

    @Test
    fun failedCaptureBreaksContinuityAndLossOrAbortSuppressesElapsed() {
        val accumulator = CaptureCadenceAccumulator()
        accumulator.observe(1, 100)
        accumulator.captureFailed(2)
        accumulator.observe(3, 300)
        accumulator.observe(4, 400)
        accumulator.bufferLost()
        accumulator.sequenceAborted()
        val report = accumulator.snapshot()
        assertEquals(1L, report.failedCaptures)
        assertEquals(1L, report.lostBuffers)
        assertEquals(1L, report.abortedSequences)
        assertEquals(1L, report.adjacentIntervals)
        assertNull(report.continuousElapsedNs)
        assertNull(report.continuousResultOffsetsNs)
    }

    @Test
    fun terminalFrameMatchesHighestObservedResult() {
        val accumulator = CaptureCadenceAccumulator()
        accumulator.observe(12, 300)
        accumulator.observe(11, 200)
        assertTrue(accumulator.matchesTerminalFrame(12))
        assertFalse(accumulator.matchesTerminalFrame(11))
    }

    @Test
    fun terminalFrameCanBeReportedByFailureWithoutInventingTimestamp() {
        val accumulator = CaptureCadenceAccumulator()
        accumulator.observe(1, 100)
        accumulator.captureFailed(2)
        assertTrue(accumulator.matchesTerminalFrame(2))
        assertFalse(accumulator.matchesTerminalFrame(1))
        assertEquals(1L, accumulator.snapshot().resultCount)
        assertNull(accumulator.snapshot().continuousElapsedNs)
    }

    @Test
    fun terminalFrameCannotClaimUnobservedTrailingResult() {
        val accumulator = CaptureCadenceAccumulator()
        accumulator.observe(1, 100)
        accumulator.observe(2, 200)
        assertFalse(accumulator.matchesTerminalFrame(3))
        assertTrue(accumulator.matchesTerminalFrame(2))
    }

    @Test
    fun emptyOrInvalidCallbackCannotMatchTerminalFrame() {
        val accumulator = CaptureCadenceAccumulator()
        assertFalse(accumulator.matchesTerminalFrame(0))
        accumulator.observe(-1, 100)
        accumulator.captureFailed(-1)
        assertFalse(accumulator.matchesTerminalFrame(-1))
        assertFalse(accumulator.matchesTerminalFrame(0))
    }

    @Test
    fun terminalFrameMaximumDoesNotOverflow() {
        val accumulator = CaptureCadenceAccumulator()
        accumulator.observe(Long.MAX_VALUE - 1, 100)
        accumulator.captureFailed(Long.MAX_VALUE)
        assertTrue(accumulator.matchesTerminalFrame(Long.MAX_VALUE))
    }

    @Test
    fun boundedOffsetsDoNotTruncateOrChangeSummary() {
        val accumulator = CaptureCadenceAccumulator()
        repeat(2400) { i -> accumulator.observe(i.toLong(), Long.MAX_VALUE - 2400 + i) }
        val snapshot = accumulator.snapshot()
        assertEquals(2400, snapshot.continuousResultOffsetsNs?.size)
        assertEquals(2399L, snapshot.continuousResultOffsetsNs?.last())
        accumulator.observe(2400, Long.MAX_VALUE)
        assertEquals(2401L, accumulator.snapshot().resultCount)
        assertEquals(2400L, accumulator.snapshot().continuousElapsedNs)
        assertNull(accumulator.snapshot().continuousResultOffsetsNs)
        assertEquals(2400, snapshot.continuousResultOffsetsNs?.size)
    }

    @Test
    fun emptyAndSingleResultHaveNoInterval() {
        val accumulator = CaptureCadenceAccumulator()
        assertNull(accumulator.snapshot().continuousElapsedNs)
        accumulator.observe(7, 0)
        assertEquals(1L, accumulator.snapshot().validTimestampCount)
        assertNull(accumulator.snapshot().continuousElapsedNs)
    }
}
