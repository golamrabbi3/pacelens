package com.w3artists.pacelens

import java.io.File
import java.net.URI
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AndroidVideoSourceTest {
    @Test
    fun localFileUsesDecodedPathAndRejectsMissingFile() {
        val file = File.createTempFile("pace lens ", ".mp4")
        try {
            val uri = AndroidVideoSource.inspectionUri(file.toURI().toString())
            assertEquals(file, AndroidVideoSource.localFile(uri))
        } finally {
            file.delete()
        }
        assertTrue(runCatching { AndroidVideoSource.localFile(file.toURI()) }.isFailure)
    }

    @Test
    fun providerUriKeepsQueryAndEncodedPathForResolver() {
        val raw = "content://media/video/primary%3A123?original=true"
        assertEquals(URI(raw), AndroidVideoSource.inspectionUri(raw))
    }

    @Test
    fun rejectsNonlocalOrAmbiguousSourceUris() {
        val invalid = listOf("https://example.org/clip.mp4", "http://example.org/clip.mp4",
            "rtsp://example.org/clip", "file://remote/tmp/clip.mp4", "file:clip.mp4",
            "file:///tmp/clip.mp4?x=1", "file:///tmp/clip.mp4#t", "content:video/1",
            "content:///video/1", "content://media/video/1#t", "file:///tmp/%xx.mp4")
        invalid.forEach { raw ->
            assertTrue(raw, runCatching { AndroidVideoSource.inspectionUri(raw) }.isFailure)
        }
    }

    @Test
    fun descriptorRangeRejectsOverflowAndUnknownOffset() {
        assertTrue(AndroidVideoSource.validDescriptorRange(0, -1))
        assertTrue(AndroidVideoSource.validDescriptorRange(20, 100))
        assertFalse(AndroidVideoSource.validDescriptorRange(20, -1))
        assertFalse(AndroidVideoSource.validDescriptorRange(-1, 100))
        assertFalse(AndroidVideoSource.validDescriptorRange(0, 0))
        assertFalse(AndroidVideoSource.validDescriptorRange(0, -2))
        assertFalse(AndroidVideoSource.validDescriptorRange(Long.MAX_VALUE, 1))
    }
}
