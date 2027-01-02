package com.w3artists.pacelens

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class PreviewRequestTest {
    private val outputs = listOf(100L, 300L, 200L, 400L)

    @Test
    fun exactRequestDoesNotStopAtLargerReorderedOutput() {
        val request = PreviewRequest(File("unused.mp4"), 200L, requiresExactTimestamp = true)
        assertEquals(200L, outputs.firstOrNull(request::acceptsOutputTime) ?: -1L)
    }

    @Test
    fun exactRequestDoesNotSubstituteAnotherOutput() {
        val request = PreviewRequest(File("unused.mp4"), 250L, requiresExactTimestamp = true)
        assertNull(outputs.firstOrNull(request::acceptsOutputTime))
    }

    @Test
    fun freeSeekKeepsFirstOutputAtOrAfterTarget() {
        val request = PreviewRequest(File("unused.mp4"), 200L)
        assertEquals(300L, outputs.firstOrNull(request::acceptsOutputTime) ?: -1L)
    }

    @Test(expected = IllegalArgumentException::class)
    fun unknownTrackDurationRejectsPreview() {
        PreviewDecodeTiming(PreviewRequest(File("unused.mp4"), 0L), 0L)
    }

    @Test(expected = IllegalArgumentException::class)
    fun targetAtTrackEndRejectsPreview() {
        PreviewDecodeTiming(PreviewRequest(File("unused.mp4"), 500L), 500L)
    }

    @Test(expected = IllegalArgumentException::class)
    fun freeSeekRejectsDecodedTimeAtTrackEnd() {
        val timing = PreviewDecodeTiming(PreviewRequest(File("unused.mp4"), 200L), 500L)
        timing.acceptsOutputTime(500L)
    }

    @Test(expected = IllegalArgumentException::class)
    fun exactSeekRejectsNegativeDecodedTime() {
        val timing = PreviewDecodeTiming(PreviewRequest(File("unused.mp4"), 200L, true), 500L)
        timing.acceptsOutputTime(-1L)
    }

    @Test(expected = IllegalArgumentException::class)
    fun inputSampleBeyondTrackEndIsNotAdmissible() {
        val timing = PreviewDecodeTiming(PreviewRequest(File("unused.mp4"), 200L), 500L)
        timing.recordInputTime(501L)
    }

    @Test
    fun validReorderedOutputKeepsExactSelectionAndFreeSeekPolicy() {
        val exact = PreviewDecodeTiming(PreviewRequest(File("unused.mp4"), 200L, true), 500L)
        val free = PreviewDecodeTiming(PreviewRequest(File("unused.mp4"), 200L), 500L)
        listOf(100L, 200L, 300L, 400L).forEach(exact::recordInputTime)
        listOf(100L, 200L, 300L, 400L, 499L).forEach(free::recordInputTime)
        assertEquals(200L, outputs.firstOrNull(exact::acceptsOutputTime) ?: -1L)
        assertEquals(300L, outputs.firstOrNull(free::acceptsOutputTime) ?: -1L)
        assertTrue(free.acceptsOutputTime(499L))
    }

    @Test(expected = IllegalArgumentException::class)
    fun validButUnsubmittedDecodedTimeCannotMatchExactRequest() {
        val timing = PreviewDecodeTiming(PreviewRequest(File("unused.mp4"), 200L, true), 500L)
        timing.recordInputTime(100L)
        timing.recordInputTime(300L)
        timing.acceptsOutputTime(200L)
    }

    @Test(expected = IllegalArgumentException::class)
    fun freeSeekCannotAcceptUnsubmittedDecodedTime() {
        val timing = PreviewDecodeTiming(PreviewRequest(File("unused.mp4"), 200L), 500L)
        timing.recordInputTime(100L)
        timing.acceptsOutputTime(300L)
    }

    @Test(expected = IllegalArgumentException::class)
    fun duplicateInputTimestampRejectsBeforeDecode() {
        val timing = PreviewDecodeTiming(PreviewRequest(File("unused.mp4"), 200L), 500L)
        timing.recordInputTime(200L)
        timing.recordInputTime(200L)
    }

    @Test(expected = IllegalArgumentException::class)
    fun duplicateInputTimestampRejectsAfterOutputConsumption() {
        val timing = PreviewDecodeTiming(PreviewRequest(File("unused.mp4"), 200L), 500L)
        timing.recordInputTime(100L)
        assertFalse(timing.acceptsOutputTime(100L))
        timing.recordInputTime(100L)
    }

    @Test(expected = IllegalArgumentException::class)
    fun nonselectedOutputAlsoConsumesItsQueuedTimestamp() {
        val timing = PreviewDecodeTiming(PreviewRequest(File("unused.mp4"), 200L, true), 500L)
        timing.recordInputTime(300L)
        assertFalse(timing.acceptsOutputTime(300L))
        timing.acceptsOutputTime(300L)
    }

    @Test
    fun queuedTimestampRetentionIsBoundedEvenAfterConsumption() {
        val limit = MAX_PREVIEW_DECODE_ITERATIONS.toLong()
        val timing = PreviewDecodeTiming(PreviewRequest(File("unused.mp4"), 0L), limit + 1)
        repeat(MAX_PREVIEW_DECODE_ITERATIONS) {
            timing.recordInputTime(it.toLong())
            assertTrue(timing.acceptsOutputTime(it.toLong()))
        }
        try {
            timing.recordInputTime(limit)
            fail("Timestamp budget must reject another submission.")
        } catch (error: IllegalArgumentException) {
            assertEquals("Decoder timestamp limit exceeded.", error.message)
        }
    }

    @Test
    fun parsedNativeTimeEnablesExactSelectionOnlyWhenSupplied() {
        val file = File.createTempFile("pacelens-preview-", ".mp4")
        try {
            val args = mapOf("uri" to file.toURI().toString(), "timestampUs" to 200L)
            assertFalse(PreviewRequest.from(args).requiresExactTimestamp)
            val exact = PreviewRequest.from(args + ("nativeTime" to listOf(200L, 1_000_000L)))
            assertTrue(exact.requiresExactTimestamp)
        } finally {
            file.delete()
        }
    }

    @Test(expected = IllegalArgumentException::class)
    fun contradictoryNativeTimeCannotEnableExactSelection() {
        PreviewRequest.from(mapOf("timestampUs" to 200L, "nativeTime" to listOf(201L, 1_000_000L)))
    }
}
