package com.w3artists.pacelens

import java.io.File
import java.io.InputStream
import java.io.OutputStream

/** A collected private source snapshot. No whole-clip allocation or transcoding. */
internal class NativeClipCopy(private val source: File) {
    private val expectedBytes = source.length()
    private val modified = source.lastModified()

    init {
        checkUnchanged()
    }

    fun writeTo(destination: () -> OutputStream) {
        checkUnchanged()
        source.inputStream().use { input ->
            destination().use { output -> copyExact(input, output, expectedBytes) }
        }
        checkUnchanged()
    }

    private fun checkUnchanged() {
        check(source.isFile && NativeRecordingBudget.acceptsFileSize(expectedBytes))
        check(source.length() == expectedBytes && source.lastModified() == modified)
    }

    companion object {
        internal fun copyExact(input: InputStream, output: OutputStream, expectedBytes: Long) {
            require(NativeRecordingBudget.acceptsFileSize(expectedBytes))
            NativeExactFileCopy.copy(input, output, expectedBytes)
        }
    }
}

internal object NativeExactFileCopy {
    fun copy(input: InputStream, output: OutputStream, expectedBytes: Long) {
        require(expectedBytes > 0)
        val buffer = ByteArray(64 * 1024)
        var remaining = expectedBytes
        while (remaining > 0) {
            val count = input.read(buffer, 0, minOf(remaining, buffer.size.toLong()).toInt())
            check(count > 0) { "Source ended before its admitted size." }
            output.write(buffer, 0, count)
            remaining -= count
        }
        check(input.read() == -1) { "Source grew beyond its admitted size." }
    }
}
