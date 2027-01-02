package com.w3artists.pacelens

import org.junit.Assert.*
import org.junit.Test

class NativeCaptureQuarantineTest {
    @Test fun quarantineRejectsForeignOwner() {
        val lease = NativeCaptureLease()
        val owner = Any()
        assertTrue(lease.acquire(owner))
        lease.quarantine(Any())
        assertFalse(lease.requiresRestart)
        lease.release(owner)
        assertTrue(lease.acquire(Any()))
    }

    @Test fun quarantineCannotBeClearedByStaleRelease() {
        val lease = NativeCaptureLease()
        val owner = Any()
        assertTrue(lease.acquire(owner))
        lease.quarantine(owner)
        assertTrue(lease.requiresRestart)
        lease.release(owner)
        assertFalse(lease.acquire(Any()))
    }

    @Test fun cleanupFailurePreservesCause() {
        val failure = IllegalStateException("release failed")
        val error = assertThrows(NativeCaptureCleanupUnconfirmed::class.java) {
            requireCaptureCleanup { throw failure }
        }
        assertSame(failure, error.cause)
        requireCaptureCleanup { }
    }
}
