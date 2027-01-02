package com.w3artists.pacelens

import java.io.File
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test

class NativeUnretainedClipTest {
    @Test
    fun failedDisposalKeepsExactLeaseQuarantinedUntilRetry() {
        val clip = NativeUnretainedClip()
        val file = File("first.mp4")
        clip.collect(file)
        clip.quarantine()
        assertSame(file, clip.beginDeletion())
        assertNull(clip.beginDeletion())
        clip.completeDeletion(file, false)
        assertSame(file, clip.file)
        assertNull(clip.previewCandidate)
        assertSame(file, clip.beginDeletion())
        clip.completeDeletion(file, true)
        assertNull(clip.file)
    }

    @Test
    fun staleCompletionCannotClearNewClipAndManualFailurePreservesPreview() {
        val clip = NativeUnretainedClip()
        val first = File("first.mp4")
        val second = File("second.mp4")
        clip.collect(first)
        clip.beginDeletion()
        clip.completeDeletion(first, false)
        assertSame(first, clip.previewCandidate)
        clip.transfer(first)
        clip.collect(second)
        clip.beginDeletion()
        clip.completeDeletion(first, true)
        assertSame(second, clip.file)
        assertSame(second, clip.deleting)
    }
}
