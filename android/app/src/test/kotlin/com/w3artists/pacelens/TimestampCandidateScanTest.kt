package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class TimestampCandidateScanTest {
    private var now = 50_000L
    private val deadline = InspectionDeadline { now }

    @Test
    fun sortsCompleteCandidatesAndStopsOnFinalAdvance() {
        val samples = listOf(30L, 10L, 20L)
        var index = 0
        val times = collectTimestampCandidates(40L, deadline,
            { CompressedVideoSample(samples[index], 0) }, { ++index < samples.size })
        assertEquals(listOf(10L, 20L, 30L), times)
        assertEquals(samples.size, index)
    }

    @Test
    fun rejectsReadThatExhaustsTotalBudgetAfterSetup() {
        now += 7_000L
        assertThrows(IllegalStateException::class.java) {
            collectTimestampCandidates(40L, deadline, {
                now += 5_000L
                CompressedVideoSample(10L, 0)
            }, { throw AssertionError("Must not advance after expiry") })
        }
    }

    @Test
    fun rejectsLateFinalAdvanceInsteadOfReturningPartialIndex() {
        assertThrows(IllegalStateException::class.java) {
            collectTimestampCandidates(40L, deadline, { CompressedVideoSample(10L, 0) }, {
                now += 8_000L
                false
            })
        }
    }

    @Test
    fun rejectsLateEndOfStreamRead() {
        var reads = 0
        assertThrows(IllegalStateException::class.java) {
            collectTimestampCandidates(40L, deadline, {
                if (reads++ == 0) CompressedVideoSample(10L, 0)
                else {
                    now += 8_000L
                    null
                }
            }, { true })
        }
    }
}
