package com.w3artists.pacelens

import android.app.Activity
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.io.OutputStream

internal class SavedReportExportChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val captureCandidate: (Any?) -> File? = { null }
) {
    private companion object {
        const val MAX_BYTES = 256 * 1024
        // Main-thread process-wide codes: never let a stale picker target a new request.
        private var nextRequestCode = 0x504C

        private fun allocateRequestCode(): Int? =
            if (nextRequestCode <= 0x5FFF) nextRequestCode++ else null
    }

    private sealed interface Payload {
        val mime: String
        val title: String
        fun writeTo(destination: () -> OutputStream)
        fun release() {}
    }

    private class Report(private val bytes: ByteArray) : Payload {
        override val mime = "application/json"
        override val title = "PaceLens-report.json"
        override fun writeTo(destination: () -> OutputStream) = destination().use { it.write(bytes) }
    }

    private class Clip(private val copy: NativeClipCopy) : Payload {
        override val mime = "video/mp4"
        override val title = "PaceLens-debug-capture.mp4"
        override fun writeTo(destination: () -> OutputStream) = copy.writeTo(destination)
        override fun release() = NativeVideoReads.fence.endRead()
    }

    private class Archive(private val copy: NativePreviewArchiveCopy) : Payload {
        override val mime = "application/x-tar"
        override val title = NativePreviewArchiveCopy.FILENAME
        override fun writeTo(destination: () -> OutputStream) = copy.writeTo(destination)
        override fun release() { runCatching { copy.close() } }
    }

    private class Request(val payload: Payload, val result: MethodChannel.Result) {
        var pickerCode: Int? = null
        var writing = false
        var interrupted = false
    }

    private val channel = MethodChannel(messenger, "pacelens/report_export")
    private var pending: Request? = null
    private var recovery: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "saveJsonReport" && call.method != "saveNativeDebugClip" &&
            call.method != "saveDebugPreviewArchive" && call.method != "recoverDebugPreviewCache") {
            return result.notImplemented()
        }
        if (pending != null || recovery != null) return result.error("EXPORT_BUSY", null, null)
        when (call.method) {
            "saveJsonReport" -> saveReport(call.arguments, result)
            "saveNativeDebugClip" -> saveClip(call.arguments, result)
            "saveDebugPreviewArchive" -> saveArchive(call.arguments, result)
            "recoverDebugPreviewCache" -> recoverCache(result)
            else -> result.notImplemented()
        }
    }

    private fun isDebuggable() =
        (activity.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0

    private fun recoverCache(result: MethodChannel.Result) {
        if (!isDebuggable()) return result.error("UNSUPPORTED_EXPORT", null, null)
        recovery = result
        try {
            Thread({ runRecovery(result) }, "pacelens-preview-recovery").start()
        } catch (_: Exception) {
            finishRecovery(result, false)
        }
    }

    private fun runRecovery(result: MethodChannel.Result) {
        val recovered = runCatching {
            NativePreviewCacheRecovery.shared.recoverOnce(activity.cacheDir)
        }.isSuccess
        activity.runOnUiThread { finishRecovery(result, recovered) }
    }

    private fun finishRecovery(result: MethodChannel.Result, recovered: Boolean) {
        if (recovery !== result) return
        recovery = null
        if (recovered) result.success(true)
        else result.error("PREVIEW_CACHE_RECOVERY_FAILED", null, null)
    }

    private fun saveReport(arguments: Any?, result: MethodChannel.Result) {
        val bytes = arguments as? ByteArray
        if (bytes == null || bytes.isEmpty() || bytes.size > MAX_BYTES) {
            result.error("INVALID_REPORT", null, null)
            return
        }
        launch(Request(Report(bytes), result))
    }

    private fun saveClip(arguments: Any?, result: MethodChannel.Result) {
        if (!isDebuggable()) {
            return result.error("UNSUPPORTED_EXPORT", null, null)
        }
        val file = captureCandidate(arguments)
            ?: return result.error("CLIP_UNAVAILABLE", null, null)
        if (!NativeVideoReads.fence.beginRead()) return result.error("VIDEO_BUSY", null, null)
        val payload = admitClip(file, result) ?: return
        launch(Request(payload, result))
    }

    private fun saveArchive(arguments: Any?, result: MethodChannel.Result) {
        if (!isDebuggable()) {
            return result.error("UNSUPPORTED_EXPORT", null, null)
        }
        val copy = try {
            NativePreviewArchiveCopy.admit(activity.cacheDir, arguments)
        } catch (_: Exception) {
            return result.error("ARCHIVE_UNAVAILABLE", null, null)
        }
        launch(Request(Archive(copy), result))
    }

    private fun admitClip(file: File, result: MethodChannel.Result): Clip? {
        return try {
            Clip(NativeClipCopy(file))
        } catch (_: Exception) {
            NativeVideoReads.fence.endRead()
            result.error("CLIP_UNAVAILABLE", null, null)
            null
        }
    }

    private fun launch(request: Request) {
        pending = request
        val code = allocateRequestCode()
        if (code == null) return finish(request, error = "PICKER_UNAVAILABLE")
        request.pickerCode = code
        try {
            activity.startActivityForResult(createDocumentIntent(request.payload), code)
        } catch (_: Exception) {
            finish(request, error = "PICKER_UNAVAILABLE")
        }
    }

    private fun createDocumentIntent(payload: Payload) = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
        addCategory(Intent.CATEGORY_OPENABLE)
        type = payload.mime
        putExtra(Intent.EXTRA_TITLE, payload.title)
        putExtra(Intent.EXTRA_LOCAL_ONLY, true)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        val request = pending ?: return
        if (request.pickerCode != requestCode || request.writing) return
        val uri = data?.data
        when {
            resultCode == Activity.RESULT_CANCELED -> finish(request, saved = false)
            resultCode != Activity.RESULT_OK || uri == null || uri.scheme != "content" ->
                finish(request, error = "INVALID_DESTINATION")
            else -> write(request, uri)
        }
    }

    private fun write(request: Request, uri: Uri) {
        request.writing = true
        try {
            Thread({ completeWrite(request, uri) }, "pacelens-report-export").start()
        } catch (_: Exception) {
            finish(request, error = "WRITE_FAILED")
        }
    }

    private fun completeWrite(request: Request, uri: Uri) {
        val error = try {
            request.payload.writeTo { openDestination(uri) }
            null
        } catch (_: Exception) {
            "WRITE_FAILED"
        }
        activity.runOnUiThread { finish(request, saved = error == null, error = error) }
    }

    private fun openDestination(uri: Uri): OutputStream =
        activity.contentResolver.openOutputStream(uri, "wt")
            ?: throw IOException("Document stream unavailable")

    private fun finish(request: Request, saved: Boolean = false, error: String? = null) {
        if (pending !== request) return
        pending = null
        request.payload.release()
        if (request.interrupted) return
        if (error == null) request.result.success(saved)
        else request.result.error(error, null, null)
    }

    fun close() {
        channel.setMethodCallHandler(null)
        recovery?.error("EXPORT_INTERRUPTED", null, null)
        recovery = null
        val request = pending ?: return
        if (!request.writing) {
            finish(request, error = "EXPORT_INTERRUPTED")
        } else {
            // A provider write can outlive the engine. Release its read only on worker completion.
            if (request.interrupted) return
            request.interrupted = true
            request.result.error("EXPORT_INTERRUPTED", null, null)
        }
    }
}
