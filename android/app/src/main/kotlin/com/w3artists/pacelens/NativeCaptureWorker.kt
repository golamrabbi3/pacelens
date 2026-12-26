package com.w3artists.pacelens

import android.os.Handler
import android.os.HandlerThread
import java.io.File

/** Process-scoped worker retains a Looper for late Camera2 callbacks. Main owns the lease. */
internal object NativeCaptureWorker {
    private val thread by lazy { HandlerThread("PaceLensNativeCapture").apply { start() } }
    val handler: Handler by lazy { Handler(thread.looper) }
    private val lease = NativeCaptureLease()
    val retained = NativeRetainedClip()

    fun acquire(owner: Any): Boolean = lease.acquire(owner)
    fun release(owner: Any) = lease.release(owner)
    fun quarantine(owner: Any) = lease.quarantine(owner)
    val requiresRestart: Boolean get() = lease.requiresRestart
}

/** Identity checked so an old attempt cannot release a newer owner. */
internal class NativeCaptureLease {
    private var lease: Any? = null
    var requiresRestart = false
        private set

    fun acquire(owner: Any): Boolean {
        if (lease != null || requiresRestart) return false
        lease = owner
        return true
    }

    fun release(owner: Any) {
        if (lease === owner) lease = null
    }

    fun quarantine(owner: Any) {
        if (lease !== owner) return
        requiresRestart = true
        lease = null
    }
}

/** Main-thread, client-scoped ownership of one retained clip. */
internal class NativeRetainedClip {
    var file: File? = null
        private set
    private var owner: Any? = null
    private var deleting = false

    fun fileFor(client: Any): File? = if (owner === client) file else null

    fun retain(candidate: File, client: Any): Boolean {
        if (file != null) return false
        file = candidate
        owner = client
        return true
    }

    fun beginDeletion(candidate: File, client: Any): Boolean {
        if (file !== candidate || owner !== client || deleting) return false
        deleting = true
        return true
    }

    fun completeDeletion(candidate: File, deleted: Boolean) {
        if (file !== candidate || !deleting) return
        deleting = false
        if (deleted) {
            file = null
            owner = null
        }
    }
}
