package net.dseelig.suzesolitaire.ui

import net.dseelig.suzesolitaire.game.Card
import net.dseelig.suzesolitaire.game.Pile
import net.dseelig.suzesolitaire.game.Spot
import net.dseelig.suzesolitaire.game.Suit
import net.dseelig.suzesolitaire.game.Table
import net.dseelig.suzesolitaire.game.Variant
import kotlin.math.max
import kotlin.math.min

// Where a card is drawn, and how
data class Placed(
    val card: Card,
    val spot: Spot,
    val index: Int,
    val box: Box,
    // Drawing order: later stacks and higher cards on top
    val z: Float,
    val faceUp: Boolean,
    // A card under the top of the blind or deal shows a blank face, so its fanned edge doesn't give away what it is, and
    // one under the top of the deck shows only its paper edge, whatever's printed on its back
    val covered: Boolean,
    // Overlapping shadows add up, so stacks whose cards sit close together only shadow the cards that outline them
    val shadowed: Boolean,
    // A card between the deck's top and bottom ones, whose edge shows as a layer of the deck, outlined faintly
    val layer: Boolean = false,
    // The deck's top card over its layers, outlined more lightly than the other cards
    val overLayers: Boolean = false,
)

object Placement {

    // Every card's place on the table.  lifted is the card being dragged off the blind or deal, which shows the card
    // under it, and its whole shadow, as it will be once the move is made.  With spread, the deal is spread out over the table, every card showing.
    fun place(table: Table, layout: TableLayout, lifted: Pair<Spot, Int>? = null, spread: Boolean = false): List<Placed> =
        table.spots.flatMapIndexed { spotNumber, spot ->
            val cards = table.cards(spot)
            val hidden = table.hiddenIn(spot)
            val closeTogether = spot.pile == Pile.Deck || layout.slice(spot, cards.size, hidden) < 12f
            val spreadOut = spread && spot == Spot.Deal
            cards.mapIndexed { i, card ->
                val top = i == cards.lastIndex
                val uncovered = lifted != null && lifted.first == spot && i == lifted.second - 1
                if (spreadOut) {
                    // Over the stacks it spreads across
                    return@mapIndexed Placed(card, spot, i, layout.spreadBox(i, cards.size), z = 10_000f + i, faceUp = true,
                        covered = false, shadowed = true)
                }
                Placed(
                    card = card,
                    spot = spot,
                    index = i,
                    box = layout.cardBox(spot, i, cards.size, hidden),
                    z = spotNumber * 100f + i,
                    faceUp = table.isFaceUp(spot, i),
                    // A squared deal, as in Klondike, shows nothing of the cards under its top one, so they keep
                    // their faces, and cards dealt over them just cover them
                    covered = (spot.pile == Pile.Deck || (spot.pile == Pile.Blind || spot.pile == Pile.Deal) && layout.slice(spot, cards.size, hidden) > 0f) &&
                        !top && !uncovered,
                    shadowed = !closeTogether || top || uncovered || i == 0 || i == hidden,
                    layer = spot.pile == Pile.Deck && i > 0 && !top,
                    overLayers = spot.pile == Pile.Deck && top && i > 0,
                )
            }
        }

    // After a win: the four suits in rows across the table, each fanned to fit the width, as the iOS app's victory lap
    // lays them out.  The other games show their upper stacks as they are, Spider's eight two to a row.
    fun victory(table: Table, layout: TableLayout): List<Placed> {
        val rows = if (table.variant == Variant.Suze) Suit.entries.map { suit -> (1..13).map { Card.of(it, suit) } }
                   else table.upper.chunked(max(1, table.upper.size / 4)).map { it.flatten() }
        val w = layout.cardWidth
        val h = layout.cardHeight
        val left = max(16f, layout.insets.left + 8f)
        val right = layout.width - max(16f, layout.insets.right + 8f)
        val rowGap = min(h + 8f, (layout.menu.top - layout.undo.bottom - h - 16f) / max(1, rows.size - 1))
        val top = layout.undo.bottom + 8f + max(0f, (layout.menu.top - layout.undo.bottom - 16f - (rows.size - 1) * rowGap - h) / 2f)
        return rows.flatMapIndexed { row, cards ->
            val step = min(w * 0.735f, (right - left - w) / max(1, cards.size - 1))
            val rowWidth = w + (cards.size - 1) * step
            cards.mapIndexed { i, card ->
                Placed(card, Spot.upper(row), i, Box(left + (right - left - rowWidth) / 2 + i * step, top + row * rowGap, w, h),
                    z = row * 100f + i, faceUp = true, covered = false, shadowed = true)
            }
        }
    }
}
