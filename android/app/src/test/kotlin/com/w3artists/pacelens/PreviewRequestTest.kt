package com.w3artists.pacelens

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Test

class PreviewRequestTest {
    @Test
    fun acceptsLocalFileAndIntegerTimestamp() {
        val file = File.createTempFile("pace preview", ".mp4")
        try {
            val request = PreviewRequest.from(mapOf("uri" to file.toURI().toString(), "timestampUs" to 123))
            assertEquals(file, request.file)
            assertEquals(123L, request.timestampUs)
        } finally {
            file.delete()
        }
    }

    @Test
    fun acceptsOriginalAndroidTimestampPair() {
        val file = File.createTempFile("pace preview", ".mp4")
        try {
            val request = PreviewRequest.from(mapOf(
                "uri" to file.toURI().toString(), "timestampUs" to 123,
                "nativeTime" to listOf(123L, 1_000_000L)
            ))
            assertEquals(123L, request.timestampUs)
        } finally {
            file.delete()
        }
    }

    @Test(expected = IllegalArgumentException::class)
    fun refusesContradictoryNativeTimestamp() {
        PreviewRequest.from(mapOf("uri" to "file:///local/clip.mov",
            "timestampUs" to 33333, "nativeTime" to listOf(1, 30)))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsRemoteUri() {
        PreviewRequest.from(mapOf("uri" to "https://example.com/clip.mp4", "timestampUs" to 0L))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsNegativeTimestamp() {
        PreviewRequest.from(mapOf("uri" to "file:///local/clip.mov", "timestampUs" to -1L))
    }

    @Test(expected = IllegalStateException::class)
    fun rejectsFractionalTimestamp() {
        PreviewRequest.from(mapOf("uri" to "file:///local/clip.mov", "timestampUs" to 1.5))
    }
}
