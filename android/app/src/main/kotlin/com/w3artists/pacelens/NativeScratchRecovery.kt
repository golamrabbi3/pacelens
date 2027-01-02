package com.w3artists.pacelens

/** Main-thread, once-per-process recovery admission; failure remains retryable. */
internal class NativeScratchRecovery(private val fence: NativeVideoReadFence) {
    private var ready = false
    private var pending = false

    fun prepare(recover: (ScratchRecoveryCompletion) -> Unit, complete: ScratchRecoveryCompletion) {
        if (ready) return complete(Result.success(Unit))
        if (pending) return complete(busy())
        pending = true
        val admitted = fence.beginCleanup {
            recover { result -> finish(result, complete) }
        }
        if (!admitted) {
            pending = false
            complete(busy())
        }
    }

    private fun finish(result: Result<Unit>, complete: ScratchRecoveryCompletion) {
        check(pending)
        pending = false
        ready = result.isSuccess
        fence.endCleanup()
        complete(result)
    }

    private fun busy(): Result<Unit> =
        Result.failure(IllegalStateException("Capture scratch recovery is busy."))
}

internal typealias ScratchRecoveryCompletion = (Result<Unit>) -> Unit
