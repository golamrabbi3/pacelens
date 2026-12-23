package com.w3artists.pacelens

import android.graphics.Bitmap
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.media.Image
import android.media.MediaFormat
import java.io.ByteArrayOutputStream

internal object YuvFramePreview {
    fun encode(image: Image, format: MediaFormat, rotation: Int, timestampUs: Long): Map<String, Any> {
        val crop = validatedCrop(image)
        val size = PreviewSize.fit(crop.width, crop.height)
        val raster = PreviewRaster(planes(image), color(format))
        val bitmap = Bitmap.createBitmap(raster.pixels(crop, size), size.width, size.height, Bitmap.Config.ARGB_8888)
        try {
            return uprightPayload(bitmap, rotation, timestampUs)
        } finally {
            bitmap.recycle()
        }
    }

    private fun validatedCrop(image: Image): PreviewCrop {
        require(image.format == ImageFormat.YUV_420_888) { "Decoder output is not 8-bit YUV420." }
        require(image.width in 1..MAX_PREVIEW_SOURCE_DIMENSION && image.height in 1..MAX_PREVIEW_SOURCE_DIMENSION) {
            "Decoded image exceeds limits."
        }
        val rect = image.cropRect
        require(rect.left >= 0 && rect.top >= 0 && rect.right <= image.width && rect.bottom <= image.height) {
            "Invalid decoded image crop."
        }
        return PreviewCrop(rect.left, rect.top, rect.width(), rect.height())
    }

    private fun planes(image: Image): List<PreviewPlane> = image.planes.map {
        PreviewPlane(it.buffer, it.rowStride, it.pixelStride)
    }

    private fun color(format: MediaFormat): PreviewColor {
        val full = format.optionalInt(MediaFormat.KEY_COLOR_RANGE, 0) == MediaFormat.COLOR_RANGE_FULL
        return when (format.optionalInt(MediaFormat.KEY_COLOR_STANDARD, 0)) {
            MediaFormat.COLOR_STANDARD_BT709 -> PreviewColor(0.2126, 0.0722, full)
            MediaFormat.COLOR_STANDARD_BT2020 -> PreviewColor(0.2627, 0.0593, full)
            else -> PreviewColor(0.299, 0.114, full)
        }
    }

    private fun uprightPayload(bitmap: Bitmap, rotation: Int, timestampUs: Long): Map<String, Any> {
        if (rotation == 0) return payload(bitmap, timestampUs)
        val matrix = Matrix().apply { postRotate(rotation.toFloat()) }
        val rotated = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, false)
        try {
            return payload(rotated, timestampUs)
        } finally {
            if (rotated !== bitmap) rotated.recycle()
        }
    }

    private fun encodePng(bitmap: Bitmap): ByteArray {
        check(bitmap.width in 1..MAX_PREVIEW_DIMENSION && bitmap.height in 1..MAX_PREVIEW_DIMENSION) {
            "Rotated frame exceeds preview dimensions."
        }
        val stream = ByteArrayOutputStream()
        check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)) { "Cannot encode frame preview." }
        check(stream.size() <= MAX_PREVIEW_BYTES) { "Encoded frame exceeds preview limit." }
        return stream.toByteArray()
    }

    private fun payload(bitmap: Bitmap, timestampUs: Long): Map<String, Any> {
        val png = encodePng(bitmap)
        return mapOf(
            "actualTimestampUs" to timestampUs,
            "width" to bitmap.width,
            "height" to bitmap.height,
            "pngBytes" to png
        )
    }
}
