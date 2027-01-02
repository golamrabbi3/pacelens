package com.w3artists.pacelens

import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CaptureFailure
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import android.view.Surface

/** Supply only to the recording request sequence of a single camera session.
 *  Result metadata is not proof of encoded frames or physical exposure accuracy.
 */
internal class CaptureCadenceCallback(
    private val onSequenceEnded: (Int, CaptureSequenceEnd) -> Unit = { _, _ -> }
) : CameraCaptureSession.CaptureCallback() {
    private val cadence = CaptureCadenceSequence()

    fun bindSequence(sequenceId: Int) = cadence.bind(sequenceId)

    override fun onCaptureCompleted(
        session: CameraCaptureSession, request: CaptureRequest, result: TotalCaptureResult
    ) {
        cadence.observe(result.sequenceId, result.frameNumber, result.get(CaptureResult.SENSOR_TIMESTAMP))
    }

    override fun onCaptureFailed(
        session: CameraCaptureSession, request: CaptureRequest, failure: CaptureFailure
    ) {
        cadence.captureFailed(failure.sequenceId, failure.frameNumber)
    }

    override fun onCaptureBufferLost(
        session: CameraCaptureSession, request: CaptureRequest, target: Surface, frameNumber: Long
    ) {
        cadence.bufferLost()
    }

    override fun onCaptureSequenceAborted(session: CameraCaptureSession, sequenceId: Int) {
        val outcome = cadence.sequenceAborted(sequenceId) ?: return
        onSequenceEnded(sequenceId, outcome)
    }

    override fun onCaptureSequenceCompleted(
        session: CameraCaptureSession, sequenceId: Int, frameNumber: Long
    ) {
        val outcome = cadence.sequenceCompleted(sequenceId, frameNumber) ?: return
        onSequenceEnded(sequenceId, outcome)
    }

    fun snapshot(): CaptureCadenceSummary = cadence.snapshot()
}
