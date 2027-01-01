package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class InspectionTrackGeometryTest {
    @Test
    fun cardinalRotationUsesTheSameUprightDimensionsAsPreview() {
        assertEquals(PreviewSize(1920, 1080), inspectionTrackSize(1920, 1080, 0))
        assertEquals(PreviewSize(1080, 1920), inspectionTrackSize(1920, 1080, 90))
        assertEquals(PreviewSize(1920, 1080), inspectionTrackSize(1920, 1080, 180))
        assertEquals(PreviewSize(1080, 1920), inspectionTrackSize(1920, 1080, 270))
    }

    @Test
    fun invalidDimensionsFailRatherThanBorrowingOtherTrackMetadata() {
        for ((width, height) in listOf(0 to 1080, 1920 to 0, -1 to 720, 1280 to -1)) {
            assertThrows(IllegalArgumentException::class.java) {
                inspectionTrackSize(width, height, 0)
            }
        }
    }

    @Test
    fun unsupportedRotationFailsRatherThanReportingAssumedOrientation() {
        assertThrows(IllegalArgumentException::class.java) {
            inspectionTrackSize(1920, 1080, 45)
        }
    }

    @Test
    fun reportedTrackDimensionsAreNotDownsampledPreviewSize() {
        assertEquals(PreviewSize(4320, 7680), inspectionTrackSize(7680, 4320, 90))
    }
}
