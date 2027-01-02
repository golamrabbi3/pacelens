package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CaptureCadenceSequenceTest {
    @Test
    fun unboundEventsCannotSupplyCadenceOrTerminalEvidence() {
        val sequence = CaptureCadenceSequence()
        sequence.observe(0, 1, 100)
        sequence.captureFailed(0, 2)
        assertNull(sequence.sequenceAborted(0))
        assertNull(sequence.sequenceCompleted(0, 2))
        assertEquals(0L, sequence.snapshot().resultCount)
        assertEquals(0L, sequence.snapshot().failedCaptures)
    }

    @Test
    fun foreignEventsCannotContaminateBoundSequence() {
        val sequence = CaptureCadenceSequence()
        sequence.bind(0)
        sequence.observe(0, 10, 100)
        sequence.observe(1, 100, 999)
        sequence.captureFailed(1, 101)
        assertNull(sequence.sequenceAborted(1))
        assertNull(sequence.sequenceCompleted(1, 101))
        sequence.observe(0, 11, 200)
        assertEquals(CaptureSequenceEnd.COMPLETED, sequence.sequenceCompleted(0, 11))
        assertEquals(2L, sequence.snapshot().resultCount)
        assertEquals(100L, sequence.snapshot().continuousElapsedNs)
    }

    @Test
    fun ownFailureStillContributesTerminalFrameWithoutTimestamp() {
        val sequence = CaptureCadenceSequence()
        sequence.bind(7)
        sequence.observe(7, 10, 100)
        sequence.captureFailed(7, 11)
        assertEquals(CaptureSequenceEnd.FRAME_MISMATCH, sequence.sequenceCompleted(7, 12))
        assertEquals(CaptureSequenceEnd.COMPLETED, sequence.sequenceCompleted(7, 11))
        assertEquals(1L, sequence.snapshot().failedCaptures)
        assertNull(sequence.snapshot().continuousElapsedNs)
    }

    @Test
    fun unscopedLossAndOwnAbortStillSuppressContinuity() {
        val sequence = CaptureCadenceSequence()
        sequence.bind(3)
        sequence.observe(3, 1, 100)
        sequence.observe(3, 2, 200)
        sequence.bufferLost()
        assertNull(sequence.snapshot().continuousElapsedNs)
        assertEquals(CaptureSequenceEnd.ABORTED, sequence.sequenceAborted(3))
        assertEquals(1L, sequence.snapshot().lostBuffers)
        assertEquals(1L, sequence.snapshot().abortedSequences)
    }

    @Test(expected = IllegalStateException::class)
    fun sequenceCannotBeRebound() {
        val sequence = CaptureCadenceSequence()
        sequence.bind(0)
        sequence.bind(1)
    }
}
