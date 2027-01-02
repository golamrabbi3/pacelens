package com.w3artists.pacelens

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.os.Handler
import android.os.Looper

internal data class NativeCaptureResult(
    val recording: FinalizedNativeRecording,
    val cadence: CaptureCadenceSummary
)

/**
 * One-shot recording engine. Caller owns the background Handler/Looper and must
 * keep it alive for late Camera2 callbacks, including after a failed open timeout.
 * Call begin/stop/abort only on that Looper. No Flutter channel or UI yet.
 */
internal class NativeCameraRecordingSession(
    context: Context,
    private val handler: Handler,
    private val profile: NativeRecordingProfile,
    private val orientationDegrees: Int,
    private val onStarted: () -> Unit,
    private val onTerminal: (Result<NativeCaptureResult>) -> Unit
) {
    private val context = context.applicationContext
    private val lifecycle = NativeCaptureLifecycle()
    private val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
    private var output: NativeRecordingOutput? = null
    private var camera: CameraDevice? = null
    private var session: CameraCaptureSession? = null
    private var openingPending = false
    private var requestSequence: Int? = null
    private var failure: Exception? = null
    private val cadence = CaptureCadenceCallback(::sequenceEnded)
    private val timeout = Runnable { abort(IllegalStateException("Camera operation timed out.")) }
    private val closeTimeout = Runnable { closeTimedOut() }
    private val recordingLimit = Runnable { stop() }

    @SuppressLint("MissingPermission")
    fun begin() {
        checkOwner()
        check(lifecycle.begin())
        try {
            require(context.checkCallingOrSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED)
            output = NativeRecordingOutput.prepare(context, manager, profile, orientationDegrees, ::recorderFault)
            arm(timeout, OPEN_TIMEOUT_MS)
            openingPending = true
            manager.openCamera(profile.cameraId, deviceCallback, handler)
        } catch (error: Exception) {
            openingPending = false
            abort(error)
        }
    }

    fun stop() {
        checkOwner()
        if (!lifecycle.stop()) return
        handler.removeCallbacks(recordingLimit)
        try {
            checkNotNull(session).stopRepeating()
            arm(timeout, DRAIN_TIMEOUT_MS)
        } catch (error: Exception) {
            abort(error)
        }
    }

    fun abort(error: Exception = IllegalStateException("Recording cancelled.")) {
        checkOwner()
        if (lifecycle.phase == NativeCaptureLifecycle.Phase.DONE) return
        if (failure == null) failure = error
        if (lifecycle.abort()) closeCamera()
    }

    private val deviceCallback = object : CameraDevice.StateCallback() {
        override fun onOpened(device: CameraDevice) = cameraOpened(device)

        override fun onDisconnected(device: CameraDevice) =
            cameraFailed(device, "Camera disconnected.")

        override fun onError(device: CameraDevice, error: Int) =
            cameraFailed(device, "Camera error code $error.")

        override fun onClosed(device: CameraDevice) {
            if (camera !== device) return
            camera = null
            session = null
            if (lifecycle.phase != NativeCaptureLifecycle.Phase.CLOSING) {
                abort(IllegalStateException("Camera closed unexpectedly."))
            } else {
                finishClosing()
            }
        }
    }

    private fun cameraOpened(device: CameraDevice) {
        openingPending = false
        if (!lifecycle.opened()) {
            closeLateDevice(device)
            return
        }
        camera = device
        try {
            NativeCaptureRequests.configure(device, checkNotNull(output).surface, profile, sessionCallback, handler)
        } catch (error: Exception) {
            abort(error)
        }
    }

    private fun closeLateDevice(device: CameraDevice) {
        if (lifecycle.phase == NativeCaptureLifecycle.Phase.CLOSING) camera = device
        device.close()
    }

    private fun cameraFailed(device: CameraDevice, message: String) {
        openingPending = false
        if (lifecycle.phase == NativeCaptureLifecycle.Phase.DONE) {
            device.close()
            return
        }
        camera = device
        val alreadyClosing = lifecycle.phase == NativeCaptureLifecycle.Phase.CLOSING
        abort(IllegalStateException(message))
        if (alreadyClosing) device.close()
    }

    private val sessionCallback = object : CameraCaptureSession.StateCallback() {
        override fun onConfigured(configured: CameraCaptureSession) = sessionConfigured(configured)

        override fun onConfigureFailed(failed: CameraCaptureSession) {
            failed.close()
            abort(IllegalStateException("Recording session configuration failed."))
        }
    }

    private fun sessionConfigured(configured: CameraCaptureSession) {
        if (lifecycle.phase != NativeCaptureLifecycle.Phase.CONFIGURING) {
            configured.close()
            return
        }
        session = configured
        try {
            startRequests(configured)
            onStarted()
        } catch (error: Exception) {
            abort(error)
        }
    }

    private fun startRequests(configured: CameraCaptureSession) {
        val recorder = checkNotNull(output)
        val surface = recorder.surface
        recorder.start()
        val sequenceId = NativeCaptureRequests.repeat(
            checkNotNull(camera), configured, surface, profile, cadence, handler
        )
        cadence.bindSequence(sequenceId)
        requestSequence = sequenceId
        check(lifecycle.started())
        handler.removeCallbacks(timeout)
        arm(recordingLimit, RECORDING_LIMIT_MS)
    }

    private fun sequenceEnded(sequenceId: Int, outcome: CaptureSequenceEnd) {
        if (sequenceId != requestSequence) return
        if (outcome == CaptureSequenceEnd.FRAME_MISMATCH) {
            abort(IllegalStateException("Recording sequence terminal frame did not match observed callbacks."))
            return
        }
        if (outcome == CaptureSequenceEnd.COMPLETED && lifecycle.drained()) {
            closeCamera()
        } else {
            abort(IllegalStateException("Recording request sequence ended without a requested drain."))
        }
    }

    private fun recorderFault() = abort(IllegalStateException("Recorder fault or limit reached."))

    private fun closeCamera() {
        handler.removeCallbacks(timeout)
        handler.removeCallbacks(recordingLimit)
        if (camera == null && !openingPending) {
            finishClosing()
            return
        }
        arm(closeTimeout, CLOSE_TIMEOUT_MS)
        closeHandles()
    }

    private fun closeHandles() {
        try {
            try {
                session?.close()
            } finally {
                camera?.close()
            }
        } catch (error: Exception) {
            abort(error)
        }
    }

    private fun closeTimedOut() {
        failure = NativeCaptureCleanupUnconfirmed(failure)
        abort(checkNotNull(failure))
        finishClosing()
    }

    private fun finishClosing() {
        if (!lifecycle.complete()) return
        handler.removeCallbacks(closeTimeout)
        val recorder = output
        output = null
        onTerminal(finalizeResult(recorder))
    }

    private fun finalizeResult(recorder: NativeRecordingOutput?): Result<NativeCaptureResult> {
        if (!lifecycle.publish || failure != null || recorder == null) {
            return failedResult(recorder, failure ?: IllegalStateException("Recording was not finalized."))
        }
        return try {
            Result.success(NativeCaptureResult(recorder.finish(), cadence.snapshot()))
        } catch (error: Exception) {
            failedResult(recorder, error)
        }
    }

    private fun failedResult(recorder: NativeRecordingOutput?, cause: Exception): Result<NativeCaptureResult> {
        return try {
            recorder?.close()
            Result.failure(cause)
        } catch (cleanup: Exception) {
            Result.failure(NativeCaptureCleanupUnconfirmed(cleanup))
        }
    }

    private fun checkOwner() {
        check(Looper.myLooper() == handler.looper && handler.looper != Looper.getMainLooper())
    }

    private fun arm(task: Runnable, millis: Long) {
        handler.removeCallbacks(task)
        check(handler.postDelayed(task, millis))
    }

    private companion object {
        const val OPEN_TIMEOUT_MS = 10_000L
        const val DRAIN_TIMEOUT_MS = 3_000L
        const val CLOSE_TIMEOUT_MS = 5_000L
        const val RECORDING_LIMIT_MS = 15_000L
    }
}
