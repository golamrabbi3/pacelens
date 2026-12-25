package com.w3artists.pacelens

/** Exact fixed-rate request; must also match current rear-camera metadata. */
internal data class NativeRecordingProfile(
    val cameraId: String,
    val width: Int,
    val height: Int,
    val fps: Int,
    val constrained: Boolean
) {
    init {
        require(cameraId.isNotBlank() && width > 0 && height > 0 && fps >= 60)
    }

    fun matches(candidate: Map<String, Any>): Boolean =
        candidate["cameraId"] == cameraId &&
            candidate["width"] == width && candidate["height"] == height &&
            candidate["minimumFps"] == fps.toDouble() &&
            candidate["maximumFps"] == fps.toDouble() &&
            candidate["isHighSpeed"] == constrained
}

internal object NativeRecordingBudget {
    const val MAX_DURATION_MS = 20_000
    const val MAX_FILE_BYTES = 128L * 1024L * 1024L
    const val MIN_FREE_BYTES = MAX_FILE_BYTES + 32L * 1024L * 1024L
    const val MAX_BITRATE = 48_000_000

    // Requested quality heuristic, not measured quality or a codec guarantee.
    fun bitrate(profile: NativeRecordingProfile, minimum: Int, maximum: Int): Int? {
        val upper = minOf(maximum, MAX_BITRATE)
        if (minimum <= 0 || upper < minimum) return null
        val desired = profile.width.toDouble() * profile.height * profile.fps / 5.0
        return desired.coerceIn(minimum.toDouble(), upper.toDouble()).toInt()
    }

    fun acceptsFileSize(bytes: Long): Boolean = bytes in 1L..MAX_FILE_BYTES

    fun acceptsDurationUs(us: Long): Boolean = us in 1L..(MAX_DURATION_MS * 1000L)
}
