package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.assertThrows
import org.junit.Test

class NativeRecordingSelectionTest {
    private val fixed = mapOf(
        "cameraId" to "rear", "width" to 1280, "height" to 720,
        "minimumFps" to 120.0, "maximumFps" to 120.0, "isHighSpeed" to true
    )

    @Test
    fun fixedIntegralRequestRetainsExactSelection() {
        assertEquals(NativeRecordingProfile("rear", 1280, 720, 120, true),
            NativeRecordingSelection.parse(fixed))
    }

    @Test
    fun variableMalformedAndSub60RequestsFailClosed() {
        val invalid = listOf(
            fixed + ("minimumFps" to 30.0), fixed + ("width" to 1280.5),
            fixed + ("height" to Double.NaN), fixed + ("width" to Long.MAX_VALUE),
            fixed + ("cameraId" to ""), fixed + ("isHighSpeed" to "true"),
            fixed + ("minimumFps" to 30.0) + ("maximumFps" to 30.0)
        )
        invalid.forEach { assertThrows(Exception::class.java) { NativeRecordingSelection.parse(it) } }
    }

    @Test
    fun staleLeaseReleaseCannotAffectNewOwner() {
        val lease = NativeCaptureLease()
        val first = Any()
        val second = Any()
        assertTrue(lease.acquire(first))
        assertFalse(lease.acquire(second))
        lease.release(first)
        assertTrue(lease.acquire(second))
        lease.release(first)
        assertFalse(lease.acquire(first))
        lease.release(second)
        assertTrue(lease.acquire(first))
    }

    @Test
    fun rearOrientationUsesSensorAndDisplayRotation() {
        assertEquals(90, NativeRecordingSelection.orientation(90, 0))
        assertEquals(0, NativeRecordingSelection.orientation(90, 90))
        assertEquals(180, NativeRecordingSelection.orientation(90, 270))
        assertEquals(270, NativeRecordingSelection.orientation(270, 0))
        assertThrows(Exception::class.java) { NativeRecordingSelection.orientation(45, 0) }
    }
}
