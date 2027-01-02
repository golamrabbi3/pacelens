package com.w3artists.pacelens

internal enum class CaptureSequenceEnd { COMPLETED, ABORTED, FRAME_MISMATCH }

/** One recorder sequence, bound on the same Handler as its callbacks. */
internal class CaptureCadenceSequence {
    private val cadence = CaptureCadenceAccumulator()
    private var sequenceId: Int? = null

    fun bind(id: Int) {
        check(sequenceId == null)
        sequenceId = id
    }

    fun observe(id: Int, frameNumber: Long, timestampNs: Long?) {
        if (id == sequenceId) cadence.observe(frameNumber, timestampNs)
    }

    fun captureFailed(id: Int, frameNumber: Long) {
        if (id == sequenceId) cadence.captureFailed(frameNumber)
    }

    // Camera2 buffer-loss callbacks carry no sequence ID. Suppress continuity conservatively.
    fun bufferLost() = cadence.bufferLost()

    fun sequenceAborted(id: Int): CaptureSequenceEnd? {
        if (id != sequenceId) return null
        cadence.sequenceAborted()
        return CaptureSequenceEnd.ABORTED
    }

    fun sequenceCompleted(id: Int, frameNumber: Long): CaptureSequenceEnd? {
        if (id != sequenceId) return null
        return if (cadence.matchesTerminalFrame(frameNumber)) {
            CaptureSequenceEnd.COMPLETED
        } else {
            CaptureSequenceEnd.FRAME_MISMATCH
        }
    }

    fun snapshot(): CaptureCadenceSummary = cadence.snapshot()
}
