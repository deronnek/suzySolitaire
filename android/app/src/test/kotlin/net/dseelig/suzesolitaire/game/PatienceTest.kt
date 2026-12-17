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

    // A lost Klondike game, from a player's screenshot: the deck gone through, only the 9 of Diamonds in the deal, and
    // the cards that could get anywhere face down under runs with no red Queen or empty column to go to.  Its runs can
    // be shuffled about, but Hint doesn't, and it's No moves left at once.
    @Test
    fun hintDoesntShuffleCardsAboutWhenNothingGetsFurther() {
        val c = ::card
        val lower = listOf(
            listOf(c(13, Suit.Diamonds, 0), c(12, Suit.Spades, 0)),
            listOf(c(13, Suit.Spades, 0)),
            listOf(c(7, Suit.Hearts, 0), c(6, Suit.Spades, 0), c(5, Suit.Diamonds, 0), c(4, Suit.Clubs, 0), c(3, Suit.Diamonds, 0)),
            listOf(c(5, Suit.Spades, 0), c(8, Suit.Spades, 0), c(11, Suit.Spades, 0), c(10, Suit.Diamonds, 0), c(9, Suit.Spades, 0), c(8, Suit.Diamonds, 0), c(7, Suit.Spades, 0)),
            listOf(c(13, Suit.Clubs, 0)),
            listOf(c(13, Suit.Hearts, 0), c(12, Suit.Clubs, 0), c(11, Suit.Diamonds, 0), c(10, Suit.Clubs, 0), c(9, Suit.Hearts, 0), c(8, Suit.Clubs, 0), c(7, Suit.Diamonds, 0), c(6, Suit.Clubs, 0)),
            listOf(c(10, Suit.Spades, 0), c(11, Suit.Hearts, 0), c(12, Suit.Hearts, 0), c(2, Suit.Diamonds, 0), c(12, Suit.Diamonds, 0), c(2, Suit.Clubs, 0),
                   c(11, Suit.Clubs, 0), c(10, Suit.Hearts, 0), c(9, Suit.Clubs, 0), c(8, Suit.Hearts, 0), c(7, Suit.Clubs, 0), c(6, Suit.Diamonds, 0), c(5, Suit.Clubs, 0), c(4, Suit.Diamonds, 0), c(3, Suit.Clubs, 0)))
        val upper = listOf((1..4).map { c(it, Suit.Spades, 0) }, listOf(c(1, Suit.Diamonds, 0)), (1..6).map { c(it, Suit.Hearts, 0) }, listOf(c(1, Suit.Clubs, 0)))
        val table = Table(emptyList(), emptyList(), listOf(c(9, Suit.Diamonds, 0)), upper, lower, 1, Variant.Klondike, hidden = listOf(0, 0, 0, 2, 0, 0, 6))
        assertEquals(52, (lower + upper).flatten().size + 1)
        assertTrue(table.candidateMoves().isNotEmpty())
        assertFalse(table.canGetFurther())
        assertNull(table.hint())
        assertEquals(PlayState.Stuck, table.playState())
        // A table that can still get somewhere does
        assertTrue(Table.deal(Variant.Klondike, Random(1)).canGetFurther())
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
    fun freeCellCarriesARunACardAtATimeThroughTheCellsAndEmptyColumns() {
        // The five from the Jack down: four to the cells, the Jack across, then the four back onto it, last in first out
        val run = listOf(card(11, Suit.Hearts), card(10, Suit.Spades), card(9, Suit.Hearts), card(8, Suit.Spades), card(7, Suit.Hearts))
        val queen = card(12, Suit.Clubs)
        val rest = Card.all - (run + queen).toSet()
        val lower = listOf(run, listOf(queen)) + rest.chunked(8).let { it + List(6 - it.size) { emptyList() } }
        val open = Table(emptyList(), emptyList(), emptyList(), List(4) { emptyList() }, lower, 1, Variant.FreeCell,
                         cells = List(4) { emptyList() }, hidden = List(8) { 0 })
        assertTrue(open.isValid)
        val steps = open.freeCellSteps(Move(Spot.lower(0), 0, Spot.lower(1)))
        assertEquals((0..3).map { Move(Spot.lower(0), 4 - it, Spot.cell(it)) } + Move(Spot.lower(0), 0, Spot.lower(1)) +
                     (3 downTo 0).map { Move(Spot.cell(it), 0, Spot.lower(1)) }, steps)

        // In dealt games played a while, every run that moves together goes the same way a card at a time, each move
        // one the rules allow, and through empty columns as well as cells
        var throughColumns = 0
        for (seed in 0 until 300) {
            val random = Random(seed)
            var table = Table.deal(Variant.FreeCell, random)
            repeat(random.nextInt(10, 120)) {
                val moves = table.candidateMoves()
                if (moves.isEmpty()) {
                    return@repeat
                }
                for (move in moves.filter { table.cards(it.from).size - it.index > 1 }) {
                    var stepped = table
                    for (step in table.freeCellSteps(move)) {
                        assertEquals(stepped.cards(step.from).lastIndex, step.index)
                        assertTrue("$step in $move", stepped.canMove(step.from, step.index, step.to))
                        if (step.to.pile == Pile.Lower && step.to != move.to) {
                            throughColumns += 1
                        }
                        stepped = stepped.move(step.from, step.index, step.to)
                    }
                    assertEquals(table.move(move.from, move.index, move.to), stepped)
                }
                val move = moves[random.nextInt(moves.size)]
                table = table.move(move.from, move.index, move.to)
            }
        }
        assertTrue(throughColumns > 0)
        // Anything else is just itself
        val klondike = Table.deal(Variant.Klondike, Random(1))
        val move = Move(Spot.lower(0), 0, Spot.lower(1))
        assertEquals(listOf(move), klondike.freeCellSteps(move))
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

    // A table from a game where no single move got anywhere, though moving the 9 of Hearts to the free cell lets the 5 of
    // Clubs onto the 6 of Diamonds and the 3 of Clubs go up
    private fun cards(text: String) = text.split(" ").filter { it.isNotEmpty() }.map {
        val rank = when (val r = it.dropLast(1)) { "A" -> 1; "J" -> 11; "Q" -> 12; "K" -> 13; else -> r.toInt() }
        card(rank, Suit.entries.first { suit -> suit.name.first() == it.last() })
    }

    @Test
    fun hintLooksAFewMovesAheadWhenNoOneMoveGetsAnywhere() {
        val table = Table(emptyList(), emptyList(), emptyList(), listOf(cards("AH"), cards("AD 2D"), cards("AC 2C"), emptyList()),
            listOf(cards("AS 7D 7S 8C 10S 2S"), cards("JH 10H 5S 6S 8S 4D KS QD JC 10D"), cards("JS QH 4S 7H"),
                   cards("JD 6H 8H 3H 3D 6C 7C 6D"), cards("4H 3S"), cards("2H QS KC 3C 5C 9H"), cards("9S 5H 9C 5D 9D"), cards("KD KH QC")),
            1, Variant.FreeCell, cells = listOf(cards("10C"), cards("8D"), cards("4C"), emptyList()), hidden = List(8) { 0 })
        assertTrue(table.isValid)
        assertNull(table.findMove())
        // As Hint does when the solver gives up
        val plan = table.plan()!!
        assertEquals(Move(Spot.lower(5), 5, Spot.cell(3)), plan.first())
        val after = plan.fold(table) { t, move -> assertTrue(t.canMove(move.from, move.index, move.to)); t.move(move.from, move.index, move.to) }
        assertEquals(table.upper.sumOf { it.size } + 1, after.upper.sumOf { it.size })
        assertEquals(PlayState.CanPlay, table.playState())
        // Hint itself, in FreeCell, gives the moves that win
        val winning = (table.hint() as Hint.Moves).moves
        assertTrue(winning.fold(table) { t, move -> t.move(move.from, move.index, move.to) }.isWon)
    }

    // The same as the iOS app's testTheFreeCellSolverWinsDealtGamesWithMovesTheRulesAllow
    @Test
    fun freeCellSolverWinsDealtGamesWithMovesTheRulesAllow() {
        var won = 0
        for (seed in 0 until 40) {
            var table = Table.deal(Variant.FreeCell, Random(seed))
            val moves = (FreeCellSolver(table).solve() as? FreeCellSolver.Outcome.Win)?.moves ?: continue
            won += 1
            for (move in moves) {
                assertTrue("$move", table.canMove(move.from, move.index, move.to))
                table = table.move(move.from, move.index, move.to)
            }
            assertTrue(table.isWon)
        }
        assertTrue("won $won", won >= 39)

        // A game that's lost: the Kings fill the free cells, and Queens and Tens top the columns, so nothing can move
        val kings = Suit.entries.map { card(13, it) }
        val tops = Suit.entries.map { card(12, it) } + Suit.entries.map { card(10, it) }
        val rest = Card.all - (kings + tops).toSet()
        val lost = Table(emptyList(), emptyList(), emptyList(), List(4) { emptyList() },
                         (0 until 8).map { rest.subList(it * 5, it * 5 + 5) + tops[it] }, 1, Variant.FreeCell,
                         cells = kings.map { listOf(it) }, hidden = List(8) { 0 })
        assertTrue(lost.isValid)
        assertEquals(FreeCellSolver.Outcome.Lost, FreeCellSolver(lost).solve(limit = 2000))
    }

    // The same as the iOS app's testHintSaysWhenFreeCellCantBeWonAndUndoGoesBackToWhereItCould.  Putting the Six of Clubs
    // up too soon leaves the Five of Diamonds nowhere to go, and the game lost.
    @Test
    fun hintSaysWhenFreeCellCantBeWonAndUndoGoesBackToWhereItCould() {
        val table = Table(emptyList(), emptyList(), emptyList(),
            listOf(cards("AH 2H 3H 4H 5H 6H"), cards("AS 2S 3S 4S 5S 6S 7S 8S"), cards("AC 2C 3C 4C 5C"), emptyList()),
            listOf(cards("5D"), cards("JC 10D"), cards("JD 10S 9H"), cards("AD 10C 7H QS"), cards("8C 7D 6C"), cards("KD QC JH"),
                   cards("9C QD 8H KH KS QH JS 10H 9S 8D 7C 6D"), cards("9D")),
            1, Variant.FreeCell, cells = listOf(cards("3D"), cards("2D"), cards("4D"), cards("KC")), hidden = List(8) { 0 })
        assertTrue(table.isValid)
        assertTrue(table.hint() is Hint.Moves)
        val lost = table.move(Spot.lower(4), 2, Spot.upper(2))
        assertEquals(FreeCellSolver.Outcome.Lost, FreeCellSolver(lost).solve())
        assertEquals(Hint.CantWin, lost.hint())

        // Undo goes back to where it could still be won, with the free undo too
        for (unlimited in listOf(true, false)) {
            val session = Session(Game(table, score = 0, wins = 0, losses = 0), unlimitedUndo = unlimited)
            assertTrue(session.move(Spot.lower(4), 2, Spot.upper(2)))
            assertEquals(lost, session.table)
            assertEquals(1, session.turnsBackToAWin(30))
            session.undo()
            assertEquals(table, session.table)
        }
        // With nothing to take back, there's only a new game
        assertNull(Session(Game(lost, score = 0, wins = 0, losses = 0), unlimitedUndo = true).turnsBackToAWin(30))
    }

    @Test
    fun freeCellHintsLeadToAWin() {
        var table = Table.deal(Variant.FreeCell, Random(3))
        val moves = (table.hint() as Hint.Moves).moves
        assertEquals(FreeCellSolver.Outcome.Win(moves), FreeCellSolver(table).solve())
        for (move in moves) {
            table = table.move(move.from, move.index, move.to)
        }
        assertTrue(table.isWon)
    }

    @Test
    fun hintSuggestsAnyMoveOrADealBeforeGivingUp() {
        // Klondike with nothing useful to do: a deal that turns up nothing playable still beats no hint
        val stuck = klondike(listOf(card(13, Suit.Spades)), deal = listOf(card(5, Suit.Hearts)))
        assertNull(stuck.findMove())
        assertTrue(stuck.hint() != null)
        // With nothing to deal and no card that can move, there's nothing to suggest
        val done = Table(emptyList(), emptyList(), emptyList(), List(4) { emptyList() },
                         listOf(Card.all - card(2, Suit.Spades) + card(2, Suit.Spades)) + List(6) { emptyList() }, 1, Variant.Klondike,
                         hidden = listOf(51) + List(6) { 0 })
        assertNull(done.hint())
        assertEquals(PlayState.Stuck, done.playState())
    }

    // Following hint after hint from a deal never comes back to a table without getting further first, nor wanders on
    // without getting lastingly further, and ends with the game won or no hint left
    @Test
    fun followingHintsNeverGoesRoundInCircles() {
        for (variant in Variant.entries) {
            repeat(6) { game ->
                var table = Table.deal(variant, Random(game), suits = listOf(1, 2, 4)[game % 3], draw = listOf(1, 3)[game % 2])
                val visited = Visited()
                var steps = 0
                while (!table.isWon) {
                    visited.add(table)
                    val hint = table.hint(visited.seen)?.takeIf { it != Hint.CantWin } ?: break
                    val before = table
                    table = when (hint) {
                        is Hint.Moves -> hint.moves.fold(table) { t, m -> visited.add(t); t.move(m.from, m.index, m.to) }
                        Hint.Deal -> table.dealt()
                        Hint.CantWin -> table
                    }
                    val dealtToAPlay = hint == Hint.Deal && before.dealHelps(visited.seen)
                    assertTrue("$variant game $game step $steps went back", dealtToAPlay || table !in visited.seen || table.gotFurtherThan(before))
                    assertTrue("$variant game $game wandered", visited.seen.size <= WANDER_LIMIT + 3)
                    assertTrue("$variant game $game never ended", ++steps < 3000)
                }
                if (!table.isWon) {
                    assertEquals("$variant game $game", PlayState.Stuck, table.playState(visited.seen))
                }
            }
        }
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
                    // A hint whenever anything can be done that could lead somewhere (or, in FreeCell, that it can't be
                    // won), and its moves can be made in turn
                    val next = table.hint()
                    if (next != Hint.CantWin) {
                        assertEquals("$variant hint", (table.candidateMoves().isNotEmpty() || table.canDeal) && (variant == Variant.FreeCell || table.mightGetFurther()), next != null)
                    }
                    if (next is Hint.Moves) {
                        next.moves.fold(table) { t, m -> assertTrue("$variant plan $m", t.canMove(m.from, m.index, m.to)); t.move(m.from, m.index, m.to) }
                    }
                }
            }
        }
        assertNull(Table.deal(Variant.Spider, Random(1)).autoMove())
    }
}
