package com.w3artists.pacelens

import java.nio.ByteBuffer
import kotlin.math.roundToInt

internal const val MAX_PREVIEW_SOURCE_DIMENSION = 4096
internal const val MAX_PREVIEW_DIMENSION = 640
internal const val MAX_PREVIEW_BYTES = 2 * 1024 * 1024

/** Reads plane samples without copying the full decoded image, including interleaved chroma. */
internal class PreviewPlane(buffer: ByteBuffer, private val rowStride: Int, private val pixelStride: Int) {
    private val data = buffer.duplicate()
    private val start = data.position()

    init {
        require(rowStride > 0 && pixelStride > 0) { "Invalid YUV plane strides." }
    }

    fun sample(x: Int, y: Int): Int {
        val index = start.toLong() + y.toLong() * rowStride + x.toLong() * pixelStride
        require(x >= 0 && y >= 0 && index < data.limit()) { "YUV plane is truncated." }
        return data.get(index.toInt()).toInt() and 0xff
    }
}

internal data class PreviewSize(val width: Int, val height: Int) {
    companion object {
        fun fit(width: Int, height: Int): PreviewSize {
            require(width > 0 && height > 0)
            val scale = minOf(1.0, MAX_PREVIEW_DIMENSION.toDouble() / maxOf(width, height))
            return PreviewSize(
                (width * scale).roundToInt().coerceAtLeast(1),
                (height * scale).roundToInt().coerceAtLeast(1)
            )
        }
    }
}

/** Display approximation for 8-bit YUV. No HDR tone mapping or measurement from colors. */
internal class PreviewColor(private val kr: Double, private val kb: Double, private val fullRange: Boolean) {
    fun argb(y: Int, u: Int, v: Int): Int {
        val luma = if (fullRange) y.toDouble() else (y - 16) * (255.0 / 219)
        val chromaScale = if (fullRange) 1.0 else 255.0 / 224
        val cb = (u - 128) * chromaScale
        val cr = (v - 128) * chromaScale
        val red = luma + 2 * (1 - kr) * cr
        val blue = luma + 2 * (1 - kb) * cb
        val green = (luma - kr * red - kb * blue) / (1 - kr - kb)
        return (0xff shl 24) or (channel(red) shl 16) or (channel(green) shl 8) or channel(blue)
    }

    private fun channel(value: Double): Int = value.roundToInt().coerceIn(0, 255)
}

/** Crop is in full-resolution luma coordinates; chroma is subsampled 2:1. */
internal data class PreviewCrop(val left: Int, val top: Int, val width: Int, val height: Int) {
    init {
        require(left >= 0 && top >= 0 && width > 0 && height > 0) { "Invalid image crop." }
    }

    fun sourceX(x: Int, size: PreviewSize): Int = left + x * width / size.width
    fun sourceY(y: Int, size: PreviewSize): Int = top + y * height / size.height
}

internal class PreviewRaster(private val planes: List<PreviewPlane>, private val color: PreviewColor) {
    init {
        require(planes.size == 3) { "Expected three YUV planes." }
    }

    fun pixels(crop: PreviewCrop, size: PreviewSize): IntArray {
        require(size.width in 1..MAX_PREVIEW_DIMENSION && size.height in 1..MAX_PREVIEW_DIMENSION)
        return IntArray(size.width * size.height) { index ->
            val x = crop.sourceX(index % size.width, size)
            val y = crop.sourceY(index / size.width, size)
            pixel(x, y)
        }
    }

    private fun pixel(x: Int, y: Int): Int = color.argb(
        planes[0].sample(x, y),
        planes[1].sample(x / 2, y / 2),
        planes[2].sample(x / 2, y / 2)
    )
}
