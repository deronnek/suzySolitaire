package net.dseelig.suzesolitaire.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.AnimationVector1D
import androidx.compose.animation.core.AnimationVector2D
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import net.dseelig.suzesolitaire.game.Card
import kotlin.math.abs
import kotlin.math.cos

// A card covered by cards dealt over it goes blank only where they've passed over it, as they pass (see TableScreen)
object Covering {

    // A card's covering: whether it's blank all over, as a card covered before the cards over it last moved, or only
    // where they've swept over it so far, as one they've just been dealt over
    class State(var covered: Boolean) {
        var whole = covered
        val swept = Path()
        val from = HashMap<Card, List<Offset>>()

        fun update(covered: Boolean) {
            if (covered != this.covered) {
                this.covered = covered
                whole = false
                swept.reset()
                from.clear()
            }
        }
    }

    // Adds what each of the cards over a covered card at at covers now, and covered on its way from where it was last
    // drawn, to swept, in the covered card's pixels, narrowing as they turn over.  Whether any of them is still on its
    // way; once they're all down, the whole card is blank.
    fun sweep(swept: Path, from: HashMap<Card, List<Offset>>, at: Offset, over: List<Placed>,
              anims: Map<Card, Animatable<Offset, AnimationVector2D>>, turns: Map<Card, Animatable<Float, AnimationVector1D>>,
              density: Float): Boolean {
        var moving = false
        for (p in over) {
            val now = anims[p.card]?.value ?: continue
            if (now == Offset(p.box.left, p.box.top)) {
                continue
            }
            moving = true
            val turned = turns[p.card]?.value ?: 0f
            val width = p.box.width * abs(cos(Math.toRadians(turned.toDouble()))).toFloat()
            val left = (now.x - at.x + (p.box.width - width) / 2) * density
            val top = (now.y - at.y) * density
            val right = left + width * density
            val bottom = top + p.box.height * density
            val quad = listOf(Offset(left, top), Offset(right, top), Offset(right, bottom), Offset(left, bottom))
            val hull = hull(quad + from[p.card].orEmpty())
            from[p.card] = quad
            if (hull.size > 2) {
                swept.moveTo(hull[0].x, hull[0].y)
                hull.drop(1).forEach { swept.lineTo(it.x, it.y) }
                swept.close()
            }
        }
        return moving
    }

    // The convex hull of points, all turning the same way, so overlapping hulls fill as one
    fun hull(points: List<Offset>): List<Offset> {
        val sorted = points.sortedWith(compareBy({ it.x }, { it.y }))
        if (sorted.size < 3) {
            return sorted
        }
        fun cross(o: Offset, a: Offset, b: Offset) = (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        val lower = ArrayList<Offset>()
        for (p in sorted) {
            while (lower.size >= 2 && cross(lower[lower.size - 2], lower[lower.size - 1], p) <= 0) lower.removeAt(lower.size - 1)
            lower.add(p)
        }
        val upper = ArrayList<Offset>()
        for (p in sorted.asReversed()) {
            while (upper.size >= 2 && cross(upper[upper.size - 2], upper[upper.size - 1], p) <= 0) upper.removeAt(upper.size - 1)
            upper.add(p)
        }
        return lower.dropLast(1) + upper.dropLast(1)
    }
}
