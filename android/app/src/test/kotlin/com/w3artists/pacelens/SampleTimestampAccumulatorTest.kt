package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Test

class SampleTimestampAccumulatorTest {
    @Test
    fun sortsNonMonotonicPresentationTimes() {
        val timestamps = SampleTimestampAccumulator(50_000L)
        listOf(0L, 32_000L, 8_000L, 24_000L).forEach(timestamps::add)
        assertEquals(listOf(0L, 8_000L, 24_000L, 32_000L), timestamps.finish())
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsDuplicateTimestamp() {
        val timestamps = SampleTimestampAccumulator(50L)
        timestamps.add(1L)
        timestamps.add(1L)
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsOutsideDuration() {
        SampleTimestampAccumulator(50L).add(50L)
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsNegativeTimestamp() {
        SampleTimestampAccumulator(50L).add(-1L)
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsEmptyIndex() {
        SampleTimestampAccumulator(50L).finish()
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsOversizedIndex() {
        val timestamps = SampleTimestampAccumulator(20_000L)
        repeat(SampleTimestampAccumulator.MAX_SAMPLES + 1) { timestamps.add(it.toLong()) }
    }
}
