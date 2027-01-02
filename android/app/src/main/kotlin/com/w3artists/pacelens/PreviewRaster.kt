package com.w3artists.pacelens

import java.nio.ByteBuffer
import kotlin.math.roundToInt

internal const val MAX_PREVIEW_SOURCE_DIMENSION = 4096
internal const val MAX_PREVIEW_DIMENSION = 640
internal const val MAX_PREVIEW_BYTES = 2 * 1024 * 1024

/** Reads plane samples without copying the full decoded image, including interleaved chroma. */
internal class PreviewPlane(buffer: ByteBuffer, val rowStride: Int, val pixelStride: Int) {
    private val data = buffer.duplicate()
    private val start = data.position()

    init {
        require(rowStride > 0 && pixelStride > 0) { "Invalid YUV plane strides." }
    }

    /** Validate the last active byte, not padding beyond the last row. */
    fun requireRaster(width: Int, height: Int) {
        require(width in 1..MAX_PREVIEW_SOURCE_DIMENSION && height in 1..MAX_PREVIEW_SOURCE_DIMENSION)
        require((width - 1L) * pixelStride < rowStride) { "YUV plane rows overlap." }
        require(offset(width - 1, height - 1) < data.limit()) { "YUV plane is truncated." }
    }

    fun sample(x: Int, y: Int): Int {
        require(x >= 0 && y >= 0 && x.toLong() * pixelStride < rowStride) { "Invalid YUV plane coordinate." }
        val index = offset(x, y)
        require(index < data.limit()) { "YUV plane is truncated." }
        return data.get(index.toInt()).toInt() and 0xff
    }

    private fun offset(x: Int, y: Int): Long =
        start.toLong() + y.toLong() * rowStride + x.toLong() * pixelStride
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

/** Compare the image's exclusive crop with the selected output format's inclusive bounds. */
internal fun requireOutputCrop(
    imageSize: PreviewSize, imageCrop: PreviewCrop, formatSize: PreviewSize,
    left: Int?, top: Int?, right: Int?, bottom: Int?
) {
    require(imageSize == formatSize) { "Decoder image and format dimensions disagree." }
    require(imageCrop == outputFormatCrop(formatSize, left, top, right, bottom)) {
        "Decoder image and format crops disagree."
    }
}

private fun outputFormatCrop(
    size: PreviewSize, left: Int?, top: Int?, right: Int?, bottom: Int?
): PreviewCrop {
    require(size.width in 1..MAX_PREVIEW_SOURCE_DIMENSION && size.height in 1..MAX_PREVIEW_SOURCE_DIMENSION)
    if (left == null && top == null && right == null && bottom == null) {
        return PreviewCrop(0, 0, size.width, size.height)
    }
    require(left != null && top != null && right != null && bottom != null) {
        "Decoder output crop is incomplete."
    }
    require(right in 0 until size.width && bottom in 0 until size.height &&
        left in 0..right && top in 0..bottom) { "Invalid decoder output crop." }
    return PreviewCrop(left, top, right - left + 1, bottom - top + 1)
}

/** Pixel-index transform used by the actual raster writer, not camera calibration. */
internal class PreviewRotation(private val sample: PreviewSize, private val degrees: Int) {
    init {
        require(degrees in setOf(0, 90, 180, 270)) { "Unsupported preview rotation." }
    }

    val upright = if (degrees == 90 || degrees == 270) {
        PreviewSize(sample.height, sample.width)
    } else {
        sample
    }

    fun sampleX(x: Int, y: Int): Int = when (degrees) {
        90 -> y
        180 -> sample.width - 1 - x
        270 -> sample.width - 1 - y
        else -> x
    }

    fun sampleY(x: Int, y: Int): Int = when (degrees) {
        90 -> sample.height - 1 - x
        180 -> sample.height - 1 - y
        270 -> x
        else -> y
    }
}

internal class PreviewRaster(private val planes: List<PreviewPlane>, private val color: PreviewColor) {
    init {
        require(planes.size == 3) { "Expected three YUV planes." }
    }

    /** Verify all three full active planes before a cropped/decimated read. */
    fun requireSource(width: Int, height: Int) {
        val (y, u, v) = planes
        require(y.pixelStride == 1) { "YUV420 luma must have unit pixel stride." }
        require(u.rowStride == v.rowStride && u.pixelStride == v.pixelStride) {
            "YUV420 chroma strides disagree."
        }
        y.requireRaster(width, height)
        u.requireRaster((width + 1) / 2, (height + 1) / 2)
        v.requireRaster((width + 1) / 2, (height + 1) / 2)
    }

    fun pixels(crop: PreviewCrop, size: PreviewSize, rotation: Int = 0): IntArray {
        require(size.width in 1..MAX_PREVIEW_DIMENSION && size.height in 1..MAX_PREVIEW_DIMENSION)
        val transform = PreviewRotation(size, rotation)
        val upright = transform.upright
        return IntArray(upright.width * upright.height) { index ->
            val x = index % upright.width
            val y = index / upright.width
            pixel(crop.sourceX(transform.sampleX(x, y), size), crop.sourceY(transform.sampleY(x, y), size))
        }
    }

    private fun pixel(x: Int, y: Int): Int = color.argb(
        planes[0].sample(x, y),
        planes[1].sample(x / 2, y / 2),
        planes[2].sample(x / 2, y / 2)
    )
}
