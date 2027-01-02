package com.w3artists.pacelens

import android.graphics.Bitmap
import android.graphics.ImageFormat
import android.media.Image
import android.media.MediaFormat
import java.io.ByteArrayOutputStream

internal object YuvFramePreview {
    fun encode(image: Image, format: MediaFormat, evidence: PreviewDecodeGeometry, timestampUs: Long): Map<String, Any> {
        val rotation = evidence.rotation
        val crop = validatedCrop(image, format)
        val size = PreviewSize.fit(crop.width, crop.height)
        val decoderRange = format.optionalInt(MediaFormat.KEY_COLOR_RANGE, 0)
        val rendering = PreviewRenderSettings.from(format.optionalInt(MediaFormat.KEY_COLOR_STANDARD, 0), decoderRange)
        val raster = sourceRaster(image, rendering)
        val upright = PreviewRotation(size, rotation).upright
        val bitmap = Bitmap.createBitmap(
            raster.pixels(crop, size, rotation), upright.width, upright.height, Bitmap.Config.ARGB_8888)
        try {
            val geometry = geometry(image, crop, size, evidence, format.previewPixelAspect(), decoderRange, rendering)
            return payload(bitmap, timestampUs, geometry)
        } finally {
            bitmap.recycle()
        }
    }

    private fun validatedCrop(image: Image, format: MediaFormat): PreviewCrop {
        require(image.format == ImageFormat.YUV_420_888) { "Decoder output is not 8-bit YUV420." }
        require(image.width in 1..MAX_PREVIEW_SOURCE_DIMENSION && image.height in 1..MAX_PREVIEW_SOURCE_DIMENSION) {
            "Decoded image exceeds limits."
        }
        val rect = image.cropRect
        require(rect.left in 0 until rect.right && rect.top in 0 until rect.bottom &&
            rect.right <= image.width && rect.bottom <= image.height) {
            "Invalid decoded image crop."
        }
        val crop = PreviewCrop(rect.left, rect.top, rect.width(), rect.height())
        requireFormatCrop(image, crop, format)
        return crop
    }

    private fun requireFormatCrop(image: Image, crop: PreviewCrop, format: MediaFormat) {
        val formatSize = PreviewSize(format.getInteger(MediaFormat.KEY_WIDTH),
            format.getInteger(MediaFormat.KEY_HEIGHT))
        // Documented MediaCodec keys; public MediaFormat constants arrived in API 33.
        requireOutputCrop(PreviewSize(image.width, image.height), crop, formatSize,
            format.cropCoordinate("crop-left"), format.cropCoordinate("crop-top"),
            format.cropCoordinate("crop-right"), format.cropCoordinate("crop-bottom"))
    }

    private fun MediaFormat.cropCoordinate(key: String): Int? =
        if (containsKey(key)) getInteger(key) else null

    private fun sourceRaster(image: Image, rendering: PreviewRenderSettings): PreviewRaster {
        val planes = image.planes.map { PreviewPlane(it.buffer, it.rowStride, it.pixelStride) }
        return PreviewRaster(planes, rendering.color()).apply {
            requireSource(image.width, image.height)
        }
    }

    private fun geometry(
        image: Image, crop: PreviewCrop, size: PreviewSize,
        evidence: PreviewDecodeGeometry, decoderAspect: PreviewPixelAspect?, decoderRange: Int,
        rendering: PreviewRenderSettings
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
            "rendererColor" to rendering.payload(),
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

internal enum class PreviewRenderMatrix(val wireName: String, val kr: Double, val kb: Double) {
    BT601("bt601", 0.299, 0.114),
    BT709("bt709", 0.2126, 0.0722),
    BT2020("bt2020", 0.2627, 0.0593)
}

internal data class PreviewRenderSettings(
    val matrix: PreviewRenderMatrix, val fallback: Boolean, val fullRange: Boolean
) {
    fun color() = PreviewColor(matrix.kr, matrix.kb, fullRange)

    fun payload() = mapOf(
        "matrix" to matrix.wireName,
        "matrixSource" to if (fallback) "fallback" else "reported",
        "range" to if (fullRange) "full" else "limited"
    )

    companion object {
        fun from(standard: Int, range: Int): PreviewRenderSettings {
            val reported = when (standard) {
                MediaFormat.COLOR_STANDARD_BT709 -> PreviewRenderMatrix.BT709
                MediaFormat.COLOR_STANDARD_BT2020 -> PreviewRenderMatrix.BT2020
                MediaFormat.COLOR_STANDARD_BT601_PAL, MediaFormat.COLOR_STANDARD_BT601_NTSC ->
                    PreviewRenderMatrix.BT601
                else -> null
            }
            return PreviewRenderSettings(reported ?: PreviewRenderMatrix.BT601,
                reported == null, range == MediaFormat.COLOR_RANGE_FULL)
        }
    }
}
