package com.w3artists.pacelens

import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraConstrainedHighSpeedCaptureSession
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CaptureRequest
import android.os.Build
import android.os.Handler
import android.util.Range
import android.view.Surface

/** Single encoder surface; no preview stream or implicit variable-rate fallback. */
internal object NativeCaptureRequests {
    @Suppress("DEPRECATION")
    fun configure(
        camera: CameraDevice, surface: Surface, profile: NativeRecordingProfile,
        callback: CameraCaptureSession.StateCallback, handler: Handler
    ) {
        val outputs = listOf(surface)
        if (profile.constrained) {
            require(Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
            camera.createConstrainedHighSpeedCaptureSession(outputs, callback, handler)
        } else {
            camera.createCaptureSession(outputs, callback, handler)
        }
    }

    fun repeat(
        camera: CameraDevice, session: CameraCaptureSession, surface: Surface,
        profile: NativeRecordingProfile, callback: CaptureCadenceCallback, handler: Handler
    ): Int {
        val request = camera.createCaptureRequest(CameraDevice.TEMPLATE_RECORD).apply {
            addTarget(surface)
            set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, Range(profile.fps, profile.fps))
        }.build()
        if (!profile.constrained) return session.setRepeatingRequest(request, callback, handler)
        require(Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
        val highSpeed = session as CameraConstrainedHighSpeedCaptureSession
        return highSpeed.setRepeatingBurst(highSpeed.createHighSpeedRequestList(request), callback, handler)
    }
}
