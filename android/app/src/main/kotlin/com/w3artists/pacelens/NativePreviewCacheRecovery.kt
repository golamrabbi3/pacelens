package com.w3artists.pacelens

import java.io.File

internal object NativePreviewCacheLayout {
    private val bundleName = Regex("pacelens-preview-[A-Za-z0-9_-]{1,64}")
    private val transferName = Regex("transfer-[A-Za-z0-9_-]{1,64}")
    private val frameName = Regex("(0|[1-9][0-9]{0,18})\\.png")

    fun isBundle(name: String) = bundleName.matches(name)
    fun isTransfer(name: String) = transferName.matches(name)
    fun isStagedFile(name: String) = name == "report.json" || frameName.matches(name)
}

/** Run before any real preview staging, once per process, never on review close. */
internal class NativePreviewCacheRecovery {
    companion object {
        val shared = NativePreviewCacheRecovery()
    }

    private var recovered = false

    @Synchronized
    fun recoverOnce(cache: File) {
        if (recovered) return
        val root = cache.canonicalFile
        for (entry in children(root)) {
            if (NativePreviewCacheLayout.isBundle(entry.name)) recoverBundle(entry)
        }
        recovered = true
    }

    private fun recoverBundle(bundle: File) {
        val entries = children(bundle)
        check(entries.size <= 66)
        val transfers = entries.filter { NativePreviewCacheLayout.isTransfer(it.name) }
        check(transfers.size <= 1)
        val staged = entries - transfers.toSet()
        check(staged.all { NativePreviewCacheLayout.isStagedFile(it.name) && regular(it) })
        val archiveFiles = transfers.flatMap(::archiveEntries)
        // Validate the complete layout before deleting any entry in this bundle.
        for (file in staged + archiveFiles) remove(file)
        for (transfer in transfers) remove(transfer)
        remove(bundle)
    }

    private fun archiveEntries(transfer: File): List<File> {
        val entries = children(transfer)
        check(entries.size <= 1 && entries.all {
            it.name == NativePreviewArchiveCopy.FILENAME && regular(it)
        })
        return entries
    }

    private fun children(directory: File): List<File> {
        check(directory.canonicalFile == directory.absoluteFile && directory.isDirectory)
        return directory.listFiles()?.toList() ?: error("Preview cache unreadable.")
    }

    private fun regular(file: File) = file.canonicalFile == file.absoluteFile && file.isFile

    private fun remove(entry: File) {
        check(entry.canonicalFile == entry.absoluteFile && entry.delete()) {
            "Private preview cache cleanup failed."
        }
    }
}
