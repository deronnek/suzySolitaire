package net.dseelig.suzesolitaire.game

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.random.Random

class WinnableDealsTest {

    private val kinds = listOf("theory", "cunning")
    // Klondike's, dealing one or three at a time
    private val klondikeKinds = listOf(1, 3).flatMap { draw -> listOf("theory", "cunning").map { Triple("klondike${draw}_$it", draw, it) } }

    private fun text(kind: String) = generateSequence(File("").absoluteFile) { it.parentFile }
        .map { File(it, "app/src/main/res/raw/deals_$kind.txt") }.first { it.exists() }.readText()
    private fun lines(kind: String) = text(kind).lines().filter { it.isNotBlank() }

    // Each deal with the moves scripts/winnable-deals.py won it with: D deals, and card>U or card>L<i> moves a card up
    // or to a lower stack
    private fun solutions(kind: String) =
        javaClass.classLoader!!.getResource("solutions_$kind.txt")!!.readText().lines().filter { it.isNotBlank() }

    @Test
    fun everyDealIsAWholeDeck() {
        for (kind in kinds) {
            assertTrue(kind, lines(kind).size > 1000)
            for (line in lines(kind)) {
                assertEquals(line, 52, WinnableDeals.decode(line).toSet().size)
            }
        }
        // Those a player won without peeking can be won in theory too, so there are fewer of them
        assertTrue(lines("cunning").size < lines("theory").size)
        for ((kind, _, _) in klondikeKinds) {
            assertTrue(kind, lines(kind).size > 500)
            for (line in lines(kind)) {
                assertEquals(line, 52, WinnableDeals.decode(line).toSet().size)
            }
        }
    }

    @Test
    fun eachDealingPicksItsGamesList() {
        assertEquals("theory", Dealing.Theory.list(Variant.Suze, 3))
        assertEquals("klondike1_cunning", Dealing.Cunning.list(Variant.Klondike, 1))
        assertEquals("klondike3_theory", Dealing.Theory.list(Variant.Klondike, 3))
        assertEquals(null, Dealing.Random.list(Variant.Klondike, 1))
        assertEquals(null, Dealing.Theory.list(Variant.Spider, 1))
        assertEquals(null, Dealing.Cunning.list(Variant.FreeCell, 1))
    }

    @Test
    fun theFoundMovesWinUnderTheAppsRules() {
        for (kind in kinds) {
            playThrough(lines(kind), solutions(kind))
        }
        for ((kind, draw, _) in klondikeKinds) {
            playThrough(lines(kind), solutions(kind), klondikeDraw = draw)
        }
    }

    // Plays each solution through, as found and as New Game may turn and swap it: in Klondike (dealing klondikeDraw at a
    // time) only swapping suits
    private fun playThrough(lines: List<String>, solutions: List<String>, klondikeDraw: Int? = null) {
        assertEquals(100, solutions.size)
        solutions.forEachIndexed { i, solution ->
            val (deal, moves) = solution.split(" | ")
            assertEquals(lines[i], deal.split(" ").joinToString("") { WinnableDeals.LETTERS[it.toInt()].toString() })
            // As found, and turned round and swapped as New Game may deal it
            for ((shift, swap) in listOf(0 to 0, (if (klondikeDraw == null) i % 13 else 0) to i % 8)) {
                val relabel = { id: String -> WinnableDeals.relabel(Card(id.toInt()), shift, swap) }
                val cards = deal.split(" ").map(relabel)
                var table = if (klondikeDraw == null) Table.deal(cards) else Table.klondike(cards, klondikeDraw)
                for (move in moves.split(" ")) {
                    if (move == "D") {
                        table = table.dealt()
                        continue
                    }
                    val card = relabel(move.substringBefore(">"))
                    val from = table.spotOf(card)
                    val index = table.cards(from).indexOf(card)
                    val dest = move.substringAfter(">")
                    val to = if (dest == "U") Spot.uppers.firstOrNull { table.canMove(from, index, it) } else Spot.lower(dest.drop(1).toInt())
                    assertTrue("deal $i, $move", to != null && table.canMove(from, index, to))
                    table = table.move(from, index, to!!)
                }
                assertTrue("deal $i", table.isWon)
            }
        }
    }

    @Test
    fun relabellingKeepsColorsAndRanksInStep() {
        // As the iOS app does (testRelabellingMatchesTheAndroidApp)
        assertEquals(Card.of(2, Suit.Diamonds), WinnableDeals.relabel(Card.of(1, Suit.Clubs), 1, 4))
        assertEquals(Card.of(1, Suit.Diamonds), WinnableDeals.relabel(Card.of(13, Suit.Hearts), 1, 2))
        for (swap in 0 until 8) {
            for (shift in 0 until 13) {
                val cards = Card.all.map { WinnableDeals.relabel(it, shift, swap) }
                assertEquals(52, cards.toSet().size)
                for ((a, b) in Card.all.zip(cards)) {
                    assertEquals((a.rank - 1 + shift) % 13 + 1, b.rank)
                    // Cards of a color stay together, and of a suit
                    assertEquals(a.isRed != (swap and 4 != 0), b.isRed)
                    assertTrue(Card.all.filter { it.suit == a.suit }.all { WinnableDeals.relabel(it, shift, swap).suit == b.suit })
                }
            }
        }
    }

    @Test
    fun klondikesNewGameDealsOneOfItsListSwapped() {
        for ((kind, draw, _) in klondikeKinds) {
            val lines = lines(kind)
            val deals = WinnableDeals.parse(text(kind), turnsRanks = false)
            val session = Session(Game(Table.deal(Variant.Klondike, Random(1), draw = draw), score = 0, wins = 0, losses = 0))
            session.newGame(Random(2), winnable = deals, draw = draw)
            val table = session.table
            assertEquals(Table.klondike(deals.shuffled(Random(2)), draw), table)
            val variants = lines.flatMap { line -> (0 until 8).map { Table.klondike(WinnableDeals.variant(line, 0, it), draw) } }
            assertTrue(kind, table in variants)
        }
    }

    @Test
    fun newGameDealsOneOfThem() {
        val lines = lines("cunning")
        val deals = WinnableDeals.parse(text("cunning"))
        val session = Session(Game.first(Random(1)))
        session.newGame(Random(2), winnable = deals)
        val table = session.table
        val dealt = Table.deal(deals.shuffled(Random(2)))
        assertEquals(dealt, table)
        // Some turning and swapping of one of the lines
        val variants = lines.flatMap { line -> (0 until 13).flatMap { shift -> (0 until 8).map { Table.deal(WinnableDeals.variant(line, shift, it)) } } }
        assertTrue(table in variants)
    }
}
