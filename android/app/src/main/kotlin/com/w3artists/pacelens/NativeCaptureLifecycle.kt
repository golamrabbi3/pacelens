package com.w3artists.pacelens

/** One attempt, all transitions serialized on the camera owner Looper. */
internal class NativeCaptureLifecycle {
    enum class Phase { NEW, OPENING, CONFIGURING, RECORDING, DRAINING, CLOSING, DONE }

    var phase = Phase.NEW
        private set
    var publish = false
        private set

    fun begin(): Boolean = move(Phase.NEW, Phase.OPENING)
    fun opened(): Boolean = move(Phase.OPENING, Phase.CONFIGURING)
    fun started(): Boolean = move(Phase.CONFIGURING, Phase.RECORDING)
    fun stop(): Boolean = move(Phase.RECORDING, Phase.DRAINING)

    fun drained(): Boolean {
        if (!move(Phase.DRAINING, Phase.CLOSING)) return false
        publish = true
        return true
    }

    fun abort(): Boolean {
        if (phase == Phase.DONE) return false
        publish = false
        if (phase == Phase.CLOSING) return false
        phase = Phase.CLOSING
        return true
    }

    fun complete(): Boolean = move(Phase.CLOSING, Phase.DONE)

    private fun move(from: Phase, to: Phase): Boolean {
        if (phase != from) return false
        phase = to
        return true
    }
}
