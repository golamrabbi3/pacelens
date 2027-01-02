package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class NativeScratchRecoveryTest {
    @Test fun waitsForReadersAndRejectsDuplicateRecovery() {
        val fence = NativeVideoReadFence()
        val recovery = NativeScratchRecovery(fence)
        var finish: ScratchRecoveryCompletion? = null
        val results = mutableListOf<Boolean>()
        assertTrue(fence.beginRead())
        recovery.prepare({ finish = it }, { results.add(it.isSuccess) })
        assertNull(finish)
        assertFalse(fence.beginRead())
        recovery.prepare({ error("Duplicate recovery") }, { results.add(it.isSuccess) })
        assertEquals(listOf(false), results)
        fence.endRead()
        assertFalse(fence.beginRead())
        finish!!(Result.success(Unit))
        assertEquals(listOf(false, true), results)
        assertTrue(fence.beginRead())
        fence.endRead()
    }

    @Test fun failedRecoveryCanRetryButSuccessfulRecoveryIsNotRepeated() {
        val fence = NativeVideoReadFence()
        val recovery = NativeScratchRecovery(fence)
        val results = mutableListOf<Boolean>()
        recovery.prepare({ it(Result.failure(IllegalStateException("Failed"))) }, { results.add(it.isSuccess) })
        assertTrue(fence.beginRead())
        fence.endRead()
        recovery.prepare({ it(Result.success(Unit)) }, { results.add(it.isSuccess) })
        recovery.prepare({ error("Already recovered") }, { results.add(it.isSuccess) })
        assertEquals(listOf(false, true, true), results)
    }

    @Test fun rejectedFenceAdmissionDoesNotMarkRecoveryReady() {
        val fence = NativeVideoReadFence()
        val recovery = NativeScratchRecovery(fence)
        val results = mutableListOf<Boolean>()
        assertTrue(fence.beginCleanup {})
        assertTrue(fence.beginCleanup {})
        recovery.prepare({ error("Not admitted") }, { results.add(it.isSuccess) })
        fence.endCleanup()
        fence.endCleanup()
        recovery.prepare({ it(Result.success(Unit)) }, { results.add(it.isSuccess) })
        assertEquals(listOf(false, true), results)
    }
}
