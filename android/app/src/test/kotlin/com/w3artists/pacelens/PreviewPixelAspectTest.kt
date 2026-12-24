package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PreviewPixelAspectTest {
    @Test
    fun absentPairIsUnknown() {
        assertNull(PreviewPixelAspect.from(null, null))
    }

    @Test
    fun preservesSourceReportedIntegerPair() {
        assertEquals(mapOf("width" to 8, "height" to 6), PreviewPixelAspect.from(8, 6)?.payload())
    }

    @Test(expected = IllegalArgumentException::class)
    fun partialPairIsInvalid() {
        PreviewPixelAspect.from(1, null)
    }

    @Test(expected = IllegalArgumentException::class)
    fun nonpositivePairIsInvalid() {
        PreviewPixelAspect.from(0, 1)
    }
}
