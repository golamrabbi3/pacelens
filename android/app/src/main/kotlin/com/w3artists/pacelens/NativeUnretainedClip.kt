package com.w3artists.pacelens

import java.io.File

/** Main-thread ownership of one unretained clip, including failed deletion. */
internal class NativeUnretainedClip {
    var file: File? = null
        private set
    var deleting: File? = null
        private set
    private var quarantined = false

    val previewCandidate: File?
        get() = if (quarantined || deleting != null) null else file

    fun collect(candidate: File) {
        check(file == null && deleting == null)
        file = candidate
        quarantined = false
    }

    fun quarantine() {
        if (file != null) quarantined = true
    }

    fun transfer(candidate: File) {
        check(previewCandidate === candidate)
        file = null
    }

    fun beginDeletion(): File? {
        if (deleting != null) return null
        return file?.also { deleting = it }
    }

    fun completeDeletion(candidate: File, deleted: Boolean) {
        if (deleting !== candidate) return
        deleting = null
        if (deleted && file === candidate) file = null
    }
}
