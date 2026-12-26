package com.w3artists.pacelens

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class NativeRetainedClipTest {
    @Test
    fun rejectsForeignOwnerAndDuplicateDeletion() {
        val lease = NativeRetainedClip()
        val first = File("first.mp4")
        val owner = Any()
        assertTrue(lease.retain(first, owner))
        assertFalse(lease.retain(File("second.mp4"), Any()))
        assertNull(lease.fileFor(Any()))
        assertFalse(lease.beginDeletion(first, Any()))
        assertTrue(lease.beginDeletion(first, owner))
        assertFalse(lease.beginDeletion(first, owner))
        lease.completeDeletion(first, true)
        assertNull(lease.file)
    }

    @Test
    fun failedDeletionCanRetryAndStaleCompletionCannotClearNewClip() {
        val lease = NativeRetainedClip()
        val first = File("first.mp4")
        val second = File("second.mp4")
        val owner = Any()
        assertTrue(lease.retain(first, owner))
        assertTrue(lease.beginDeletion(first, owner))
        assertEquals(RetainedDeletion.FINISHED, lease.completeDeletion(first, false))
        assertFalse(lease.blocksCapture)
        assertSame(first, lease.fileFor(owner))
        assertTrue(lease.beginDeletion(first, owner))
        lease.completeDeletion(first, true)
        assertTrue(lease.retain(second, owner))
        lease.completeDeletion(first, true)
        assertSame(second, lease.fileFor(owner))
    }

    @Test
    fun detachDuringDeletionJoinsExistingAttemptAndRetriesOnce() {
        val lease = NativeRetainedClip()
        val file = File("capture.mp4")
        val owner = Any()
        assertTrue(lease.retain(file, owner))
        assertTrue(lease.beginDeletion(file, owner))
        assertNull(lease.detach(Any()))
        assertFalse(lease.blocksCapture)
        assertSame(file, lease.detach(owner))
        assertTrue(lease.blocksCapture)
        assertFalse(lease.beginDeletion(file, owner))
        assertEquals(RetainedDeletion.RETRY, lease.completeDeletion(file, false))
        assertFalse(lease.requiresRestart)
        assertFalse(lease.beginDeletion(file, owner))
        assertEquals(RetainedDeletion.FINISHED, lease.completeDeletion(file, true, false))
        assertFalse(lease.blocksCapture)
        assertNull(lease.file)
    }

    @Test
    fun exhaustedDetachedRetryRequiresRestartAndKeepsExactFile() {
        val lease = NativeRetainedClip()
        val file = File("capture.mp4")
        val owner = Any()
        assertTrue(lease.retain(file, owner))
        assertSame(file, lease.detach(owner))
        assertTrue(lease.beginDeletion(file, owner))
        assertEquals(RetainedDeletion.RETRY, lease.completeDeletion(file, false))
        assertEquals(RetainedDeletion.FINISHED, lease.completeDeletion(file, false, false))
        assertTrue(lease.requiresRestart)
        assertTrue(lease.blocksCapture)
        assertSame(file, lease.file)
        assertFalse(lease.beginDeletion(file, owner))
        assertEquals(RetainedDeletion.STALE, lease.completeDeletion(file, true))
        assertTrue(lease.requiresRestart)
    }

    @Test
    fun rejectedDetachedDeletionCannotClaimRetryOrSuccess() {
        val lease = NativeRetainedClip()
        val file = File("capture.mp4")
        val owner = Any()
        assertTrue(lease.retain(file, owner))
        lease.detach(owner)
        assertTrue(lease.beginDeletion(file, owner))
        assertEquals(RetainedDeletion.FINISHED, lease.completeDeletion(file, false, false))
        assertTrue(lease.requiresRestart)
        assertSame(file, lease.file)
    }
}
