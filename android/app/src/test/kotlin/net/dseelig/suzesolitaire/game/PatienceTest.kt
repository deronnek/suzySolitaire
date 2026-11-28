package net.dseelig.suzesolitaire.game

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.random.Random

class PatienceTest {

    private fun card(rank: Int, suit: Suit, copy: Int = 0) = Card.of(rank, suit, copy)

    // A Klondike table with the given columns, all face up, and every other card in the deck
    private fun klondike(vararg lower: List<Card>, upper: List<List<Card>> = List(4) { emptyList() }, deal: List<Card> = emptyList()): Table {
        val used = (lower.toList() + upper).flatten() + deal
        val columns = lower.toList() + List(7 - lower.size) { emptyList() }
        return Table(emptyList(), Card.all - used.toSet(), deal, upper, columns, 1, Variant.Klondike, hidden = List(7) { 0 })
    }

    @Test
    fun dealsEachGame() {
        val klondike = Table.deal(Variant.Klondike, Random(1))
        assertEquals((1..7).toList(), klondike.lower.map { it.size })
        assertEquals((0..6).toList(), klondike.hidden)
        assertEquals(24, klondike.deck.size)
        assertTrue(klondike.isValid)

        val freeCell = Table.deal(Variant.FreeCell, Random(1))
        assertEquals(listOf(7, 7, 7, 7, 6, 6, 6, 6), freeCell.lower.map { it.size })
        assertEquals(4, freeCell.cells.size)
        assertTrue(freeCell.deck.isEmpty())
        assertTrue(freeCell.isValid)

        for (suits in listOf(1, 2, 4)) {
            val spider = Table.deal(Variant.Spider, Random(1), suits)
            assertEquals(listOf(6, 6, 6, 6, 5, 5, 5, 5, 5, 5), spider.lower.map { it.size })
            assertEquals(spider.lower.map { it.size - 1 }, spider.hidden)
            assertEquals(50, spider.deck.size)
            assertEquals(8, spider.upper.size)
            assertEquals(suits, spider.spots.flatMap(spider::cards).map { it.suit }.toSet().size)
            assertTrue(spider.isValid)
        }
    }

    @Test
    fun klondikeColumnsBuildDownInAlternatingColorsAndOnlyAKingFillsAGap() {
        val table = klondike(listOf(card(8, Suit.Spades)), listOf(card(7, Suit.Hearts)), listOf(card(7, Suit.Clubs)), listOf(card(13, Suit.Hearts)))
        assertTrue(table.canMove(Spot.lower(1), 0, Spot.lower(0)))
        assertFalse(table.canMove(Spot.lower(2), 0, Spot.lower(0)))
        // Column 5 is empty: only the King
        assertTrue(table.canMove(Spot.lower(3), 0, Spot.lower(5)))
        assertFalse(table.canMove(Spot.lower(1), 0, Spot.lower(5)))
        // No going round from Ace to King
        assertFalse(klondike(listOf(card(1, Suit.Spades)), listOf(card(13, Suit.Hearts))).canMove(Spot.lower(1), 0, Spot.lower(0)))
    }

    @Test
    fun klondikeFoundationsStartWithAnAceAndAFaceDownCardTurnsOver() {
        val table = Table.deal(Variant.Klondike, Random(3))
        val column = Spot.lower(6)
        val top = table.cards(column).last()
        val moved = table.copy(upper = listOf(Card.all.filter { it.suit == top.suit && it.rank < top.rank }.sortedBy { it.rank }) + List(3) { emptyList() })
        // Not a valid table any more, but enough to put the top card up
        if (top.rank == 1) {
            assertTrue(table.canMove(column, 6, Spot.upper(0)))
        }
        val after = moved.move(column, 6, Spot.upper(0))
        assertEquals(5, after.hidden[6])
        assertTrue(after.isFaceUp(column, 5))
        assertFalse(after.isFaceUp(column, 4))
    }

