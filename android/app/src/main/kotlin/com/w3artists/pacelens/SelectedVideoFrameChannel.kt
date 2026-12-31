package com.w3artists.pacelens

import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.URI
import java.util.concurrent.atomic.AtomicBoolean

internal class SelectedVideoFrameChannel(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "pacelens/video_preview")
    private val main = Handler(Looper.getMainLooper())
    private var closed = false

    init {
        channel.setMethodCallHandler(::handle)
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
    }

    private companion object {
        val busy = AtomicBoolean(false)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP_MR1)
            "frameAt", "timestampIndex" -> enqueue(call, result)
            else -> result.notImplemented()
        }
    }

    private fun enqueue(call: MethodCall, result: MethodChannel.Result) {
        if (!busy.compareAndSet(false, true)) {
            result.error("FRAME_BUSY", "A frame request is already active.", null)
            return
        }
        if (!NativeVideoReads.fence.beginRead()) {
            busy.set(false)
            result.error("FRAME_BUSY", "Native video cleanup is pending.", null)
            return
        }
        launch(call, result)
    }

    private fun launch(call: MethodCall, result: MethodChannel.Result) {
        try {
            Thread({ respond(call, result) }, "pacelens-video-preview").start()
        } catch (error: Exception) {
            finishRead()
            result.error("FRAME_PREVIEW_FAILED", "Could not start frame worker.", null)
        }
    }

    private fun respond(call: MethodCall, result: MethodChannel.Result) {
        try {
            val preview = response(call)
            complete { result.success(preview) }
        } catch (error: ExactFrameUnavailableException) {
            complete { result.error("FRAME_NOT_EXACT", error.message, null) }
        } catch (error: Throwable) {
            complete { result.error("FRAME_PREVIEW_FAILED", error.message, null) }
        }
    }

    private fun response(call: MethodCall): Map<String, Any> =
        when (call.method) {
            "timestampIndex" -> VideoTimestampScanner().scan(PreviewRequest.fileFrom(call.arguments))
            else -> AndroidSelectedFrameDecoder().decode(PreviewRequest.from(call.arguments))
        }

    private fun complete(action: () -> Unit) {
        main.post {
            finishRead()
            if (!closed) action()
        }
    }

    private fun finishRead() {
        busy.set(false)
        NativeVideoReads.fence.endRead()
    }
}

internal data class PreviewRequest(
    val file: File, val timestampUs: Long, val requiresExactTimestamp: Boolean = false
) {
    fun acceptsOutputTime(actualUs: Long): Boolean =
        if (requiresExactTimestamp) actualUs == timestampUs else actualUs >= timestampUs

    companion object {
        fun from(arguments: Any?): PreviewRequest {
            val args = arguments as? Map<*, *> ?: error("Missing frame request.")
            val time = integerTime(args["timestampUs"])
            require(time >= 0) { "A nonnegative timestamp is required." }
            val nativeTime = args["nativeTime"]
            validateNativeTime(nativeTime, time)
            return PreviewRequest(fileFrom(args), time, nativeTime != null)
        }

        private fun integerTime(value: Any?): Long = when (value) {
            is Int -> value.toLong()
            is Long -> value
            else -> error("A nonnegative integer timestamp is required.")
        }

        private fun validateNativeTime(raw: Any?, time: Long) {
            if (raw == null) return
            val pair = raw as? List<*> ?: error("Invalid native presentation time.")
            require(pair.size == 2 && integerTime(pair[0]) == time &&
                integerTime(pair[1]) == 1_000_000L) { "Invalid Android presentation time." }
        }

        fun fileFrom(arguments: Any?): File {
            val args = arguments as? Map<*, *> ?: error("Missing video request.")
            val uri = URI(args["uri"] as? String ?: error("Missing video URI."))
            return localFile(uri)
        }

        private fun localFile(uri: URI): File {
            require(uri.scheme == "file" && uri.rawAuthority == null && uri.rawQuery == null &&
                uri.rawFragment == null && uri.path?.startsWith("/") == true) {
                "A local file URI is required."
            }
            val file = File(uri)
            require(file.isFile && file.extension.lowercase() in setOf("mov", "mp4", "m4v")) {
                "A local MOV, MP4 or M4V file is required."
            }
            return file
        }
    }
}
