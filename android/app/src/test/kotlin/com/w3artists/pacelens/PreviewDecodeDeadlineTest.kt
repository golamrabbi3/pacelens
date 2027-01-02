package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Test

class PreviewDecodeDeadlineTest {
    private var now = 50_000L
    private val deadline = PreviewDecodeDeadline { now }

    @Test
    fun acceptsTimeStrictlyBeforeBudget() {
        now += 11_999L
        deadline.checkActive()
    }

    @Test
    fun rejectsAtBudgetBoundary() {
        now += 12_000L
        assertExpired()
    }

    @Test
    fun checkpointsDoNotResetBudget() {
        repeat(3) {
            now += 3_000L
            deadline.checkActive()
        }
        now += 3_001L
        assertExpired()
    }

    @Test
    fun newRequestHasIndependentBudget() {
        now += 12_001L
        assertExpired()
        val next = PreviewDecodeDeadline { now }
        next.checkActive()
    }

    private fun assertExpired() {
        try {
            deadline.checkActive()
            fail("Expired preview deadline was accepted")
        } catch (error: IllegalStateException) {
            assertEquals("Frame decode timed out.", error.message)
        }
    }
}
