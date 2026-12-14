package net.dseelig.suzesolitaire.ui

import net.dseelig.suzesolitaire.game.Card
import net.dseelig.suzesolitaire.game.Spot
import net.dseelig.suzesolitaire.game.Table
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.random.Random

class TableLayoutTest {

    // Phones, foldables and tablets in both orientations, with their usual system bars and cutouts
    private val windows = listOf(
        "phone" to TableLayout(412f, 915f, Insets(top = 48f, bottom = 24f)),
        "phone landscape" to TableLayout(915f, 412f, Insets(left = 48f, top = 24f, bottom = 24f)),
        "small phone" to TableLayout(360f, 740f, Insets(top = 24f, bottom = 48f)),
        "small phone landscape" to TableLayout(740f, 360f, Insets(top = 24f, right = 48f)),
        "foldable cover" to TableLayout(344f, 882f, Insets(top = 40f, bottom = 24f)),
        "foldable unfolded" to TableLayout(841f, 701f, Insets(top = 32f, bottom = 24f)),
        "tablet" to TableLayout(800f, 1280f, Insets(top = 24f, bottom = 24f)),
        "tablet landscape" to TableLayout(1280f, 800f, Insets(top = 24f, bottom = 24f)),
    )

    @Test
    fun theSpreadOutDealShowsEveryCardsCornerOnTheTable() {
        for ((name, t) in windows) {
            for (count in listOf(2, 8, 20, 34)) {
                val boxes = (0 until count).map { t.spreadBox(it, count) }
                assertEquals("$name: it spreads from the deal's spot", t.outline(Spot.Deal), boxes[0])
                for ((under, over) in boxes.zipWithNext()) {
                    if (under.left == over.left) {
                        assertTrue("$name, $count cards: each corner shows", over.top - under.top >= t.cardHeight * 0.25f)
                    }
                    else {
                        // Side by side, or close enough that the corner of each column still shows
                        assertTrue("$name, $count cards: columns go right, corners showing", over.left - under.left >= t.cardWidth * 0.35f)
                    }
                }
                assertTrue("$name, $count cards: it stays on the table", boxes.all { it.bottom <= t.tableBottom + 0.01f && it.right <= t.width })
            }
        }
    }

    @Test
    fun theDeckGetsThinnerWithEveryDealToThePixel() {
        for (density in listOf(2f, 2.625f, 3f)) {
            val t = TableLayout(412f, 915f, Insets(top = 48f, bottom = 24f), density = density)
            val depth = { count: Int -> t.cardBox(Spot.Deck, 0, count).top - t.cardBox(Spot.Deck, count - 1, count).top }
            val depths = (34 downTo 1 step 3).map { depth(it) }
            assertTrue("$density: $depths", depths.zipWithNext().all { (a, b) -> a > b })
            assertTrue("$density: on whole pixels", depths.all { abs(it * density - (it * density).roundToInt()) < 0.001f })
            // The cards' edges show every other pixel down from the top card's, the bottom card's anywhere below
            val top = t.cardBox(Spot.Deck, 33, 34).top
            val edges = (1 until 34).map { (t.cardBox(Spot.Deck, it, 34).top - top) * density }.map { it.roundToInt() }.toSet().sorted()
            assertEquals("$density", (0 until edges.size).map { it * 2 }, edges)
        }
    }

    @Test
    fun theDeckLooksAsThickAsItIs() {
        for ((name, t) in windows) {
            val depth = { count: Int -> t.cardBox(Spot.Deck, 0, count).top - t.cardBox(Spot.Deck, count - 1, count).top }
            assertEquals("$name: the bottom card sits on the deck's spot", t.outline(Spot.Deck), t.cardBox(Spot.Deck, 0, 34))
            assertEquals("$name: one card has no layers", 0f, depth(1))
            assertTrue("$name: 34 cards look thicker than 8", depth(34) > depth(8) && depth(8) > 0f)
            assertTrue("$name: it doesn't grow past a full deck", depth(50) == depth(34))
            val top = t.cardBox(Spot.Deck, 33, 34)
            assertEquals("$name: the layers go as far left as up", depth(34), t.outline(Spot.Deck).left - top.left, 0.01f)
            assertEquals("$name: the stack takes in its top card", top.top, t.stackBox(Spot.Deck, 34).top)
            assertEquals("$name: the stack takes in its top card", top.left, t.stackBox(Spot.Deck, 34).left)
            assertTrue("$name: the full deck stays on screen", top.left >= 0f && top.top >= 0f)
            for (spot in listOf(Spot.Blind, Spot.Deal) + (0 until 4).map { Spot.lower(it) }) {
                assertFalse("$name: the full deck runs into $spot", t.stackBox(Spot.Deck, 34).intersects(t.outline(spot)))
            }
        }
    }

