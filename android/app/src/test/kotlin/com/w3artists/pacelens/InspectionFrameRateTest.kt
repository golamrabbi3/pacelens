package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class InspectionFrameRateTest {
    @Test
    fun captureMetadataCannotPromoteThirtyFpsTrack() {
        val rates = InspectionFrameRate(30.0, 240.0, 33_333)
        assertEquals(30.0, rates.nominalFps, 0.0)
        assertTrue(rates.likelyReencoded)
        assertFalse(rates.usesPrefix)
    }

    @Test
    fun retainsFractionalReportedTrackRate() {
        val rates = InspectionFrameRate(59.94, 60.0, 16_667)
        assertEquals(59.94, rates.nominalFps, 0.0)
        assertFalse(rates.likelyReencoded)
    }

    @Test
    fun invalidTrackRateFallsBackToObservedPrefixOnly() {
        for (track in listOf(null, Double.NaN, Double.POSITIVE_INFINITY, 0.0, -1.0)) {
            val rates = InspectionFrameRate(track, 240.0, 20_000)
            assertEquals(50.0, rates.nominalFps, 0.0)
            assertTrue(rates.usesPrefix)
            assertFalse(rates.likelyReencoded)
        }
    }

    @Test
    fun absentOrInvalidPrefixDoesNotUseCaptureRate() {
        for (interval in listOf(null, 0L, -1L, 2_000_000L)) {
            val rates = InspectionFrameRate(null, 240.0, interval)
            assertEquals(0.0, rates.nominalFps, 0.0)
            assertFalse(rates.usesPrefix)
        }
    }

    @Test
    fun invalidCaptureMetadataCannotTriggerReencodingWarning() {
        val rates = InspectionFrameRate(120.0, Double.POSITIVE_INFINITY, 8333)
        assertNull(rates.captureFps)
        assertFalse(rates.likelyReencoded)
        assertEquals(120.0, rates.nominalFps, 0.0)
    }
}
