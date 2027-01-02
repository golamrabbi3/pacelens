package com.w3artists.pacelens

/** Terminal callback does not prove the capture resources were released. */
internal class NativeCaptureCleanupUnconfirmed(cause: Throwable? = null) :
    IllegalStateException("Native capture cleanup could not be confirmed.", cause)

internal fun requireCaptureCleanup(action: () -> Unit) {
    try {
        action()
    } catch (error: Exception) {
        throw NativeCaptureCleanupUnconfirmed(error)
    }
}
