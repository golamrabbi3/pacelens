package com.w3artists.pacelens

import android.media.MediaFormat
import java.nio.ByteBuffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertArrayEquals
import org.junit.Test

class PreviewRasterTest {
    @Test
    fun previewFitsLandscapePortraitAndSmallFrames() {
        assertEquals(PreviewSize(640, 360), PreviewSize.fit(1920, 1080))
        assertEquals(PreviewSize(360, 640), PreviewSize.fit(1080, 1920))
        assertEquals(PreviewSize(320, 240), PreviewSize.fit(320, 240))
        assertEquals(PreviewSize(1, 640), PreviewSize.fit(1, 4096))
    }

    @Test
    fun planeHonorsPositionAndBothStrides() {
        val buffer = ByteBuffer.wrap(byteArrayOf(0, 10, 0, 20, 0, 0, 30, 0, 40))
        buffer.position(1)
        val plane = PreviewPlane(buffer, 5, 2)
        assertEquals(10, plane.sample(0, 0))
        assertEquals(20, plane.sample(1, 0))
        assertEquals(30, plane.sample(0, 1))
        assertEquals(40, plane.sample(1, 1))
    }

    @Test(expected = IllegalArgumentException::class)
    fun truncatedPlaneFailsInsteadOfInventingPixels() {
        PreviewPlane(ByteBuffer.allocate(1), 2, 1).sample(1, 1)
    }

    @Test
    fun oddPaddedSourceAcceptsExactLastActiveByteInEachPlane() {
        val y = ByteBuffer.allocate(14).apply { position(1) }
        val u = ByteBuffer.allocate(7)
        val v = ByteBuffer.allocate(8).apply { position(1) }
        val raster = source(PreviewPlane(y, 5, 1), PreviewPlane(u, 4, 2), PreviewPlane(v, 4, 2))
        raster.requireSource(3, 3)
        val pixels = raster.pixels(PreviewCrop(2, 2, 1, 1), PreviewSize(1, 1))
        assertEquals(1, pixels.size)
    }

    @Test(expected = IllegalArgumentException::class)
    fun planeSampleCannotAliasNextRowEvenWhenBufferContainsIt() {
        PreviewPlane(ByteBuffer.allocate(12), 4, 2).sample(2, 0)
    }

    @Test(expected = IllegalArgumentException::class)
    fun fullRasterCannotAliasFollowingRows() {
        PreviewPlane(ByteBuffer.allocate(100), 4, 2).requireRaster(3, 2)
    }

    @Test(expected = IllegalArgumentException::class)
    fun truncationOutsideSmallPreviewCropStillRejectsSource() {
        val y = PreviewPlane(ByteBuffer.allocate(8), 3, 1)
        val chroma = PreviewPlane(ByteBuffer.allocate(4), 2, 1)
        source(y, chroma, chroma).requireSource(3, 3)
    }

    @Test(expected = IllegalArgumentException::class)
    fun planeExtentUsesBufferLimitAndPositionRatherThanCapacity() {
        val buffer = ByteBuffer.allocate(32).apply { position(1); limit(9) }
        PreviewPlane(buffer, 3, 1).requireRaster(3, 3)
    }

    @Test(expected = IllegalArgumentException::class)
    fun oddSourceRequiresCeilingChromaExtent() {
        val y = PreviewPlane(ByteBuffer.allocate(9), 3, 1)
        val chroma = PreviewPlane(ByteBuffer.allocate(3), 2, 1)
        source(y, chroma, chroma).requireSource(3, 3)
    }

    @Test(expected = IllegalArgumentException::class)
    fun nonUnitLumaPixelStrideCannotRepresentYuv420() {
        val y = PreviewPlane(ByteBuffer.allocate(16), 4, 2)
        val chroma = PreviewPlane(ByteBuffer.allocate(4), 2, 1)
        source(y, chroma, chroma).requireSource(2, 2)
    }

    @Test(expected = IllegalArgumentException::class)
    fun unequalChromaRowStridesRejectSource() {
        val y = PreviewPlane(ByteBuffer.allocate(16), 4, 1)
        val u = PreviewPlane(ByteBuffer.allocate(8), 2, 1)
        val v = PreviewPlane(ByteBuffer.allocate(8), 3, 1)
        source(y, u, v).requireSource(4, 4)
    }

    @Test(expected = IllegalArgumentException::class)
    fun unequalChromaPixelStridesRejectSource() {
        val y = PreviewPlane(ByteBuffer.allocate(16), 4, 1)
        val u = PreviewPlane(ByteBuffer.allocate(8), 4, 1)
        val v = PreviewPlane(ByteBuffer.allocate(8), 4, 2)
        source(y, u, v).requireSource(4, 4)
    }

