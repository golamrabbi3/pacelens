package com.w3artists.pacelens

import android.content.Intent
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs

class MainActivity : FlutterActivity() {
    private val videoInspectorChannelName = "pacelens/video_inspector"
    private val arDepthChannelName = "pacelens/ar_depth"
    private val arDepthSamplesChannelName = "pacelens/ar_depth/samples"
    private var reportExport: SavedReportExportChannel? = null
    private var nativeRecording: NativeRecordingChannel? = null
    private var selectedFrames: SelectedVideoFrameChannel? = null
    private var videoInspector: MethodChannel? = null
    private var arDepthEventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        selectedFrames = SelectedVideoFrameChannel(flutterEngine.dartExecutor.binaryMessenger)
        val recording = NativeRecordingChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        nativeRecording = recording
        reportExport = SavedReportExportChannel(this, flutterEngine.dartExecutor.binaryMessenger,
            recording::exportCandidate)
        registerVideoInspector(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, arDepthChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkCapability" -> result.success(arDepthCapability())
                "startSession" -> result.error(
                    "UNSUPPORTED_AR_DEPTH",
                    "ARCore depth sampling is not implemented in this build.",
                    null
                )
                "stopSession" -> {
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, arDepthSamplesChannelName).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    arDepthEventSink = events
                    arDepthEventSink?.error(
                        "UNSUPPORTED_AR_DEPTH",
                        "ARCore depth sampling is not implemented in this build.",
                        null
                    )
                }

