package com.w3artists.pacelens

/** Cooperative monotonic budget for one selected preview, not an interruptible decoder. */
internal class PreviewDecodeDeadline(private val elapsedRealtimeMs: () -> Long) {
    private val startedAt = elapsedRealtimeMs()

    fun checkActive() {
        check(elapsedRealtimeMs() - startedAt < TIMEOUT_MS) { "Frame decode timed out." }
    }

    private companion object {
        const val TIMEOUT_MS = 12_000L
    }
}
