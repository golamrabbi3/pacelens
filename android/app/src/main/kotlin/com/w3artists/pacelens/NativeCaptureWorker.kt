package com.w3artists.pacelens

import android.os.Handler
import android.os.HandlerThread

/** Process-scoped worker retains a Looper for late Camera2 callbacks. Main owns the lease. */
internal object NativeCaptureWorker {
    private val thread by lazy { HandlerThread("PaceLensNativeCapture").apply { start() } }
    val handler: Handler by lazy { Handler(thread.looper) }
    private val lease = NativeCaptureLease()

    fun acquire(owner: Any): Boolean = lease.acquire(owner)
    fun release(owner: Any) = lease.release(owner)
}

/** Identity checked so an old attempt cannot release a newer owner. */
internal class NativeCaptureLease {
    private var lease: Any? = null

    fun acquire(owner: Any): Boolean {
        if (lease != null) return false
        lease = owner
        return true
    }

    fun release(owner: Any) {
        if (lease === owner) lease = null
    }
}