    @Test
    fun klondikeDealsOneCardAndTurnsTheDealBackOver() {
        var table = Table.deal(Variant.Klondike, Random(4))
        val first = table.deck.last()
        table = table.dealt()
        assertEquals(listOf(first), table.deal)
        repeat(23) { table = table.dealt() }
        assertTrue(table.deck.isEmpty())
        assertEquals(24, table.deal.size)
        table = table.dealt()
        assertEquals(24, table.deck.size)
        assertEquals(first, table.deck.last())
    }

    @Test
    fun klondikeCanDealThreeAtATime() {
        var table = Table.deal(Variant.Klondike, Random(4), draw = 3)
        val top3 = table.deck.takeLast(3)
        table = table.dealt()
        // The deck's top card goes down first, so the third is on top
        assertEquals(top3.reversed(), table.deal)
        repeat(7) { table = table.dealt() }
        assertTrue(table.deck.isEmpty())
        assertEquals(24, table.deal.size)
        assertEquals(Table.deal(Variant.Klondike, Random(4), draw = 3).deck, table.dealt().deck)
        val saved = SavedGame.decode(SavedGame.encode(Game(table, 0, 0, 0), autoMoves = false))!!
        assertEquals(3, saved.game!!.table.draw)
        // A new game keeps the draw unless told otherwise
        val session = Session(Game(table, 0, 0, 0))
        session.newGame(Random(5))
        assertEquals(3, session.table.draw)
        session.newGame(Random(6), draw = 1)
        assertEquals(1, session.table.draw)
    }

    @Test
    fun freeCellMovesOnlyAsManyCardsAsItsCellsAndGapsCouldCarry() {
        // A run of five from the Jack down onto a black Queen, with every cell full and no gaps: only one card may go
        val run = listOf(card(11, Suit.Hearts), card(10, Suit.Spades), card(9, Suit.Hearts), card(8, Suit.Spades), card(7, Suit.Hearts))
        val queen = card(12, Suit.Clubs)
        val cellCards = listOf(card(2, Suit.Clubs), card(3, Suit.Clubs), card(4, Suit.Clubs), card(5, Suit.Clubs))
        val rest = Card.all - (run + queen + cellCards).toSet()
        val lower = listOf(run, listOf(queen)) + rest.chunked(7).let { it + List(6 - it.size) { emptyList() } }
        val full = Table(emptyList(), emptyList(), emptyList(), List(4) { emptyList() }, lower, 1, Variant.FreeCell,
                         cells = cellCards.map { listOf(it) }, hidden = List(8) { 0 })
        assertTrue(full.isValid)
        assertEquals(1, full.freeCellCapacity(Spot.lower(1)))
        assertFalse(full.canMove(Spot.lower(0), 0, Spot.lower(1)))
        // Four free cells carry five
        val open = full.copy(cells = List(4) { emptyList() }, lower = lower.mapIndexed { i, s -> if (i == 2) s + cellCards else s })
        assertEquals(5, open.freeCellCapacity(Spot.lower(1)))
        assertTrue(open.canMove(Spot.lower(0), 0, Spot.lower(1)))
        // Any card to an empty cell, and only one
        assertTrue(open.canMove(Spot.lower(0), 4, Spot.cell(0)))
        assertFalse(open.canMove(Spot.lower(0), 3, Spot.cell(0)))
    }

    @Test
    fun spiderMovesOnlyRunsOfOneSuitAndPutsUpAWholeRun() {
        // A King to Two of Spades, and an Ace of Spades to finish it
        val run = (13 downTo 2).map { card(it, Suit.Spades) }
        val ace = card(1, Suit.Spades)
        val rest = spiderDeck(4) - (run + ace).toSet()
        val lower = listOf(run, listOf(ace)) + rest.take(40).chunked(5)
        val table = Table(emptyList(), rest.drop(40), emptyList(), List(8) { emptyList() }, lower, 1, Variant.Spider,
                          hidden = List(10) { 0 })
        assertTrue(table.isValid)
        val after = table.move(Spot.lower(1), 0, Spot.lower(0))
        assertTrue(after.lower[0].isEmpty())
        assertEquals((1..13).toList(), after.upper[0].map { it.rank })
        assertTrue(after.isValid)
        // A run of mixed suits doesn't move together, though it builds down
        val mixed = table.with(Spot.lower(2), listOf(card(9, Suit.Hearts), card(8, Suit.Clubs)))
        assertTrue(mixed.isRun(Spot.lower(2), 1))
        assertFalse(mixed.isRun(Spot.lower(2), 0))
    }

