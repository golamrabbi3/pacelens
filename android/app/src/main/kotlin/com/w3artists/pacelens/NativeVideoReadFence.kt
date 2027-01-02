package com.w3artists.pacelens

import java.util.ArrayDeque

/** Main-thread admission; a bounded cleanup batch drains before new reads. */
internal class NativeVideoReadFence {
    private var readers = 0
    private var deleting = false
    private val waiting = ArrayDeque<() -> Unit>()

    fun beginRead(): Boolean {
        if (deleting || waiting.isNotEmpty()) return false
        readers++
        return true
    }

    fun endRead() {
        check(readers > 0)
        readers--
        drain()
    }

    fun beginCleanup(action: () -> Unit): Boolean {
        val pending = waiting.size + if (deleting) 1 else 0
        if (pending >= MAX_CLEANUPS) return false
        waiting.addLast(action)
        drain()
        return true
    }

    fun endCleanup() {
        check(deleting && readers == 0)
        deleting = false
        drain()
    }

    private fun drain() {
        if (readers != 0 || deleting) return
        val action = waiting.pollFirst() ?: return
        deleting = true
        action()
    }

    private companion object {
        // One retained clip and one active/unretained capture lease.
        const val MAX_CLEANUPS = 2
    }
}

internal object NativeVideoReads {
    val fence = NativeVideoReadFence()
}
