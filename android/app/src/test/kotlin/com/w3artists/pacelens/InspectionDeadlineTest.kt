package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class InspectionDeadlineTest {
    private var now = 50_000L
    private val deadline = InspectionDeadline { now }

    @Test
    fun totalBudgetRejectsExactBoundaryAfterSetup() {
        now += 11_999L
        deadline.checkActive()
        now++
        assertExpired("Video inspection timed out.", deadline::checkActive)
    }

    @Test
    fun expensiveSetupReducesAvailableSampleTime() {
        now += 7_000L
        val checkSample = deadline.startSampleScan()
        now += 4_999L
        checkSample()
        now++
        assertExpired("Video inspection timed out.", checkSample)
    }

    @Test
    fun sampleCapStillAppliesWithinTotalBudget() {
        now += 1000L
        val checkSample = deadline.startSampleScan()
        now += 7_999L
        checkSample()
        now++
        assertExpired("Video sample inspection timed out.", checkSample)
        deadline.checkActive()
    }

    @Test
    fun successfulScanDoesNotResetBudgetForCleanup() {
        val checkSample = deadline.startSampleScan()
        now += 7_000L
        checkSample()
        now += 5_000L
        assertExpired("Video inspection timed out.", deadline::checkActive)
    }

    @Test
    fun expiredSetupCannotStartScan() {
        now += InspectionDeadline.MAX_TOTAL_MS
        assertExpired("Video inspection timed out.") { deadline.startSampleScan() }
    }

    private fun assertExpired(message: String, action: () -> Unit) {
        val error = assertThrows(IllegalStateException::class.java) { action() }
        assertEquals(message, error.message)
    }
}
