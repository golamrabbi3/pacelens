package com.w3artists.pacelens

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class NativePreviewCacheRecoveryTest {
    @get:Rule val cache = TemporaryFolder()

    private fun bundle(name: String) = cache.newFolder("pacelens-preview-$name")

    @Test
    fun removesOnlyRecognizedPartialBundleAndArchive() {
        val orphan = bundle("old")
        File(orphan, "0.png").writeBytes(byteArrayOf(1))
        File(orphan, "report.json").writeText("{}")
        val transfer = File(orphan, "transfer-old").apply { mkdir() }
        File(transfer, NativePreviewArchiveCopy.FILENAME).writeBytes(byteArrayOf(2))
        val unrelated = cache.newFolder("other-cache")
        val source = File(unrelated, "source.mp4").apply { writeBytes(byteArrayOf(3)) }
        NativePreviewCacheRecovery().recoverOnce(cache.root)
        assertFalse(orphan.exists())
        assertTrue(source.exists())
    }

    @Test
    fun sameProcessNeverDeletesNewStagingAfterFirstRecovery() {
        val recovery = NativePreviewCacheRecovery()
        recovery.recoverOnce(cache.root)
        val current = bundle("active")
        recovery.recoverOnce(cache.root)
        assertTrue(current.exists())
        NativePreviewCacheRecovery().recoverOnce(cache.root)
        assertFalse(current.exists())
    }

    @Test
    fun unknownEntriesPreventDeletionAndPermitSafeRetry() {
        val orphan = bundle("unexpected")
        val report = File(orphan, "report.json").apply { writeText("{}") }
        val unknown = File(orphan, "source.mp4").apply { writeBytes(byteArrayOf(3)) }
        val recovery = NativePreviewCacheRecovery()
        assertThrows(IllegalStateException::class.java) { recovery.recoverOnce(cache.root) }
        assertTrue(report.exists())
        assertTrue(unknown.exists())
        check(unknown.delete())
        recovery.recoverOnce(cache.root)
        assertFalse(orphan.exists())
    }

    @Test
    fun symlinkCannotDeleteTargetOrOtherBundleEntries() {
        val orphan = bundle("linked")
        val report = File(orphan, "report.json").apply { writeText("{}") }
        val target = cache.newFile("source.mp4")
        Files.createSymbolicLink(File(orphan, "0.png").toPath(), target.toPath())
        assertThrows(IllegalStateException::class.java) {
            NativePreviewCacheRecovery().recoverOnce(cache.root)
        }
        assertTrue(report.exists())
        assertTrue(target.exists())
    }
}
