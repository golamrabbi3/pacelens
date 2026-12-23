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

internal object SelectedVideoFrameChannel {
    private val busy = AtomicBoolean(false)
    private val main = Handler(Looper.getMainLooper())

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "pacelens/video_preview").setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP_MR1)
            "frameAt" -> enqueue(call, result)
            else -> result.notImplemented()
        }
    }

    private fun enqueue(call: MethodCall, result: MethodChannel.Result) {
        if (!busy.compareAndSet(false, true)) {
            result.error("FRAME_BUSY", "A frame request is already active.", null)
            return
        }
        try {
            Thread({ respond(call, result) }, "pacelens-video-preview").start()
        } catch (error: Exception) {
            busy.set(false)
            result.error("FRAME_PREVIEW_FAILED", "Could not start frame worker.", null)
        }
    }

    private fun respond(call: MethodCall, result: MethodChannel.Result) {
        try {
            val preview = AndroidSelectedFrameDecoder().decode(PreviewRequest.from(call.arguments))
            complete { result.success(preview) }
        } catch (error: Exception) {
            complete { result.error("FRAME_PREVIEW_FAILED", error.message, null) }
        }
    }

    private fun complete(action: () -> Unit) {
        main.post {
            busy.set(false)
            action()
        }
    }
}

internal data class PreviewRequest(val file: File, val timestampUs: Long) {
    companion object {
        fun from(arguments: Any?): PreviewRequest {
            val args = arguments as? Map<*, *> ?: error("Missing frame request.")
            val uri = URI(args["uri"] as? String ?: error("Missing video URI."))
            val time = when (val value = args["timestampUs"]) {
                is Int -> value.toLong()
                is Long -> value
                else -> error("A nonnegative integer timestamp is required.")
            }
            require(time >= 0) { "A nonnegative timestamp is required." }
            return PreviewRequest(localFile(uri), time)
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
