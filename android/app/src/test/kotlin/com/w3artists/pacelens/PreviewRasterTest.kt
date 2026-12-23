package com.w3artists.pacelens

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
}
