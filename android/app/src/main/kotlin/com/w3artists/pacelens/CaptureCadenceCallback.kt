package com.w3artists.pacelens

import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CaptureFailure
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import android.view.Surface

internal enum class CaptureSequenceEnd { COMPLETED, ABORTED, FRAME_MISMATCH }

/** Supply only to the recording request sequence of a single camera session.
 *  Result metadata is not proof of encoded frames or physical exposure accuracy.
 */
internal class CaptureCadenceCallback(
    private val onSequenceEnded: (Int, CaptureSequenceEnd) -> Unit = { _, _ -> }
) : CameraCaptureSession.CaptureCallback() {
    private val cadence = CaptureCadenceAccumulator()

    override fun onCaptureCompleted(
        session: CameraCaptureSession, request: CaptureRequest, result: TotalCaptureResult
    ) {
        cadence.observe(result.frameNumber, result.get(CaptureResult.SENSOR_TIMESTAMP))
    }

    override fun onCaptureFailed(
        session: CameraCaptureSession, request: CaptureRequest, failure: CaptureFailure
    ) {
        cadence.captureFailed(failure.frameNumber)
    }

    override fun onCaptureBufferLost(
        session: CameraCaptureSession, request: CaptureRequest, target: Surface, frameNumber: Long
    ) {
        cadence.bufferLost()
    }

    override fun onCaptureSequenceAborted(session: CameraCaptureSession, sequenceId: Int) {
        cadence.sequenceAborted()
        onSequenceEnded(sequenceId, CaptureSequenceEnd.ABORTED)
    }

    override fun onCaptureSequenceCompleted(
        session: CameraCaptureSession, sequenceId: Int, frameNumber: Long
    ) {
        val outcome = if (cadence.matchesTerminalFrame(frameNumber)) {
            CaptureSequenceEnd.COMPLETED
        } else {
            CaptureSequenceEnd.FRAME_MISMATCH
        }
        onSequenceEnded(sequenceId, outcome)
    }

    fun snapshot(): CaptureCadenceSummary = cadence.snapshot()
}
