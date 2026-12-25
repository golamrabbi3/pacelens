package com.w3artists.pacelens

import java.io.File
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class NativeRetainedClipTest {
    @Test
    fun retainsOnlyOneAndStaleReleaseCannotClearNewClip() {
        val lease = NativeRetainedClip()
        val first = File("first.mp4")
        val second = File("second.mp4")
        assertTrue(lease.retain(first))
        assertFalse(lease.retain(second))
        lease.release(first)
        assertTrue(lease.retain(second))
        lease.release(first)
        assertSame(second, lease.file)
        lease.release(second)
        assertNull(lease.file)
    }
}
