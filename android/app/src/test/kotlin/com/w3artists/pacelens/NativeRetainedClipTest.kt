package com.w3artists.pacelens

import java.io.File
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
        lease.completeDeletion(first, false)
        assertSame(first, lease.fileFor(owner))
        assertTrue(lease.beginDeletion(first, owner))
        lease.completeDeletion(first, true)
        assertTrue(lease.retain(second, owner))
        lease.completeDeletion(first, true)
        assertSame(second, lease.fileFor(owner))
    }
}
