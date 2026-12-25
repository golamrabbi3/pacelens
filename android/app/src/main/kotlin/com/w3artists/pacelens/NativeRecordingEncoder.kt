package com.w3artists.pacelens

import android.hardware.camera2.CameraManager
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat

/** Preflight only: MediaRecorder chooses its own AVC encoder at prepare time. */
internal object NativeRecordingEncoder {
    fun resolveBitrate(manager: CameraManager, profile: NativeRecordingProfile): Int {
        require(CameraProfileDiscovery(manager).profiles().any(profile::matches)) {
            "Requested fixed-rate profile is not currently advertised."
        }
        return MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
            .asSequence().filter { it.isEncoder }
            .mapNotNull { supportedBitrate(it, profile) }
            .firstOrNull() ?: error("No advertised surface AVC encoder supports this profile.")
    }

    private fun supportedBitrate(codec: MediaCodecInfo, profile: NativeRecordingProfile): Int? {
        val mime = codec.supportedTypes.firstOrNull {
            it.equals(MediaFormat.MIMETYPE_VIDEO_AVC, ignoreCase = true)
        } ?: return null
        val capabilities = codec.getCapabilitiesForType(mime)
        if (MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface !in capabilities.colorFormats) return null
        val video = capabilities.videoCapabilities ?: return null
        if (!video.areSizeAndRateSupported(profile.width, profile.height, profile.fps.toDouble())) return null
        val range = video.bitrateRange
        return NativeRecordingBudget.bitrate(profile, range.lower, range.upper)
    }
}
