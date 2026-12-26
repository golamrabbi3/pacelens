package com.w3artists.pacelens

/** Main-thread admission. Cleanup waits for admitted reader calls to return. */
internal class NativeVideoReadFence {
    private var readers = 0
    private var cleanupPending = false
    private var waiting: (() -> Unit)? = null

    fun beginRead(): Boolean {
        if (cleanupPending) return false
        readers++
        return true
    }

    fun endRead() {
        check(readers > 0)
        readers--
        if (readers == 0) drain()
    }

    fun beginCleanup(action: () -> Unit): Boolean {
        if (cleanupPending) return false
        cleanupPending = true
        waiting = action
        if (readers == 0) drain()
        return true
    }

    fun endCleanup() {
        check(cleanupPending && waiting == null && readers == 0)
        cleanupPending = false
    }

    private fun drain() {
        val action = waiting ?: return
        waiting = null
        action()
    }
}

internal object NativeVideoReads {
    val fence = NativeVideoReadFence()
}
