package com.w3artists.pacelens

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Test

class NativeClipCopyTest {
    @Test
    fun preservesBytesAcrossBufferBoundaries() {
        val bytes = ByteArray(130_001) { (it % 251).toByte() }
        val output = ByteArrayOutputStream()
        NativeClipCopy.copyExact(ByteArrayInputStream(bytes), output, bytes.size.toLong())
        assertArrayEquals(bytes, output.toByteArray())
    }

    @Test
    fun refusesTruncatedOrGrowingSources() {
        for (expected in listOf(2L, 4L)) {
            val output = ByteArrayOutputStream()
            assertThrows(IllegalStateException::class.java) {
                NativeClipCopy.copyExact(ByteArrayInputStream(byteArrayOf(1, 2, 3)), output, expected)
            }
            assertEquals(minOf(3L, expected).toInt(), output.size())
        }
    }

    @Test
    fun rejectsInvalidBudgetBeforeWriting() {
        for (expected in listOf(0L, NativeRecordingBudget.MAX_FILE_BYTES + 1)) {
            val output = ByteArrayOutputStream()
            assertThrows(IllegalArgumentException::class.java) {
                NativeClipCopy.copyExact(ByteArrayInputStream(byteArrayOf(1)), output, expected)
            }
            assertEquals(0, output.size())
        }
    }

    @Test
    fun staleSnapshotCannotOpenOutput() {
        val file = File.createTempFile("pacelens-copy", ".mp4")
        try {
            file.writeBytes(byteArrayOf(1, 2))
            val copy = NativeClipCopy(file)
            file.appendBytes(byteArrayOf(3))
            var opened = false
            assertThrows(IllegalStateException::class.java) {
                copy.writeTo {
                    opened = true
                    ByteArrayOutputStream()
                }
            }
            assertFalse(opened)
        } finally {
            file.delete()
        }
    }

    @Test
    fun successfulFileExportProducesIdenticalBytes() {
        val file = File.createTempFile("pacelens-copy", ".mp4")
        try {
            val bytes = byteArrayOf(1, 2, 3, 4)
            file.writeBytes(bytes)
            val output = ByteArrayOutputStream()
            NativeClipCopy(file).writeTo { output }
            assertArrayEquals(bytes, output.toByteArray())
        } finally {
            file.delete()
        }
    }
}