    @Test
    fun onlyTheDecksTopCardShowsItsBack() {
        val table = Table.deal(Card.all.shuffled(Random(3)))
        val deck = Placement.place(table, windows[0].second).filter { it.spot == Spot.Deck }
        assertEquals(34, deck.size)
        // The rest show their paper edges, the ones between the top and bottom cards outlined faintly
        assertEquals(listOf(true), deck.filter { !it.covered }.map { it.index == deck.lastIndex && !it.layer })
        assertEquals((1 until deck.lastIndex).toList(), deck.filter { it.layer }.map { it.index })
        assertEquals(listOf(deck.lastIndex), deck.filter { it.overLayers }.map { it.index })
    }

    @Test
    fun cafeRacersCoveredCardsShowOnlyTheirBarePaper() {
        val table = Table.deal(Card.all.shuffled(Random(3)))
        val bareTop = CardFaces.Racer.bareTop!!
        for ((name, t) in windows) {
            val racer = TableLayout(t.width, t.height, t.insets, density = 2.625f, bareTop = bareTop)
            for (spot in listOf(Spot.Blind, Spot.Deal)) {
                val slice = racer.slice(spot, 12)
                assertTrue("$name: $spot $slice", slice > 0f && slice <= racer.cardHeight * bareTop)
            }
            // They show their faces, but the deck's cards still show their paper edges
            val placed = Placement.place(table, racer)
            assertTrue(name, placed.filter { it.spot == Spot.Blind }.none { it.covered })
            assertEquals(name, 33, placed.count { it.spot == Spot.Deck && it.covered })
            // Other faces fan them as before, showing their faces too
            assertEquals(name, TableLayout.FANNED_SLICE, TableLayout(t.width, t.height, t.insets).slice(Spot.Blind, 12), 0f)
            assertTrue(name, Placement.place(table, TableLayout(t.width, t.height, t.insets)).filter { it.spot == Spot.Blind }.none { it.covered })
        }
    }

    @Test
    fun aCardLiftedOffTheBlindLeavesTheOneUnderCastingItsShadow() {
        val table = Table.deal(Card.all.shuffled(Random(3)))
        val blind = table.cards(Spot.Blind)
        val under = Placement.place(table, windows[0].second, Spot.Blind to blind.lastIndex).single { it.spot == Spot.Blind && it.index == blind.lastIndex - 1 }
        assertTrue(under.shadowed)
        assertFalse(Placement.place(table, windows[0].second).single { it.spot == Spot.Blind && it.index == blind.lastIndex - 1 }.shadowed)
    }

    @Test
    fun windowSizeChoosesLayout() {
        assertFalse(TableLayout(412f, 915f).roomy)
        assertFalse("a phone on its side", TableLayout(915f, 412f).roomy)
        assertTrue(TableLayout(800f, 1280f).roomy)
        assertTrue("an unfolded foldable", TableLayout(841f, 701f).roomy)
        assertEquals(48f, TableLayout(412f, 915f).buttonSize)
        assertEquals(56f, TableLayout(800f, 1280f).buttonSize)
    }

