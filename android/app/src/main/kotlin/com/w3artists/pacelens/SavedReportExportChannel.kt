package com.w3artists.pacelens

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

internal class SavedReportExportChannel(
    private val activity: Activity,
    messenger: BinaryMessenger
) {
    private companion object {
        const val REQUEST_CODE = 0x504C
        const val MAX_BYTES = 256 * 1024
    }

    private class Request(val bytes: ByteArray, val result: MethodChannel.Result) {
        var writing = false
    }

    private val channel = MethodChannel(messenger, "pacelens/report_export")
    private var pending: Request? = null

    init {
        channel.setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "saveJsonReport") {
            result.notImplemented()
            return
        }
        val bytes = call.arguments as? ByteArray
        when {
            pending != null -> result.error("EXPORT_BUSY", null, null)
            bytes == null || bytes.isEmpty() || bytes.size > MAX_BYTES ->
                result.error("INVALID_REPORT", null, null)
            else -> launch(Request(bytes, result))
        }
    }

    private fun launch(request: Request) {
        pending = request
        try {
            activity.startActivityForResult(createDocumentIntent(), REQUEST_CODE)
        } catch (_: Exception) {
            finish(request, error = "PICKER_UNAVAILABLE")
        }
    }

    private fun createDocumentIntent() = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
        addCategory(Intent.CATEGORY_OPENABLE)
        type = "application/json"
        putExtra(Intent.EXTRA_TITLE, "PaceLens-report.json")
        putExtra(Intent.EXTRA_LOCAL_ONLY, true)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQUEST_CODE) return
        val request = pending ?: return
        if (request.writing) return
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
            writeBytes(uri, request.bytes)
            null
        } catch (_: Exception) {
            "WRITE_FAILED"
        }
        activity.runOnUiThread { finish(request, saved = error == null, error = error) }
    }

    private fun writeBytes(uri: Uri, bytes: ByteArray) {
        val stream = activity.contentResolver.openOutputStream(uri, "wt")
            ?: throw IOException("Document stream unavailable")
        stream.use { it.write(bytes) }
    }

    private fun finish(request: Request, saved: Boolean = false, error: String? = null) {
        if (pending !== request) return
        pending = null
        if (error == null) request.result.success(saved)
        else request.result.error(error, null, null)
    }

    fun close() {
        channel.setMethodCallHandler(null)
        pending?.let { finish(it, error = "EXPORT_INTERRUPTED") }
    }
}
