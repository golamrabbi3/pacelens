package com.w3artists.pacelens

/** Strict channel input: fixed integral rate and exact candidate dimensions. */
internal object NativeRecordingSelection {
    fun parse(arguments: Any?): NativeRecordingProfile {
        val map = arguments as? Map<*, *> ?: error("Profile arguments required.")
        val cameraId = map["cameraId"] as? String ?: error("Camera ID required.")
        val min = positiveInteger(map["minimumFps"])
        val max = positiveInteger(map["maximumFps"])
        require(min == max)
        val constrained = map["isHighSpeed"] as? Boolean ?: error("Capture type required.")
        return NativeRecordingProfile(
            cameraId, positiveInteger(map["width"]), positiveInteger(map["height"]), max, constrained
        )
    }

    private fun positiveInteger(value: Any?): Int {
        val number = (value as? Number)?.toDouble() ?: error("Numeric field required.")
        require(number.isFinite() && number >= 1 && number <= Int.MAX_VALUE && number == number.toInt().toDouble())
        return number.toInt()
    }

    /** Recorder playback hint must agree with the final track's decoder rotation. */
    fun requireRecordedOrientation(requested: Int, reported: Int?) {
        require(requested in listOf(0, 90, 180, 270) && (reported ?: 0) == requested) {
            "Recorded rotation does not match the capture orientation hint."
        }
    }

    /** Rear-camera orientation hint; sensor and display rotation are actual metadata. */
    fun orientation(sensorDegrees: Int, displayDegrees: Int): Int {
        require(sensorDegrees in listOf(0, 90, 180, 270))
        require(displayDegrees in listOf(0, 90, 180, 270))
        return (sensorDegrees - displayDegrees + 360) % 360
    }
}
