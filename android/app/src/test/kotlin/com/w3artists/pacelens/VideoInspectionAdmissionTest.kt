package com.w3artists.pacelens

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.assertThrows
import org.junit.Test

class VideoInspectionAdmissionTest {
    @Test
    fun activeInspectionRejectsOtherRequestsUntilWorkerFinishes() {
        val admission = VideoInspectionAdmission(NativeVideoReadFence())
        assertTrue(admission.begin())
        assertFalse(admission.begin())
        admission.finish()
        assertTrue(admission.begin())
        admission.finish()
        assertThrows(IllegalStateException::class.java) { admission.finish() }
    }

    @Test
    fun cleanupWaitsForActiveInspectionAndBlocksReadmission() {
        val fence = NativeVideoReadFence()
        val admission = VideoInspectionAdmission(fence)
        var cleanupStarted = false
        assertTrue(admission.begin())
        assertTrue(fence.beginCleanup { cleanupStarted = true })
        assertFalse(cleanupStarted)
        assertFalse(admission.begin())
        admission.finish()
        assertTrue(cleanupStarted)
        assertFalse(admission.begin())
        fence.endCleanup()
        assertTrue(admission.begin())
        admission.finish()
    }
}
