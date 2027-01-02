package com.w3artists.pacelens

/** Cooperative worker budget, including setup and cleanup; never interrupts native calls. */
internal class InspectionDeadline(private val nowMs: () -> Long) {
    private val startedAt = nowMs()

    fun checkActive() = checkTotal(nowMs())

    fun startSampleScan(): () -> Unit {
        val scanStartedAt = nowMs()
        checkTotal(scanStartedAt)
        return {
            val now = nowMs()
            checkTotal(now)
            check(now - scanStartedAt < MAX_SCAN_MS) { "Video sample inspection timed out." }
        }
    }

    private fun checkTotal(now: Long) {
        check(now - startedAt < MAX_TOTAL_MS) { "Video inspection timed out." }
    }

    companion object {
        const val MAX_TOTAL_MS = 12_000L
        const val MAX_SCAN_MS = 8_000L
    }
}
