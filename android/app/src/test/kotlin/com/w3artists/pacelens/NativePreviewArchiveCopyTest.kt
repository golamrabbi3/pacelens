package com.w3artists.pacelens

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.RandomAccessFile
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class NativePreviewArchiveCopyTest {
    @get:Rule val cache = TemporaryFolder()

    private fun archive(): File =
        File(cache.newFolder("pacelens-preview-test", "transfer-test"),
            NativePreviewArchiveCopy.FILENAME)

    @Test
    fun pinnedDescriptorReadsOriginalAfterRename() {
        val file = archive()
        val bytes = ByteArray(130_001) { (it % 251).toByte() }
        file.writeBytes(bytes)
        NativePreviewArchiveCopy.admit(cache.root, file.toURI().toString()).use { copy ->
            check(file.renameTo(File(file.parentFile, "old.tar")))
            file.writeBytes(byteArrayOf(9))
            val output = ByteArrayOutputStream()
            copy.writeTo { output }
            assertArrayEquals(bytes, output.toByteArray())
        }
    }

    @Test
    fun deniesOutsideLayoutAndRemoteUri() {
        val file = cache.newFile(NativePreviewArchiveCopy.FILENAME)
        for (uri in listOf(file.toURI().toString(), "file://remote/path.tar", "content://local/archive")) {
            assertThrows(IllegalArgumentException::class.java) {
                NativePreviewArchiveCopy.admit(cache.root, uri)
            }
        }
    }

    @Test
    fun deniesEmptyAndOversizedArchive() {
        val file = archive()
        for (size in listOf(0L, NativePreviewArchiveCopy.MAX_BYTES + 1)) {
            RandomAccessFile(file, "rw").use { it.setLength(size) }
            assertThrows(IllegalArgumentException::class.java) {
                NativePreviewArchiveCopy.admit(cache.root, file.toURI().toString())
            }
        }
    }
}
