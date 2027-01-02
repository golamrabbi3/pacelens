package com.w3artists.pacelens

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CameraProfileRatesTest {
    @Test
    fun singleStreamRateRequiresReportedDurationAndAllowsNanosecondRounding() {
        assertTrue(CameraProfileRates.fitsSingleStream(16_666_667L, 60))
        assertFalse(CameraProfileRates.fitsSingleStream(16_666_668L, 60))
        assertTrue(CameraProfileRates.fitsSingleStream(8_333_334L, 120))
        assertFalse(CameraProfileRates.fitsSingleStream(8_333_335L, 120))
        assertFalse(CameraProfileRates.fitsSingleStream(33_333_333L, 60))
        assertFalse(CameraProfileRates.fitsSingleStream(0L, 60))
        assertFalse(CameraProfileRates.fitsSingleStream(-1L, 60))
        assertFalse(CameraProfileRates.fitsSingleStream(1L, 59))
    }
}
