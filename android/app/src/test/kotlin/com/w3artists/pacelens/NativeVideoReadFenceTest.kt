package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NativeVideoReadFenceTest {
    @Test
    fun cleanupWaitsForEveryReaderAndRejectsNewAdmission() {
        val fence = NativeVideoReadFence()
        var started = 0
        assertTrue(fence.beginRead())
        assertTrue(fence.beginRead())
        assertTrue(fence.beginCleanup { started++ })
        assertFalse(fence.beginRead())
        assertTrue(fence.beginCleanup { started += 10 })
        assertFalse(fence.beginCleanup { started += 100 })
        fence.endRead()
        assertEquals(0, started)
        fence.endRead()
        assertEquals(1, started)
        assertFalse(fence.beginRead())
        fence.endCleanup()
        assertEquals(11, started)
        assertFalse(fence.beginRead())
        fence.endCleanup()
        assertTrue(fence.beginRead())
        fence.endRead()
    }

    @Test
    fun cleanupWithoutReadersStartsImmediatelyAndCanRetry() {
        val fence = NativeVideoReadFence()
        val starts = mutableListOf<Int>()
        assertTrue(fence.beginCleanup { starts.add(1) })
        assertEquals(listOf(1), starts)
        assertFalse(fence.beginRead())
        fence.endCleanup()
        assertTrue(fence.beginCleanup { starts.add(2) })
        assertEquals(listOf(1, 2), starts)
        fence.endCleanup()
    }
}
