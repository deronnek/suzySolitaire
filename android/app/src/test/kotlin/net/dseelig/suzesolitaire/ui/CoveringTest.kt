package net.dseelig.suzesolitaire.ui

import androidx.compose.ui.geometry.Offset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CoveringTest {

    private fun corners(left: Float, top: Float) = listOf(Offset(left, top), Offset(left + 10, top), Offset(left + 10, top + 14), Offset(left, top + 14))

    // Whether point is inside the convex polygon, its corners all turning the same way
    private fun inside(hull: List<Offset>, point: Offset) = hull.indices.map { i ->
        val a = hull[i]
        val b = hull[(i + 1) % hull.size]
        (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x)
    }.let { sides -> sides.all { it >= 0 } || sides.all { it <= 0 } }

    @Test
    fun aCardPassingOverAnotherCoversAllItsPassedOver() {
        // Down from above, onto the card's middle: its top, gone by, was covered; below where it is, not yet
        val down = Covering.hull(corners(0f, -20f) + corners(0f, 3f))
        assertEquals(4, down.size)
        assertTrue(inside(down, Offset(5f, 1f)))
        assertFalse(inside(down, Offset(5f, 18f)))
        // In from the side and down a little, as from a deck beside the deal: its slanting path's edges
        val across = Covering.hull(corners(-30f, 0f) + corners(0f, 3f))
        assertEquals(6, across.size)
        assertTrue(inside(across, Offset(-10f, 2f)))
        assertFalse(inside(across, Offset(-29f, 16f)))
        assertFalse(inside(across, Offset(9f, 1f)))
    }
}
