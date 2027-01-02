package com.w3artists.pacelens

import android.content.Context
import android.hardware.camera2.CameraManager
import android.media.MediaRecorder
import android.os.Build
import android.os.Looper
import android.view.Surface
import java.io.Closeable
import java.io.File

/**
 * Private-cache, silent AVC recording output for a future Camera2 session.
 * All calls and callbacks must run on the creating camera Looper.
 * The session owner must stop/drain requests before finish, and abort on faults.
 */
internal class NativeRecordingOutput private constructor(
    private val recorder: MediaRecorder,
    private val file: File,
    private val profile: NativeRecordingProfile,
    private val orientationDegrees: Int,
    private val looper: Looper,
    private val onFault: () -> Unit
) : Closeable {
    private enum class State { PREPARED, STARTED, CLOSED }
    private var state = State.PREPARED
    private var faulted = false
    private var inputSurface: Surface? = null

    /** Borrowed surface; the session owner must close the session before release. */
    val surface: Surface
        get() {
            checkOwner()
            check(state == State.PREPARED)
            return inputSurface ?: recorder.surface.also { inputSurface = it }
        }

    fun start() {
        checkOwner()
        check(state == State.PREPARED && !faulted && inputSurface != null)
        // On failure the session owner must close Camera2 before releasing its surface.
        recorder.start()
        state = State.STARTED
    }

    /** Transfers file ownership only after recorder release and container inspection. */
    fun finish(): FinalizedNativeRecording {
        checkOwner()
        check(state == State.STARTED)
        try {
            check(!faulted) { "Recording reported a failure or reached a limit." }
            recorder.stop()
            releaseRecorder()
            return NativeRecordingFile.inspect(file, profile, orientationDegrees)
        } catch (error: Exception) {
            close()
            throw error
        }
    }

    override fun close() {
        checkOwner()
        try {
            if (state != State.CLOSED) releaseRecorder()
        } finally {
            deleteScratch(file)
        }
    }

    private fun releaseRecorder() {
        state = State.CLOSED
        requireCaptureCleanup {
            try {
                recorder.release()
            } finally {
                inputSurface?.release()
                inputSurface = null
            }
        }
    }

    private fun checkOwner() {
        check(Looper.myLooper() == looper) { "Recorder must stay on its owner Looper." }
    }

    private fun markFault() {
        if (state == State.CLOSED || faulted) return
        faulted = true
        onFault()
    }

    private fun attachListeners() {
        recorder.setOnErrorListener { _, _, _ -> markFault() }
        recorder.setOnInfoListener { _, what, _ ->
            if (what == MediaRecorder.MEDIA_RECORDER_INFO_MAX_DURATION_REACHED ||
                what == MediaRecorder.MEDIA_RECORDER_INFO_MAX_FILESIZE_REACHED) markFault()
        }
    }

    companion object {
        fun prepare(
            context: Context, manager: CameraManager, profile: NativeRecordingProfile,
            orientationDegrees: Int, onFault: () -> Unit
        ): NativeRecordingOutput {
            val looper = checkNotNull(Looper.myLooper()) { "A camera Looper is required." }
            require(looper != Looper.getMainLooper()) { "Use a background camera Looper." }
            require(orientationDegrees in listOf(0, 90, 180, 270))
            val bitrate = NativeRecordingEncoder.resolveBitrate(manager, profile)
            check(context.cacheDir.usableSpace >= NativeRecordingBudget.MIN_FREE_BYTES)
            val recorder = createRecorder(context)
            return prepareOutput(context, recorder, profile, bitrate, orientationDegrees, looper, onFault)
        }

        private fun prepareOutput(
            context: Context, recorder: MediaRecorder, profile: NativeRecordingProfile,
            bitrate: Int, orientationDegrees: Int, looper: Looper, onFault: () -> Unit
        ): NativeRecordingOutput {
            var file: File? = null
            try {
                val outputFile = File.createTempFile("pacelens-capture-", ".mp4", NativeCaptureScratch.directory(context))
                file = outputFile
                configure(recorder, outputFile, profile, bitrate, orientationDegrees)
                val output = NativeRecordingOutput(recorder, outputFile, profile, orientationDegrees, looper, onFault)
                output.attachListeners()
                recorder.prepare()
                return output
            } catch (error: Exception) {
                discardPreparation(recorder, file)
                throw error
            }
        }

        private fun discardPreparation(recorder: MediaRecorder, file: File?) {
            try {
                requireCaptureCleanup { recorder.release() }
            } finally {
                file?.let(::deleteScratch)
            }
        }

        private fun deleteScratch(file: File) {
            requireCaptureCleanup { check(!file.exists() || file.delete()) }
        }

        @Suppress("DEPRECATION")
        private fun createRecorder(context: Context): MediaRecorder =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) MediaRecorder(context) else MediaRecorder()

        private fun configure(
            recorder: MediaRecorder, file: File, profile: NativeRecordingProfile,
            bitrate: Int, orientationDegrees: Int
        ) {
            recorder.setVideoSource(MediaRecorder.VideoSource.SURFACE)
            recorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            recorder.setVideoEncoder(MediaRecorder.VideoEncoder.H264)
            recorder.setVideoSize(profile.width, profile.height)
            recorder.setVideoFrameRate(profile.fps)
            recorder.setVideoEncodingBitRate(bitrate)
            recorder.setOrientationHint(orientationDegrees)
            recorder.setMaxDuration(NativeRecordingBudget.MAX_DURATION_MS)
            recorder.setMaxFileSize(NativeRecordingBudget.MAX_FILE_BYTES)
            recorder.setOutputFile(file.absolutePath)
        }
    }
}
