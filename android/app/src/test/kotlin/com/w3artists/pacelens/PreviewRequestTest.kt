package com.w3artists.pacelens

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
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