                override fun onCancel(arguments: Any?) {
                    arDepthEventSink = null
                }
            }
        )
    }

    private fun registerVideoInspector(engine: FlutterEngine) {
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, videoInspectorChannelName)
        videoInspector = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "inspectVideo" -> inspectRequest(call.argument<String>("uri"), result)
                else -> result.notImplemented()
            }
        }
    }

    private fun inspectRequest(uri: String?, result: MethodChannel.Result) {
        if (uri == null) {
            result.error("MISSING_URI", "Video URI is required.", null)
            return
        }
        if (!NativeVideoReads.fence.beginRead()) {
            result.error("VIDEO_BUSY", "Native video cleanup is pending.", null)
            return
        }
        inspectAdmitted(uri, result)
    }

    private fun inspectAdmitted(uri: String, result: MethodChannel.Result) {
        try {
            result.success(inspectVideo(uri))
        } catch (error: Throwable) {
            result.error("VIDEO_INSPECTION_FAILED", error.message, null)
        } finally {
            NativeVideoReads.fence.endRead()
        }
    }

    override fun onResume() {
        super.onResume()
        nativeRecording?.setForeground(true)
    }

    override fun onPause() {
        nativeRecording?.setForeground(false)
        super.onPause()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        nativeRecording?.onRequestPermissionsResult(requestCode)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        reportExport?.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        selectedFrames?.close()
        selectedFrames = null
        videoInspector?.setMethodCallHandler(null)
        videoInspector = null
        reportExport?.close()
        reportExport = null
        nativeRecording?.close()
        nativeRecording = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun arDepthCapability(): Map<String, Any> {
        val hasArCamera = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            packageManager.hasSystemFeature("android.hardware.camera.ar")
        } else {
            false
        }
        val deviceReason = if (hasArCamera) {
            "AR-capable camera detected, but ARCore depth sampling is not implemented in this build."
        } else {
            "This device or emulator does not report an AR-capable rear camera."
        }
        return mapOf(
            "supported" to false,
            "reason" to deviceReason,
            "platform" to "android"
        )
    }

    private fun inspectVideo(uriString: String): Map<String, Any?> {
        val uri = Uri.parse(uriString)
        val retriever = MediaMetadataRetriever()
        val extractor = MediaExtractor()
        try {
            retriever.setDataSource(this, uri)
            extractor.setDataSource(this, uri, null)
            val trackIndex = findVideoTrack(extractor)
                ?: throw IllegalArgumentException("No video track found.")
            extractor.selectTrack(trackIndex)
            val format = extractor.getTrackFormat(trackIndex)
            val width = metadataInt(retriever, MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                ?: format.optionalInt(MediaFormat.KEY_WIDTH)
                ?: 0
            val height = metadataInt(retriever, MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                ?: format.optionalInt(MediaFormat.KEY_HEIGHT)
                ?: 0
            val durationUs = (metadataLong(retriever, MediaMetadataRetriever.METADATA_KEY_DURATION) ?: 0L) * 1000L
            val formatFps = format.optionalInt(MediaFormat.KEY_FRAME_RATE)?.toDouble() ?: 0.0
            val timestamps = samplePresentationTimestamps(extractor, 1800)
            val diagnostics = timestampDiagnostics(timestamps)
            val computedFps = diagnostics.averageIntervalUs?.let {
                if (it > 0) 1_000_000.0 / it else 0.0
            } ?: 0.0
            val captureFps = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_CAPTURE_FRAMERATE)?.toDoubleOrNull() ?: 0.0
            } else {
                0.0
            }
            val nominalFps = listOf(captureFps, formatFps, computedFps).firstOrNull { it >= 1.0 } ?: 0.0
            val warnings = mutableListOf<String>()
            if (nominalFps < 120.0) warnings.add("120 FPS or higher is recommended.")
            if (nominalFps < 60.0) warnings.add("Video below 60 FPS is not suitable for analysis.")
            if (!diagnostics.monotonic || diagnostics.duplicated || timestamps.size < 4) {
                warnings.add("Video timestamps are not reliable enough.")
            }
            if (diagnostics.irregular) warnings.add("Video frame spacing is irregular; analysis must use timestamps.")
            val isLikelyReencoded = formatFps > 0.0 && captureFps > 0.0 && abs(formatFps - captureFps) > 5.0
            if (isLikelyReencoded) warnings.add("The imported video may have been re-encoded.")
            val hasStableTimestamps = diagnostics.monotonic && !diagnostics.duplicated && timestamps.size >= 4
            return mapOf(
                "uri" to uriString,
                "width" to width,
                "height" to height,
                "nominalFps" to nominalFps,
                "durationUs" to durationUs,
                "hasStableTimestamps" to hasStableTimestamps,
                "isLikelyReencoded" to isLikelyReencoded,
                "sampledFrameCount" to timestamps.size,
                "hasMonotonicTimestamps" to diagnostics.monotonic,
                "hasDuplicatedTimestamps" to diagnostics.duplicated,
                "hasIrregularFrameSpacing" to diagnostics.irregular,
                "averageFrameIntervalUs" to diagnostics.averageIntervalUs,
                "warnings" to warnings
            )
        } finally {
            extractor.release()
            retriever.release()
        }
    }

    private fun findVideoTrack(extractor: MediaExtractor): Int? {
        for (index in 0 until extractor.trackCount) {
            val format = extractor.getTrackFormat(index)
            val mime = format.getString(MediaFormat.KEY_MIME)
            if (mime?.startsWith("video/") == true) return index
        }
        return null
    }

    private fun samplePresentationTimestamps(extractor: MediaExtractor, limit: Int): List<Long> {
        val timestamps = mutableListOf<Long>()
        while (timestamps.size < limit) {
            val sampleTime = extractor.sampleTime
            if (sampleTime < 0) break
            timestamps.add(sampleTime)
            if (!extractor.advance()) break
        }
        return timestamps
    }

    private data class TimestampDiagnostics(
        val monotonic: Boolean,
        val duplicated: Boolean,
        val irregular: Boolean,
        val averageIntervalUs: Long?
    )

    private fun timestampDiagnostics(timestamps: List<Long>): TimestampDiagnostics {
        if (timestamps.size < 2) {
            return TimestampDiagnostics(monotonic = false, duplicated = false, irregular = false, averageIntervalUs = null)
        }
        var monotonic = true
        var duplicated = false
        val intervals = mutableListOf<Long>()
        for (index in 1 until timestamps.size) {
            val interval = timestamps[index] - timestamps[index - 1]
            if (interval <= 0) monotonic = false
            if (interval == 0L) duplicated = true
            if (interval > 0) intervals.add(interval)
        }
        if (intervals.isEmpty()) {
            return TimestampDiagnostics(monotonic = false, duplicated = duplicated, irregular = false, averageIntervalUs = null)
        }
        val average = intervals.average().toLong()
        val median = intervals.sorted()[intervals.size / 2]
        val irregular = median > 0 && intervals.any { abs(it - median) > median * 0.35 }
        return TimestampDiagnostics(monotonic, duplicated, irregular, average)
    }

    private fun MediaFormat.optionalInt(key: String): Int? {
        return if (containsKey(key)) getInteger(key) else null
    }

    private fun metadataInt(retriever: MediaMetadataRetriever, key: Int): Int? {
        return retriever.extractMetadata(key)?.toIntOrNull()
    }

    private fun metadataLong(retriever: MediaMetadataRetriever, key: Int): Long? {
        return retriever.extractMetadata(key)?.toLongOrNull()
    }
}
