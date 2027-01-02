package com.w3artists.pacelens

import org.junit.Assert.assertThrows
import org.junit.Test

class CompressedVideoSampleTest {
    @Test
    fun invalidTimestampIsNotEndOfStream() {
        assertThrows(IllegalArgumentException::class.java) {
            CompressedVideoSample(-1, 0, 1).requireComplete()
        }
    }

    @Test
    fun knownByteCountMustFitCapacityAndMatchRead() {
        val sample = CompressedVideoSample(0, 0, 8)
        sample.requireComplete(8)
        sample.requireReadSize(8, 8)
        assertThrows(IllegalArgumentException::class.java) { sample.requireComplete(7) }
        assertThrows(IllegalArgumentException::class.java) { sample.requireReadSize(7, 8) }
        assertThrows(IllegalArgumentException::class.java) { sample.requireReadSize(9, 9) }
    }

    @Test
    fun unavailableSizeStillRequiresPositiveBoundedActualRead() {
        val sample = CompressedVideoSample(0, 0)
        sample.requireComplete(8)
        sample.requireReadSize(8, 8)
        for (size in listOf(-1, 0, 9)) {
            assertThrows(IllegalArgumentException::class.java) { sample.requireReadSize(size, 8) }
        }
    }
}
