package com.w3artists.pacelens

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.net.Uri
import android.util.Log
import java.io.File
import android.content.Context
import android.hardware.camera2.CameraManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.Surface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Main-thread channel state, one recording or one unclaimed terminal result. */
internal class NativeRecordingChannel(
    private val activity: Activity, messenger: BinaryMessenger
) : EventChannel.StreamHandler {
    private val methods = MethodChannel(messenger, "pacelens/high_speed_camera")
    private val events = EventChannel(messenger, "pacelens/high_speed_camera/status")
    private val main = Handler(Looper.getMainLooper())
    private val context = activity.applicationContext
    private var foreground = false
    private var closed = false
    private var selected: NativeRecordingProfile? = null
    private var active: Attempt? = null
    // The process capture lease stays held through pending/collected clip ownership.
    private var unretainedAttempt: Attempt? = null
    private var pending: Result<NativeCaptureDelivery>? = null
    private var permissionReply: MethodChannel.Result? = null
    private val clip = NativeUnretainedClip()
    private val retainedOwner = Any()
    private var disposeReply: MethodChannel.Result? = null
    private var sink: EventChannel.EventSink? = null
    private var status = mapOf("kind" to "idle", "message" to "Native capability channel ready.")

    private class Attempt(val profile: NativeRecordingProfile, var start: MethodChannel.Result?) {
        var stop: MethodChannel.Result? = null
        var started = false
        var cancelled = false
        // Accessed only on the worker Looper.
        var engine: NativeCameraRecordingSession? = null
    }

    init {
        methods.setMethodCallHandler { call, result -> handle(call, result) }
        events.setStreamHandler(this)
    }

    fun setForeground(value: Boolean) {
        foreground = value
        if (!value) cancel()
    }

    fun close() {
        closed = true
        disposeReply = null
        setForeground(false)
        cancelPermission()
        discardCollected()
        releaseOwnedRetained()
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        sink = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        events?.success(status)
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getSupportedProfiles" -> queryProfiles(result)
            "requestRecordingPermission" -> requestPermission(result)
            "discardRecording" -> discardRecording(call.arguments, result)
            "retainRecordingForPreview" -> retainRecording(call.arguments, result)
            "releasePreviewRecording" -> releasePreviewRecording(call.arguments, result)
            "initialize" -> select(call.arguments, result)
            "startRecording" -> start(result)
            "stopRecording" -> stop(result)
            "dispose" -> dispose(result)
            else -> result.notImplemented()
        }
    }

    private fun requestPermission(reply: MethodChannel.Result) {
        if (rejectBlocked(reply)) return
        if (!canSelect()) {
            reply.error("CAMERA_BUSY", "Camera inactive or busy.", null)
            return
        }
        if (hasCameraPermission()) {
            reply.success(true)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            reply.success(false)
            return
        }
        permissionReply = reply
        requestCameraPermission()
    }

    private fun requestCameraPermission() {
        try {
            activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), PERMISSION_REQUEST)
        } catch (error: Exception) {
            cancelPermission()
        }
    }

    fun onRequestPermissionsResult(requestCode: Int) {
        if (requestCode != PERMISSION_REQUEST) return
        val reply = permissionReply
        permissionReply = null
        reply?.success(hasCameraPermission())
    }

    private fun hasCameraPermission(): Boolean =
        context.checkCallingOrSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED

    private fun cancelPermission() {
        val reply = permissionReply
        permissionReply = null
        reply?.error("CAPTURE_CANCELLED", "Camera permission request cancelled.", null)
    }

    /** Main-thread, exact currently collected owner only; caller must admit a fenced read. */
    fun exportCandidate(arguments: Any?): File? {
        if (!foreground || closed || disposeReply != null) return null
        val file = clip.previewCandidate ?: return null
        return file.takeIf { Uri.fromFile(it).toString() == arguments }
    }

    private fun retainRecording(arguments: Any?, reply: MethodChannel.Result) {
        val file = clip.previewCandidate
        if (file == null || Uri.fromFile(file).toString() != arguments ||
            !NativeCaptureWorker.retained.retain(file, retainedOwner)) {
            reply.success(false)
            return
        }
        clip.transfer(file)
        releaseUnretainedLease()
        reply.success(true)
    }

    private fun releasePreviewRecording(arguments: Any?, reply: MethodChannel.Result) {
        val retained = NativeCaptureWorker.retained
        val file = retained.fileFor(retainedOwner)
        if (file == null) {
            reply.success(retained.file == null)
            return
        }
        if (Uri.fromFile(file).toString() != arguments) {
            reply.success(false)
            return
        }
        deleteRetained(file, reply)
    }

    private fun releaseOwnedRetained() {
        val file = NativeCaptureWorker.retained.detach(retainedOwner) ?: return
        deleteRetained(file, null)
    }

    private fun deleteRetained(file: File, reply: MethodChannel.Result?) {
        val retained = NativeCaptureWorker.retained
        if (!retained.beginDeletion(file, retainedOwner)) {
            reply?.success(false)
            return
        }
        val admitted = NativeCaptureWorker.deleteFenced(file) { deleted, canRetry ->
            completeRetainedDeletion(file, deleted, canRetry, reply)
        }
        if (!admitted) completeRetainedDeletion(file, false, false, reply)
    }

    private fun completeRetainedDeletion(
        file: File, deleted: Boolean, canRetry: Boolean, reply: MethodChannel.Result?
    ): Boolean {
        val outcome = NativeCaptureWorker.retained.completeDeletion(file, deleted, canRetry)
        if (outcome == RetainedDeletion.RETRY) return true
        if (outcome == RetainedDeletion.STALE) return false
        if (!closed) reply?.success(deleted)
        if (!deleted) Log.w("PaceLensCapture", "Retained clip cleanup failed.")
        return false
    }

    private fun discardRecording(arguments: Any?, reply: MethodChannel.Result) {
        val file = clip.file
        if (file == null || Uri.fromFile(file).toString() != arguments || clip.deleting != null) {
            reply.success(false)
            return
        }
        deleteCollected(reply)
    }

    private fun discardCollected() {
        clip.quarantine()
        deleteCollected(null)
    }

    private fun deleteCollected(reply: MethodChannel.Result?) {
        val file = clip.beginDeletion() ?: return
        val admitted = NativeCaptureWorker.deleteFenced(file) { deleted, _ ->
            completeDeletion(file, deleted, reply)
            false
        }
        if (!admitted) completeDeletion(file, false, reply)
    }

    private fun completeDeletion(file: File, deleted: Boolean, reply: MethodChannel.Result?) {
        if (clip.deleting !== file) return
        clip.completeDeletion(file, deleted)
        if (deleted || closed) releaseUnretainedLease(quarantine = !deleted)
        if (!closed) reply?.success(deleted)
        if (!deleted) Log.w("PaceLensCapture", "Collected clip cleanup failed.")
        finishDisposeIfReady()
    }

    private fun releaseUnretainedLease(quarantine: Boolean = false) {
        val owner = unretainedAttempt ?: return
        unretainedAttempt = null
        if (quarantine) NativeCaptureWorker.quarantine(owner)
        else NativeCaptureWorker.release(owner)
    }

    private fun dispose(reply: MethodChannel.Result) {
        if (disposeReply != null) return reply.error("CAMERA_BUSY", "Cleanup already pending.", null)
        disposeReply = reply
        cancelPermission()
        cancel()
        discardCollected()
        finishDisposeIfReady()
    }

    private fun finishDisposeIfReady() {
        val reply = disposeReply ?: return
        if (active != null || clip.deleting != null) return
        disposeReply = null
        if (rejectBlocked(reply)) return
        if (clip.file != null) reply.error("CLEANUP_FAILED", "Local clip cleanup failed.", null)
        else reply.success(null)
    }

    private fun rejectBlocked(reply: MethodChannel.Result): Boolean {
        if (!NativeCaptureWorker.requiresRestart) return false
        reply.error("CLEANUP_UNCONFIRMED", "Native capture cleanup unconfirmed. Restart the app.", null)
        return true
    }

    private fun queryProfiles(result: MethodChannel.Result) {
        try {
            val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            result.success(CameraProfileDiscovery(manager).profiles())
        } catch (error: Exception) {
            result.error("CAMERA_QUERY_FAILED", "Could not query camera capabilities.", null)
        }
    }

    private fun select(arguments: Any?, result: MethodChannel.Result) {
        if (rejectBlocked(result)) return
        if (!canSelect()) {
            result.error("CAMERA_BUSY", "Camera inactive or previous recording not collected.", null)
            return
        }
        selected = null
        try {
            selected = NativeRecordingSelection.parse(arguments)
            emit("ready", "Profile selected; device recording support is not verified.")
            result.success(null)
        } catch (error: Exception) {
            result.error("INVALID_PROFILE", "Select an exact fixed-rate camera profile.", null)
        }
    }

    private fun canSelect(): Boolean = foreground && !closed && active == null &&
        pending == null && clip.file == null && clip.deleting == null &&
        permissionReply == null && disposeReply == null &&
        !NativeCaptureWorker.retained.blocksCapture

    private fun start(result: MethodChannel.Result) {
        if (rejectBlocked(result)) return
        val profile = selected
        if (!canSelect() || profile == null) {
            result.error("CAMERA_NOT_READY", "Select a profile and collect any prior recording.", null)
            return
        }
        val attempt = Attempt(profile, result)
        if (!NativeCaptureWorker.acquire(attempt)) {
            result.error("CAMERA_BUSY", "Another native camera attempt is closing.", null)
            return
        }
        launch(attempt)
    }

    private fun launch(attempt: Attempt) {
        active = attempt
        emit("initializing", "Preparing local capture.")
        try {
            val rotation = checkNotNull(displayDegrees())
            NativeCaptureWorker.prepareScratch(context) { result ->
                afterScratchRecovery(attempt, rotation, result)
            }
        } catch (error: Exception) {
            terminal(attempt, Result.failure(error))
        }
    }

    private fun afterScratchRecovery(attempt: Attempt, rotation: Int, result: Result<Unit>) {
        if (active !== attempt) return
        val failure = result.exceptionOrNull()
        if (failure != null || attempt.cancelled || closed || !foreground) {
            terminal(attempt, Result.failure(failure ?: IllegalStateException("Capture cancelled.")))
            return
        }
        openCamera(attempt, rotation)
    }

    private fun openCamera(attempt: Attempt, rotation: Int) {
        emit("initializing", "Opening native camera.")
        try {
            check(NativeCaptureWorker.handler.post { begin(attempt, rotation) })
        } catch (error: Exception) {
            terminal(attempt, Result.failure(error))
        }
    }

    private fun begin(attempt: Attempt, displayDegrees: Int) {
        try {
            val config = NativeCaptureConfiguration.resolve(context, attempt.profile, displayDegrees)
            val worker = NativeCaptureWorker.handler
            val engine = NativeCameraRecordingSession(
                context, worker, attempt.profile, config.orientation,
                { main.post { started(attempt) } },
                { value -> postTerminal(attempt, config, value) }
            )
            attempt.engine = engine
            engine.begin()
        } catch (error: Exception) {
            main.post { terminal(attempt, Result.failure(error)) }
        }
    }

    private fun postTerminal(attempt: Attempt, config: NativeCaptureConfiguration, value: Result<NativeCaptureResult>) {
        attempt.engine = null
        val delivery = value.map { NativeCaptureDelivery(it, attempt.profile, config) }
        main.post { terminal(attempt, delivery) }
    }

    private fun started(attempt: Attempt) {
        if (active !== attempt || attempt.cancelled) return
        attempt.started = true
        val reply = attempt.start
        attempt.start = null
        emit("recording", "Recording request submitted; actual timing remains unverified.")
        reply?.success(null)
    }

    private fun stop(result: MethodChannel.Result) {
        val ready = pending
        if (ready != null) {
            pending = null
            deliver(ready, result)
            return
        }
        val attempt = active
        if (attempt == null || !attempt.started || attempt.cancelled || attempt.stop != null) {
            result.error("NO_RECORDING", "No collectable native recording.", null)
            return
        }
        attempt.stop = result
        NativeCaptureWorker.handler.post { attempt.engine?.stop() }
    }

    private fun terminal(attempt: Attempt, value: Result<NativeCaptureDelivery>) {
        if (active !== attempt) return
        settleCaptureLease(attempt, value)
        active = null
        if (attempt.cancelled || closed || !foreground) {
            discard(value)
            finishDisposeIfReady()
            return
        }
        finishAttempt(attempt, value)
    }

    private fun settleCaptureLease(attempt: Attempt, value: Result<NativeCaptureDelivery>) {
        when {
            value.isSuccess -> unretainedAttempt = attempt
            value.exceptionOrNull() is NativeCaptureCleanupUnconfirmed ->
                NativeCaptureWorker.quarantine(attempt)
            else -> NativeCaptureWorker.release(attempt)
        }
    }

    private fun finishAttempt(attempt: Attempt, value: Result<NativeCaptureDelivery>) {
        if (!attempt.started) {
            failStart(attempt)
            discard(value)
            emit("error", "Native camera could not start.")
            return
        }
        val reply = attempt.stop
        attempt.stop = null
        if (reply == null) pending = value else deliver(value, reply)
        emitTerminal(value)
    }

    private fun emitTerminal(value: Result<NativeCaptureDelivery>) {
        if (value.isSuccess) emit("ready", "Recording finalized; timing is unverified.")
        else emit("error", "Native recording failed or timed out.")
    }

    private fun failStart(attempt: Attempt) {
        val reply = attempt.start
        attempt.start = null
        reply?.error("CAPTURE_START_FAILED", "Native recording could not start.", null)
    }

    private fun deliver(value: Result<NativeCaptureDelivery>, reply: MethodChannel.Result) {
        val delivery = value.getOrNull()
        if (delivery == null) {
            reply.error("CAPTURE_FAILED", "Native recording failed or timed out.", null)
        } else {
            clip.collect(delivery.result.recording.file)
            reply.success(delivery.toMap())
        }
    }

    private fun cancel() {
        selected = null
        pending?.let(::discard)
        pending = null
        active?.let(::cancelAttempt)
        emit("idle", "Native recording selection cleared.")
    }

    private fun cancelAttempt(attempt: Attempt) {
        if (attempt.cancelled) return
        attempt.cancelled = true
        val start = attempt.start
        val stop = attempt.stop
        attempt.start = null
        attempt.stop = null
        start?.error("CAPTURE_CANCELLED", "Native recording cancelled.", null)
        stop?.error("CAPTURE_CANCELLED", "Native recording cancelled.", null)
        NativeCaptureWorker.handler.post { attempt.engine?.abort() }
    }

    private fun discard(value: Result<NativeCaptureDelivery>) {
        val file = value.getOrNull()?.result?.recording?.file ?: return
        clip.collect(file)
        discardCollected()
    }

    private fun emit(kind: String, message: String) {
        status = mapOf("kind" to kind, "message" to message)
        if (!closed) sink?.success(status)
    }

    private companion object {
        const val PERMISSION_REQUEST = 8621
    }

    @Suppress("DEPRECATION")
    private fun displayDegrees(): Int? = when (activity.windowManager.defaultDisplay.rotation) {
        Surface.ROTATION_0 -> 0
        Surface.ROTATION_90 -> 90
        Surface.ROTATION_180 -> 180
        Surface.ROTATION_270 -> 270
        else -> null
    }
}
