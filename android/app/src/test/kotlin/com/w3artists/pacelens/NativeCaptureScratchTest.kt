package com.w3artists.pacelens

import java.io.File
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class NativeCaptureScratchTest {
    @get:Rule val folder = TemporaryFolder()

    @Test fun recoveryDeletesOnlyCaptureScratchFiles() {
        val directory = folder.newFolder("pacelens-native-capture").canonicalFile
        val orphan = File(directory, "pacelens-capture-123.mp4").apply { writeText("fixture") }
        val other = File(directory, "imported.mp4").apply { writeText("fixture") }
        val unrelated = File(directory, "pacelens-capture-not-video.txt").apply { writeText("fixture") }
        val subdirectory = File(directory, "pacelens-capture-folder.mp4").apply { mkdir() }
        NativeCaptureScratch.recoverDirectory(directory)
        assertFalse(orphan.exists())
        assertTrue(other.isFile)
        assertTrue(unrelated.isFile)
        assertTrue(subdirectory.isDirectory)
    }

    @Test fun recoveryRefusesUnrelatedDirectory() {
        val directory = folder.newFolder("other").canonicalFile
        val original = File(directory, "pacelens-capture-123.mp4").apply { writeText("fixture") }
        assertThrows(IllegalStateException::class.java) {
            NativeCaptureScratch.recoverDirectory(directory)
        }
        assertTrue(original.isFile)
    }
}
