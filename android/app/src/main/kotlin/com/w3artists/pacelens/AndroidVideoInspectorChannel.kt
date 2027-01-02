package com.w3artists.pacelens

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Main-thread admission, shared across engine detach/recreation. */
internal class VideoInspectionAdmission(private val fence: NativeVideoReadFence) {
    private var active = false

    fun begin(): Boolean {
        if (active || !fence.beginRead()) return false
        active = true
        return true
    }

    fun finish() {
        check(active)
        active = false
        fence.endRead()
    }
}

internal class AndroidVideoInspectorChannel(messenger: BinaryMessenger,
    private val inspect: (String) -> Map<String, Any?>) {
    private val channel = MethodChannel(messenger, "pacelens/video_inspector")
    private val main = Handler(Looper.getMainLooper())
    private var closed = false

    init {
        channel.setMethodCallHandler(::handle)
    }

    private companion object {
        val admission = VideoInspectionAdmission(NativeVideoReads.fence)
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "inspectVideo") return result.notImplemented()
        val uri = call.argument<String>("uri")
        if (uri == null) return result.error("MISSING_URI", "Video URI is required.", null)
        if (!admission.begin()) return result.error("VIDEO_BUSY", "A video inspection or cleanup is active.", null)
        launch(uri, result)
    }

    private fun launch(uri: String, result: MethodChannel.Result) {
        try {
            Thread({ respond(uri, result) }, "pacelens-video-inspection").start()
        } catch (error: Exception) {
            admission.finish()
            result.error("VIDEO_INSPECTION_FAILED", "Could not start inspection worker.", null)
        }
    }

    private fun respond(uri: String, result: MethodChannel.Result) {
        val response = runCatching { inspect(uri) }
        main.post {
            admission.finish()
            if (!closed) response.fold(result::success) {
                result.error("VIDEO_INSPECTION_FAILED", it.message, null)
            }
        }
    }
}
