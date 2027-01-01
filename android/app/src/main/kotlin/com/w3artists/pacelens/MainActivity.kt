package com.w3artists.pacelens

import android.content.Intent
import android.content.res.AssetFileDescriptor
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import java.io.FileInputStream
import java.net.URI
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val arDepthChannelName = "pacelens/ar_depth"
    private val arDepthSamplesChannelName = "pacelens/ar_depth/samples"
    private var reportExport: SavedReportExportChannel? = null
    private var nativeRecording: NativeRecordingChannel? = null
    private var selectedFrames: SelectedVideoFrameChannel? = null
    private var videoInspector: AndroidVideoInspectorChannel? = null
    private var arDepthEventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        selectedFrames = SelectedVideoFrameChannel(flutterEngine.dartExecutor.binaryMessenger)
        val recording = NativeRecordingChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        nativeRecording = recording
        reportExport = SavedReportExportChannel(this, flutterEngine.dartExecutor.binaryMessenger,
            recording::exportCandidate)
        videoInspector = AndroidVideoInspectorChannel(flutterEngine.dartExecutor.binaryMessenger, ::inspectVideo)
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
        videoInspector?.close()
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
        val uri = AndroidVideoSource.inspectionUri(uriString)
        val retriever = MediaMetadataRetriever()
        val extractor = MediaExtractor()
        try {
            setInspectionSource(uri, retriever, extractor)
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
            val trackDuration = format.inspectionDuration()
            val timestamps = samplePresentationTimestamps(extractor, trackDuration)
            val diagnostics = InspectionTimestampDiagnostics(timestamps)
            val rates = InspectionFrameRate(format.inspectionFrameRate(), captureFrameRate(retriever),
                diagnostics.averageIntervalUs)
            val warnings = inspectionWarnings(trackDuration, rates, diagnostics, timestamps.size)
            val hasStableTimestamps = diagnostics.monotonic && !diagnostics.duplicated && timestamps.size >= 4
            return mapOf(
                "uri" to uriString,
                "width" to width,
                "height" to height,
                "nominalFps" to rates.nominalFps,
                "durationUs" to (trackDuration ?: 0L),
                "hasStableTimestamps" to hasStableTimestamps,
                "isLikelyReencoded" to rates.likelyReencoded,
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

    private fun setInspectionSource(uri: URI, retriever: MediaMetadataRetriever, extractor: MediaExtractor) {
        if (uri.scheme == "file") {
            FileInputStream(AndroidVideoSource.localFile(uri)).use {
                retriever.setDataSource(it.fd)
                extractor.setDataSource(it.fd)
            }
            return
        }
        val descriptor = requireNotNull(applicationContext.contentResolver.openAssetFileDescriptor(
            Uri.parse(uri.toString()), "r"
        )) { "Cannot open video content." }
        descriptor.use { setInspectionDescriptor(it, retriever, extractor) }
    }

    private fun setInspectionDescriptor(
        source: AssetFileDescriptor,
        retriever: MediaMetadataRetriever, extractor: MediaExtractor
    ) {
        val offset = source.startOffset
        val length = source.declaredLength
        require(AndroidVideoSource.validDescriptorRange(offset, length)) { "Invalid video descriptor range." }
        if (length == -1L) {
            retriever.setDataSource(source.fileDescriptor)
            extractor.setDataSource(source.fileDescriptor)
        } else {
            retriever.setDataSource(source.fileDescriptor, offset, length)
            extractor.setDataSource(source.fileDescriptor, offset, length)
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

    private fun samplePresentationTimestamps(extractor: MediaExtractor, duration: Long?): List<Long> {
        var hasSample = extractor.sampleTrackIndex >= 0
        return InspectionSamplePrefix.collect(duration, next = {
            if (!hasSample) null else {
                val sample = extractor.currentCompressedVideoSample()
                hasSample = extractor.advance()
                sample
            }
        })
    }

    private fun MediaFormat.optionalInt(key: String): Int? {
        return if (containsKey(key)) getInteger(key) else null
    }

    private fun metadataInt(retriever: MediaMetadataRetriever, key: Int): Int? {
        return retriever.extractMetadata(key)?.toIntOrNull()
    }

    private fun MediaFormat.inspectionDuration(): Long? =
        if (containsKey(MediaFormat.KEY_DURATION)) getLong(MediaFormat.KEY_DURATION).takeIf { it > 0 } else null

    private fun MediaFormat.inspectionFrameRate(): Double? {
        if (!containsKey(MediaFormat.KEY_FRAME_RATE)) return null
        return try {
            getInteger(MediaFormat.KEY_FRAME_RATE).toDouble()
        } catch (_: ClassCastException) {
            getFloat(MediaFormat.KEY_FRAME_RATE).toDouble()
        }
    }

    private fun captureFrameRate(retriever: MediaMetadataRetriever): Double? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_CAPTURE_FRAMERATE)?.toDoubleOrNull()
        } else null

    private fun inspectionWarnings(
        duration: Long?, rates: InspectionFrameRate, diagnostics: InspectionTimestampDiagnostics, count: Int
    ): List<String> {
        val warnings = mutableListOf("Timing diagnostics describe sampled compressed buffers, not verified decoded frames or sensor timing.")
        if (duration == null) warnings.add("Selected video track duration is unavailable.")
        if (rates.usesPrefix) warnings.add("Nominal FPS is estimated from the sampled compressed-buffer prefix.")
        if (rates.captureFps != null) warnings.add("Advertised capture FPS is not measured sensor cadence.")
        if (rates.nominalFps == 0.0) warnings.add("Nominal FPS is unavailable.")
        if (rates.nominalFps > 0.0 && rates.nominalFps < 120.0) warnings.add("120 FPS or higher is recommended.")
        if (rates.nominalFps > 0.0 && rates.nominalFps < 60.0) warnings.add("Video below 60 FPS is not suitable for analysis.")
        if (!diagnostics.monotonic || diagnostics.duplicated || count < 4) {
            warnings.add("Video timestamps are not reliable enough.")
        }
        if (diagnostics.irregular) warnings.add("Video frame spacing is irregular; analysis must use timestamps.")
        if (rates.likelyReencoded) warnings.add("Reported capture and track FPS differ; slow motion or re-encoding may be involved.")
        return warnings
    }
}
