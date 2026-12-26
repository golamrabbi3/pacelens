package com.w3artists.pacelens

import android.content.Context
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import java.io.File

/** Process-scoped worker retains a Looper for late Camera2 callbacks. Main owns the lease. */
internal object NativeCaptureWorker {
    private val thread by lazy { HandlerThread("PaceLensNativeCapture").apply { start() } }
    val handler: Handler by lazy { Handler(thread.looper) }
    private val main by lazy { Handler(Looper.getMainLooper()) }
    private val lease = NativeCaptureLease()
    private val scratch = NativeScratchRecovery(NativeVideoReads.fence)
    val retained = NativeRetainedClip()

    fun acquire(owner: Any): Boolean = !retained.blocksCapture && lease.acquire(owner)
    fun release(owner: Any) = lease.release(owner)
    fun quarantine(owner: Any) = lease.quarantine(owner)
    val requiresRestart: Boolean get() = lease.requiresRestart || retained.requiresRestart

    fun prepareScratch(context: Context, complete: ScratchRecoveryCompletion) {
        scratch.prepare({ done -> postScratchRecovery(context, done) }, complete)
    }

    private fun postScratchRecovery(context: Context, complete: ScratchRecoveryCompletion) {
        val posted = runCatching {
            handler.post {
                val result = runCatching { NativeCaptureScratch.recover(context) }
                main.post { complete(result) }
            }
        }.getOrDefault(false)
        if (!posted) complete(Result.failure(IllegalStateException("Could not schedule scratch recovery.")))
    }

    fun deleteFenced(file: File, complete: ClipDeletionCompletion): Boolean =
        NativeVideoReads.fence.beginCleanup { postDeletion(file, complete, true) }

    private fun postDeletion(file: File, complete: ClipDeletionCompletion, canRetry: Boolean) {
        val posted = runCatching {
            handler.post {
                val deleted = runCatching { !file.exists() || file.delete() }.getOrDefault(false)
                main.post { finishDeletion(file, deleted, complete, canRetry) }
            }
        }.getOrDefault(false)
        if (!posted) finishDeletion(file, false, complete, canRetry)
    }

    private fun finishDeletion(
        file: File, deleted: Boolean, complete: ClipDeletionCompletion, canRetry: Boolean
    ) {
        var retry = false
        try {
            retry = complete(deleted, canRetry) && canRetry && !deleted
        } finally {
            if (!retry) NativeVideoReads.fence.endCleanup()
        }
        if (retry) postDeletion(file, complete, false)
    }
}

/** True requests the single allowed retry, before reopening reader admission. */
internal typealias ClipDeletionCompletion = (deleted: Boolean, canRetry: Boolean) -> Boolean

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
    private var detached = false
    private var retryUsed = false
    var requiresRestart = false
        private set
    val blocksCapture: Boolean get() = detached || requiresRestart

    fun fileFor(client: Any): File? = if (owner === client) file else null

    fun retain(candidate: File, client: Any): Boolean {
        if (file != null || requiresRestart) return false
        file = candidate
        owner = client
        return true
    }

    fun detach(client: Any): File? {
        val owned = fileFor(client) ?: return null
        detached = true
        return owned
    }

    fun beginDeletion(candidate: File, client: Any): Boolean {
        if (file !== candidate || owner !== client || deleting || requiresRestart) return false
        deleting = true
        return true
    }

    fun completeDeletion(
        candidate: File, deleted: Boolean, canRetry: Boolean = true
    ): RetainedDeletion {
        if (file !== candidate || !deleting) return RetainedDeletion.STALE
        if (!deleted && detached && !retryUsed && canRetry) {
            retryUsed = true
            return RetainedDeletion.RETRY
        }
        deleting = false
        if (deleted) clear()
        else if (detached) requiresRestart = true
        return RetainedDeletion.FINISHED
    }

    private fun clear() {
        file = null
        owner = null
        detached = false
        retryUsed = false
    }
}

internal enum class RetainedDeletion { STALE, RETRY, FINISHED }
