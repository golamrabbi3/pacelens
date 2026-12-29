package com.w3artists.pacelens

import java.io.Closeable
import java.io.File
import java.io.FileInputStream
import java.io.OutputStream
import java.net.URI

/** Private debug archive transport; the open descriptor survives cache unlink. */
internal class NativePreviewArchiveCopy private constructor(
    private val input: FileInputStream,
    private val expectedBytes: Long
) : Closeable {
    fun writeTo(destination: () -> OutputStream) {
        check(input.channel.size() == expectedBytes)
        destination().use { NativeExactFileCopy.copy(input, it, expectedBytes) }
        check(input.channel.size() == expectedBytes)
    }

    override fun close() = input.close()

    companion object {
        const val FILENAME = "PaceLens-preview.tar"
        // 64 x 2 MiB PNGs, 256 KiB report, 65 headers and two end blocks.
        const val MAX_BYTES = 64L * 2 * 1024 * 1024 + 256 * 1024 + 67 * 512
        private val bundleName = Regex("pacelens-preview-[A-Za-z0-9_-]{1,64}")
        private val transferName = Regex("transfer-[A-Za-z0-9_-]{1,64}")

        fun admit(cache: File, arguments: Any?): NativePreviewArchiveCopy {
            val file = privateFile(cache, arguments)
            val input = FileInputStream(file)
            try {
                val size = input.channel.size()
                require(size in 1..MAX_BYTES)
                return NativePreviewArchiveCopy(input, size)
            } catch (error: Exception) {
                input.close()
                throw error
            }
        }

        private fun privateFile(cache: File, arguments: Any?): File {
            val uri = URI(arguments as? String ?: error("Missing archive URI"))
            require(uri.scheme == "file" && uri.rawAuthority == null)
            require(uri.rawQuery == null && uri.rawFragment == null)
            val file = File(uri)
            val transfer = file.parentFile ?: error("Missing transfer directory")
            val bundle = transfer.parentFile ?: error("Missing bundle directory")
            require(file.name == FILENAME && transferName.matches(transfer.name))
            require(bundleName.matches(bundle.name))
            require(bundle.parentFile in listOf(cache.absoluteFile, cache.canonicalFile))
            val expected = File(File(File(cache.canonicalFile, bundle.name), transfer.name), FILENAME)
            require(file.canonicalFile == expected && file.isFile)
            return file
        }
    }
}