    @Test
    fun buttonsKeepToTheCorners() {
        for ((name, t) in windows) {
            assertTrue(name, t.newGame.left < t.width / 4 && t.newGame.top < t.height / 4)
            assertTrue(name, t.undo.right > t.width * 3 / 4 && t.undo.top == t.newGame.top)
            assertEquals("$name: the menu is under Undo", t.undo.right, t.menu.right)
            assertTrue(name, t.menu.top > t.height * 3 / 4)
            assertTrue("$name: clear of the status bar", t.newGame.top >= t.insets.top)
            assertTrue("$name: clear of the navigation bar", t.menu.bottom <= t.height - t.insets.bottom)
            assertTrue("$name: clear of a side cutout", t.newGame.left >= t.insets.left && t.undo.right <= t.width - t.insets.right)
            assertEquals(name, t.score.centerY, t.menu.centerY, 0.01f)
            assertTrue("$name: the score stops before the menu button", t.score.right < t.menu.left)
        }
    }

    @Test
    fun tableFitsOnScreenAndClearsTheButtons() {
        for ((name, t) in windows) {
            for (spot in Spot.all) {
                val outline = t.outline(spot)
                assertTrue("$name: $spot is on screen", outline.left >= 0 && outline.right <= t.width && outline.top >= 0)
                for (button in listOf(t.newGame, t.undo, t.menu)) {
                    assertFalse("$name: $spot overlaps a button", outline.intersects(button))
                }
                assertFalse("$name: $spot overlaps the score", outline.intersects(t.score))
            }
            // The cards fill most of the width, so they don't float in empty felt
            val left = Spot.all.minOf { t.outline(it).left }
            val right = Spot.all.maxOf { t.outline(it).right }
            assertTrue("$name uses the width", right - left > (if (t.landscape) 0.5f else 0.8f) * t.width)
        }
    }

    @Test
    fun stacksDontOverlapEachOther() {
        for ((name, t) in windows) {
            val outlines = Spot.all.map { it to t.outline(it) }
            for ((a, boxA) in outlines) {
                for ((b, boxB) in outlines) {
                    if (a != b) {
                        assertFalse("$name: $a and $b", boxA.intersects(boxB))
                    }
                }
            }
        }
    }

    @Test
    fun upperStacksClearLowerStacks() {
        for ((name, t) in windows) {
            for (i in 0 until 4) {
                val upper = t.stackBox(Spot.upper(i), 13)
                assertTrue("$name: upper stack ${i + 1}", upper.bottom <= t.outline(Spot.lower(i)).top)
            }
            assertTrue("$name: the blind fanned out", t.stackBox(Spot.Blind, 13).bottom <= t.outline(Spot.Deck).top || t.landscape)
        }
    }

    @Test
    fun longStacksSqueezeAboveTheBottom() {
        for ((name, t) in windows) {
            // A full run, King down to Ace
            val long = t.stackBox(Spot.lower(0), 13)
            // In a phone's landscape the lower stacks run down beside the menu button, to the bottom of the screen
            val bottom = if (t.landscape && !t.roomy) t.height - t.insets.bottom else t.tableBottom
            assertTrue("$name: ${long.bottom} vs $bottom", long.bottom <= bottom + 0.5f)
            assertFalse("$name: a long stack runs into the menu button", long.intersects(t.menu))
            val blind = t.stackBox(Spot.Blind, 13)
            assertTrue("$name: the blind stays clear of the banner", blind.bottom <= t.banner(t.bannerMaxWidth).top)
            assertTrue(name, t.slice(Spot.lower(0), 2) >= t.slice(Spot.lower(0), 13))
        }
    }

    @Test
    fun bannersSitAboveOrBesideTheScore() {
        for ((name, t) in windows) {
            val banner = t.banner(minOf(300f, t.bannerMaxWidth))
            assertFalse("$name: banner over the menu button", banner.intersects(t.menu))
            assertFalse("$name: banner over the score", banner.intersects(t.score))
            if (t.landscape && t.roomy) {
                assertEquals("$name: banner level with the menu button", t.menu.centerY, banner.centerY, 0.01f)
                assertTrue("$name: banner beside the score", banner.left > t.score.right)
            }
            else {
                assertTrue(name, banner.bottom <= t.menu.top)
            }
            for (spot in Spot.all) {
                assertFalse("$name: banner over $spot", banner.intersects(t.outline(spot)))
            }
            if (!t.landscape) {
                assertTrue("$name: banner over the cards' room", banner.top >= t.tableBottom)
            }
        }
    }
}
