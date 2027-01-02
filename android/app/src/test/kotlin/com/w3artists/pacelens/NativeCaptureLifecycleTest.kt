package com.w3artists.pacelens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NativeCaptureLifecycleTest {
    @Test
    fun onlyRequestedDrainEnablesPublication() {
        val life = NativeCaptureLifecycle()
        assertTrue(life.begin())
        assertTrue(life.opened())
        assertTrue(life.started())
        assertFalse(life.drained())
        assertFalse(life.publish)
        assertTrue(life.stop())
        assertTrue(life.drained())
        assertTrue(life.publish)
        assertTrue(life.complete())
        assertFalse(life.complete())
    }

    @Test
    fun abortDuringOpeningRejectsLateCallbacks() {
        val life = NativeCaptureLifecycle()
        assertTrue(life.begin())
        assertTrue(life.abort())
        assertFalse(life.opened())
        assertFalse(life.started())
        assertFalse(life.stop())
        assertFalse(life.drained())
        assertFalse(life.publish)
        assertTrue(life.complete())
        assertEquals(NativeCaptureLifecycle.Phase.DONE, life.phase)
    }

    @Test
    fun failureDuringCloseRevokesPublication() {
        val life = NativeCaptureLifecycle()
        life.begin()
        life.opened()
        life.started()
        life.stop()
        life.drained()
        assertTrue(life.publish)
        assertFalse(life.abort())
        assertFalse(life.publish)
        assertTrue(life.complete())
        assertFalse(life.abort())
    }

    @Test
    fun duplicateAndOutOfOrderTransitionsCannotPublish() {
        val life = NativeCaptureLifecycle()
        assertFalse(life.started())
        assertFalse(life.complete())
        assertTrue(life.begin())
        assertFalse(life.begin())
        assertTrue(life.opened())
        assertFalse(life.opened())
        assertTrue(life.abort())
        assertFalse(life.drained())
        assertFalse(life.publish)
        assertTrue(life.complete())
    }
}
