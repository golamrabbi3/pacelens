package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class NativeRecordingProfileTest {
    private val profile = NativeRecordingProfile("rear", 1280, 720, 120, true)

    private val exact = mapOf(
        "cameraId" to "rear", "width" to 1280, "height" to 720,
        "minimumFps" to 120.0, "maximumFps" to 120.0, "isHighSpeed" to true
    )

    @Test
    fun requiresExactFixedAdvertisedProfile() {
        assertTrue(profile.matches(exact))
        assertFalse(profile.matches(exact + ("minimumFps" to 30.0)))
        assertFalse(profile.matches(exact + ("maximumFps" to 240.0)))
        assertFalse(profile.matches(exact + ("isHighSpeed" to false)))
        assertFalse(profile.matches(exact + ("cameraId" to "other")))
        assertFalse(profile.matches(exact + ("width" to 1920)))
        assertFalse(profile.matches(exact + ("height" to 1080)))
    }

    @Test
    fun bitrateRespectsCodecAndLocalBudget() {
        assertEquals(22_118_400, NativeRecordingBudget.bitrate(profile, 1, 48_000_000))
        assertEquals(10_000_000, NativeRecordingBudget.bitrate(profile, 1, 10_000_000))
        assertEquals(30_000_000, NativeRecordingBudget.bitrate(profile, 30_000_000, 48_000_000))
        assertNull(NativeRecordingBudget.bitrate(profile, 49_000_000, 80_000_000))
        assertNull(NativeRecordingBudget.bitrate(profile, 0, 80_000_000))
        assertNull(NativeRecordingBudget.bitrate(profile, 10, 9))
    }

    @Test
    fun extremeDimensionsDoNotOverflowBitrate() {
        val large = NativeRecordingProfile("rear", Int.MAX_VALUE, Int.MAX_VALUE, Int.MAX_VALUE, true)
        assertEquals(NativeRecordingBudget.MAX_BITRATE,
            NativeRecordingBudget.bitrate(large, 1, Int.MAX_VALUE))
    }

    @Test
    fun finalizedFileMustFitPositiveByteBudget() {
        assertFalse(NativeRecordingBudget.acceptsFileSize(0))
        assertTrue(NativeRecordingBudget.acceptsFileSize(1))
        assertTrue(NativeRecordingBudget.acceptsFileSize(NativeRecordingBudget.MAX_FILE_BYTES))
        assertFalse(NativeRecordingBudget.acceptsFileSize(NativeRecordingBudget.MAX_FILE_BYTES + 1))
    }

    @Test
    fun finalizedDurationMustFitPositiveBudget() {
        assertFalse(NativeRecordingBudget.acceptsDurationUs(0))
        assertTrue(NativeRecordingBudget.acceptsDurationUs(1))
        assertTrue(NativeRecordingBudget.acceptsDurationUs(20_000_000))
        assertFalse(NativeRecordingBudget.acceptsDurationUs(20_000_001))
    }
}