    @Test
    fun spiderDealsACardOntoEveryColumnButNotWithAGap() {
        val table = Table.deal(Variant.Spider, Random(5), 1)
        val dealt = table.dealt()
        assertEquals(table.lower.map { it.size + 1 }, dealt.lower.map { it.size })
        assertEquals(40, dealt.deck.size)
        assertTrue(dealt.lower.indices.all { dealt.isFaceUp(Spot.lower(it), dealt.lower[it].lastIndex) })
        val gap = table.copy(lower = table.lower.mapIndexed { i, s -> if (i == 0) emptyList() else s })
        assertFalse(gap.canDeal)
        assertEquals(gap, gap.dealt())
    }

    @Test
    fun aKlondikeTableWithEveryCardShowingFinishesItself() {
        // Each suit's cards in a column, King at the bottom, all face up, and nothing in the deck
        val lower = Suit.entries.map { suit -> (13 downTo 1).map { card(it, suit) } } + List(3) { emptyList() }
        val table = Table(emptyList(), emptyList(), emptyList(), List(4) { emptyList() }, lower, 1, Variant.Klondike, hidden = List(7) { 0 })
        assertTrue(table.winIsCertain)
        assertFalse(table.copy(hidden = listOf(1) + List(6) { 0 }).winIsCertain)
    }

    @Test
    fun savedGamesComeBackAsTheyWere() {
        for (variant in listOf(Variant.Klondike, Variant.FreeCell, Variant.Spider)) {
            var table = Table.deal(variant, Random(7), 2)
            if (table.canDeal) {
                table = table.dealt()
            }
            val game = Game(table, score = 0, wins = 2, losses = 1)
            val loaded = SavedGame.decode(SavedGame.encode(game, autoMoves = false))!!
            assertEquals(variant, loaded.variant)
            assertEquals(table, loaded.game!!.table)
        }
        // Suze's saves don't say which game, as the iOS app's don't
        val suze = SavedGame.encode(Game.first(Random(1)), autoMoves = false)
        assertFalse(suze.contains("\"game\""))
        assertEquals(Variant.Suze, SavedGame.decode(suze)!!.variant)
    }

    @Test
    fun newGamesKeepTheGameAndNoMoney() {
        val session = Session(Game.first(Variant.FreeCell, Random(1)))
        session.newGame(Random(2))
        assertEquals(Variant.FreeCell, session.table.variant)
        assertEquals(0, session.game.score)
        assertEquals(1, session.game.losses)
        assertTrue(session.winNow())
        assertTrue(session.game.won)
        assertEquals(0, session.game.score)
        assertEquals(1, session.game.wins)
    }

    // Plays thousands of moves picked at random, from hints and anything allowed, checking every card stays in play
    @Test
    fun randomPlayKeepsEveryTableValid() {
        val random = Random(11)
        for (variant in listOf(Variant.Klondike, Variant.FreeCell, Variant.Spider)) {
            repeat(20) { game ->
                var table = Table.deal(variant, random, listOf(1, 2, 4)[game % 3], draw = listOf(1, 3)[game % 2])
                repeat(300) {
                    val moves = table.spots.flatMap { from -> table.cards(from).indices.flatMap { i -> table.spots.filter { table.canMove(from, i, it) }.map { Move(from, i, it) } } }
                    val hint = table.findMove()
                    if (hint != null) {
                        assertTrue("$variant hint $hint", table.canMove(hint.from, hint.index, hint.to))
                    }
                    val move = if (hint != null && random.nextBoolean()) hint else moves.randomOrNull(random)
                    table = if (move != null && random.nextInt(4) != 0) table.move(move.from, move.index, move.to) else table.dealt()
                    assertTrue("$variant after $move", table.isValid)
                    assertNotNull(table.playState())
                }
            }
        }
        assertNull(Table.deal(Variant.Spider, Random(1)).autoMove())
    }
}