    private fun source(y: PreviewPlane, u: PreviewPlane, v: PreviewPlane): PreviewRaster =
        PreviewRaster(listOf(y, u, v), PreviewColor(0.299, 0.114, true))

    @Test
    fun decoderRangeNeverReportsDisplayFallbackAsMetadata() {
        assertEquals("full", reportedDecoderColorRange(MediaFormat.COLOR_RANGE_FULL))
        assertEquals("limited", reportedDecoderColorRange(MediaFormat.COLOR_RANGE_LIMITED))
        assertEquals("unknown", reportedDecoderColorRange(0))
        assertEquals("unknown", reportedDecoderColorRange(99))
    }

    @Test
    fun rendererSettingsPreserveFallbackAndReportedMatrix() {
        val fallback = PreviewRenderSettings.from(0, 0)
        assertEquals(mapOf("matrix" to "bt601", "matrixSource" to "fallback",
            "range" to "limited"), fallback.payload())
        val reported = PreviewRenderSettings.from(MediaFormat.COLOR_STANDARD_BT709,
            MediaFormat.COLOR_RANGE_FULL)
        assertEquals(mapOf("matrix" to "bt709", "matrixSource" to "reported",
            "range" to "full"), reported.payload())
        assertEquals(PreviewColor(0.2126, 0.0722, true).argb(100, 110, 130),
            reported.color().argb(100, 110, 130))
    }

    @Test
    fun neutralLimitedRangeMapsBlackAndWhite() {
        val color = PreviewColor(0.299, 0.114, false)
        assertEquals(0xff000000.toInt(), color.argb(16, 128, 128))
        assertEquals(0xffffffff.toInt(), color.argb(235, 128, 128))
    }

    @Test
    fun neutralFullRangeMapsBlackAndWhite() {
        val color = PreviewColor(0.2126, 0.0722, true)
        assertEquals(0xff000000.toInt(), color.argb(0, 128, 128))
        assertEquals(0xffffffff.toInt(), color.argb(255, 128, 128))
    }

    @Test
    fun cropUsesAbsoluteLumaAndSubsampledChromaCoordinates() {
        val luma = PreviewPlane(ByteBuffer.wrap(byteArrayOf(16, 16, 16, 235.toByte())), 2, 1)
        val chroma = PreviewPlane(ByteBuffer.wrap(byteArrayOf(128.toByte())), 1, 1)
        val raster = PreviewRaster(listOf(luma, chroma, chroma), PreviewColor(0.299, 0.114, false))
        val pixels = raster.pixels(PreviewCrop(1, 1, 1, 1), PreviewSize(1, 1))
        assertArrayEquals(intArrayOf(0xffffffff.toInt()), pixels)
    }

    @Test
    fun cropDecimationUsesInterleavedChroma() {
        val luma = PreviewPlane(ByteBuffer.wrap(ByteArray(8) { 100 }), 4, 1)
        val u = PreviewPlane(ByteBuffer.wrap(byteArrayOf(128.toByte(), 0, 90, 0)), 4, 2)
        val v = PreviewPlane(ByteBuffer.wrap(byteArrayOf(128.toByte(), 0, 240.toByte(), 0)), 4, 2)
        val color = PreviewColor(0.299, 0.114, false)
        val pixels = PreviewRaster(listOf(luma, u, v), color)
            .pixels(PreviewCrop(0, 0, 4, 2), PreviewSize(2, 1))
        assertArrayEquals(intArrayOf(color.argb(100, 128, 128), color.argb(100, 90, 240)), pixels)
    }

    @Test
    fun rotatesAsymmetricRasterClockwiseWithoutSecondBitmap() {
        val luma = PreviewPlane(ByteBuffer.wrap(byteArrayOf(10, 20, 30, 40, 50, 60)), 3, 1)
        val chroma = PreviewPlane(ByteBuffer.wrap(byteArrayOf(128.toByte(), 128.toByte())), 2, 1)
        val color = PreviewColor(0.299, 0.114, true)
        val raster = PreviewRaster(listOf(luma, chroma, chroma), color)
        val crop = PreviewCrop(0, 0, 3, 2)
        val size = PreviewSize(3, 2)
        assertArrayEquals(gray(40, 10, 50, 20, 60, 30), raster.pixels(crop, size, 90))
        assertArrayEquals(gray(60, 50, 40, 30, 20, 10), raster.pixels(crop, size, 180))
        assertArrayEquals(gray(30, 60, 20, 50, 10, 40), raster.pixels(crop, size, 270))
        assertEquals(PreviewSize(2, 3), PreviewRotation(size, 90).upright)
        assertEquals(size, PreviewRotation(size, 180).upright)
    }

    private fun gray(vararg values: Int): IntArray =
        values.map { (0xff shl 24) or (it shl 16) or (it shl 8) or it }.toIntArray()
}
