package com.w3artists.pacelens

import android.graphics.Bitmap
import android.graphics.ImageFormat
import android.media.Image
import android.media.MediaFormat
import java.io.ByteArrayOutputStream

internal object YuvFramePreview {
    fun encode(image: Image, format: MediaFormat, evidence: PreviewDecodeGeometry, timestampUs: Long): Map<String, Any> {
        val rotation = evidence.rotation
        val crop = validatedCrop(image)
        val size = PreviewSize.fit(crop.width, crop.height)
        val decoderRange = format.optionalInt(MediaFormat.KEY_COLOR_RANGE, 0)
        val raster = PreviewRaster(planes(image), color(format, decoderRange))
        val upright = PreviewRotation(size, rotation).upright
        val bitmap = Bitmap.createBitmap(
            raster.pixels(crop, size, rotation), upright.width, upright.height, Bitmap.Config.ARGB_8888)
        try {
            val geometry = geometry(image, crop, size, evidence, format.previewPixelAspect(), decoderRange)
            return payload(bitmap, timestampUs, geometry)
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

    private fun color(format: MediaFormat, decoderRange: Int): PreviewColor {
        val full = decoderRange == MediaFormat.COLOR_RANGE_FULL
        return when (format.optionalInt(MediaFormat.KEY_COLOR_STANDARD, 0)) {
            MediaFormat.COLOR_STANDARD_BT709 -> PreviewColor(0.2126, 0.0722, full)
            MediaFormat.COLOR_STANDARD_BT2020 -> PreviewColor(0.2627, 0.0593, full)
            else -> PreviewColor(0.299, 0.114, full)
        }
    }

    private fun geometry(
        image: Image, crop: PreviewCrop, size: PreviewSize,
        evidence: PreviewDecodeGeometry, decoderAspect: PreviewPixelAspect?, decoderRange: Int
    ): Map<String, Any> =
        mapOf(
            "kind" to "androidDecodedLumaV1",
            "decodedWidth" to image.width,
            "decodedHeight" to image.height,
            "cropLeft" to crop.left,
            "cropTop" to crop.top,
            "cropWidth" to crop.width,
            "cropHeight" to crop.height,
            "sampleWidth" to size.width,
            "sampleHeight" to size.height,
            "rotationDegrees" to evidence.rotation,
            "decoderColorRange" to reportedDecoderColorRange(decoderRange),
            "pixelAspect" to mapOf(
                "track" to evidence.trackAspect?.payload(),
                "decoder" to decoderAspect?.payload()
            )
        )

    private fun encodePng(bitmap: Bitmap): ByteArray {
        check(bitmap.width in 1..MAX_PREVIEW_DIMENSION && bitmap.height in 1..MAX_PREVIEW_DIMENSION) {
            "Rotated frame exceeds preview dimensions."
        }
        val stream = ByteArrayOutputStream()
        check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)) { "Cannot encode frame preview." }
        check(stream.size() <= MAX_PREVIEW_BYTES) { "Encoded frame exceeds preview limit." }
        return stream.toByteArray()
    }

    private fun payload(bitmap: Bitmap, timestampUs: Long, geometry: Map<String, Any>): Map<String, Any> {
        val png = encodePng(bitmap)
        return mapOf(
            "actualTimestampUs" to timestampUs,
            "nativeTime" to listOf(timestampUs, 1_000_000L),
            "width" to bitmap.width,
            "height" to bitmap.height,
            "pngBytes" to png,
            "geometry" to geometry
        )
    }
}

/** Report the selected output format only, never the renderer's limited-range fallback. */
internal fun reportedDecoderColorRange(value: Int): String = when (value) {
    MediaFormat.COLOR_RANGE_FULL -> "full"
    MediaFormat.COLOR_RANGE_LIMITED -> "limited"
    else -> "unknown"
}
