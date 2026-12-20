package net.dseelig.suzesolitaire.game

import kotlin.random.Random

// The rules of the well-known games, as Table uses them for any variant but Suze.  Each builds its upper stacks
// (foundations) from Ace to King, without going round, and its lower stacks (columns) down:
//
// - Klondike: seven columns of one to seven cards, the top one face up, and the rest in the deck, dealt one or three at
//   a time onto the deal as often as it's gone through.  Columns build down in alternating colors, and only a King, with any
//   cards on it, fills an empty one.
// - FreeCell: every card face up in eight columns, and four free cells that hold a card each.  Columns build down in
//   alternating colors, and any card fills an empty one.  A run moves only as far as the free cells and empty columns
//   could carry it a card at a time.
// - Spider: two decks, of one, two or four suits, in ten columns, the top card of each face up, and the rest in the
//   deck, dealt a card onto every column at a time, though not while a column is empty.  Columns build down regardless
//   of suit, but only a run of one suit moves together, and any card fills an empty column.  A run from King to Ace
//   of one suit leaves the columns for an upper stack, and the game is won when all eight are made.
//
// A face-down card at the top of a column turns over by itself.

// Klondike dealt from shuffled: the columns from the first 28 cards, a column at a time, and the rest the deck, the last
// card on top
fun Table.Companion.klondike(shuffled: List<Card>, draw: Int = 1): Table {
    var next = 0
    val lower = (0 until 7).map { i -> shuffled.subList(next, next + i + 1).toList().also { next += i + 1 } }
    return Table(blind = emptyList(), deck = shuffled.drop(next), deal = emptyList(), upper = List(4) { emptyList() }, lower = lower,
                 starter = 1, variant = Variant.Klondike, hidden = (0 until 7).toList(), draw = draw)
}

// Deals a new game of variant (not Suze) from random.  Spider plays with suits suits, and Klondike deals draw cards at
// a time.
fun Table.Companion.deal(variant: Variant, random: Random, suits: Int = 4, draw: Int = 1): Table = when (variant) {
    Variant.Klondike -> klondike(Card.all.shuffled(random), draw)
    Variant.FreeCell -> {
        val cards = Card.all.shuffled(random)
        Table(blind = emptyList(), deck = emptyList(), deal = emptyList(), upper = List(4) { emptyList() },
              lower = (0 until 8).map { column -> cards.filterIndexed { i, _ -> i % 8 == column } }, starter = 1,
              variant = variant, cells = List(4) { emptyList() }, hidden = List(8) { 0 })
    }
    Variant.Spider -> {
        val cards = spiderDeck(suits).shuffled(random)
        var next = 0
        val lower = (0 until 10).map { i ->
            val count = if (i < 4) 6 else 5
            cards.subList(next, next + count).toList().also { next += count }
        }
        Table(blind = emptyList(), deck = cards.drop(next), deal = emptyList(), upper = List(8) { emptyList() }, lower = lower,
              starter = 1, variant = variant, hidden = lower.map { it.size - 1 }, suits = suits)
    }
    Variant.Suze -> deal(Card.all.shuffled(random))
}

// Spider's 104 cards: two whole decks, or with two suits four decks' Spades and Hearts, or with one suit eight decks'
// Spades
fun spiderDeck(suits: Int): List<Card> {
    val played = when (suits) {
        1 -> listOf(Suit.Spades)
        2 -> listOf(Suit.Spades, Suit.Hearts)
        else -> Suit.entries
    }
    val copies = 8 / played.size
    return (0 until copies).flatMap { copy -> played.flatMap { suit -> (1..13).map { Card.of(it, suit, copy) } } }
}

internal val Table.patienceIsValid: Boolean
    get() {
        val all = spots.flatMap(::cards)
        val expected = when (variant) {
            Variant.Spider -> spiderDeck(suits)
            else -> Card.all
        }
        val shape = when (variant) {
            Variant.Klondike -> upper.size == 4 && lower.size == 7 && cells.isEmpty() && draw in listOf(1, 3)
            Variant.FreeCell -> upper.size == 4 && lower.size == 8 && cells.size == 4 && cells.all { it.size <= 1 } && deck.isEmpty() && deal.isEmpty()
            Variant.Spider -> upper.size == 8 && lower.size == 10 && cells.isEmpty() && deal.isEmpty() && upper.all { it.isEmpty() || it.size == 13 }
            Variant.Suze -> false
        }
        return shape && all.size == expected.size && all.toSet() == expected.toSet() && starter == 1 &&
            hidden.size == lower.size && lower.indices.all { hidden[it] in 0..maxOf(0, lower[it].size - 1) } &&
            upper.all { stack -> stack.withIndex().all { (i, card) -> card.rank == i + 1 && card.suit == stack[0].suit } }
    }

// Whether card, on top of a stack of kind from, may go on top of to
internal fun Table.patienceAccepts(card: Card, from: Pile, to: Spot): Boolean {
    if (from == Pile.Upper || from == Pile.Deck || from == Pile.Blind) {
        return false
    }
    val onTop = cards(to).lastOrNull()
    return when (to.pile) {
        Pile.Upper -> variant != Variant.Spider &&
            if (onTop == null) card.rank == 1 else card.suit == onTop.suit && card.rank == onTop.rank + 1
        Pile.Lower -> when {
            onTop == null -> variant != Variant.Klondike || card.rank == 13
            variant == Variant.Spider -> card.rank == onTop.rank - 1
            else -> card.isRed != onTop.isRed && card.rank == onTop.rank - 1
        }
        Pile.Cell -> onTop == null
        else -> false
    }
}

// Whether the cards in a lower stack from index up are face up and count down: in alternating colors, or in Spider in
// one suit
internal fun Table.patienceIsRun(spot: Spot, index: Int): Boolean {
    val stack = cards(spot)
    if (index !in stack.indices || !isFaceUp(spot, index)) {
        return false
    }
    return stack.drop(index).zipWithNext().all { (below, above) ->
        above.rank == below.rank - 1 && if (variant == Variant.Spider) above.suit == below.suit else above.isRed != below.isRed
    }
}

// How many cards FreeCell lets move together to to: a card for each free cell and one more, doubled for each empty
// column besides to
internal fun Table.freeCellCapacity(to: Spot): Int {
    val emptyColumns = lower.count { it.isEmpty() } - if (to.pile == Pile.Lower && cards(to).isEmpty()) 1 else 0
    return (cells.count { it.isEmpty() } + 1) shl maxOf(0, emptyColumns)
}

internal fun Table.patienceCanMove(from: Spot, index: Int, to: Spot): Boolean {
    val stack = cards(from)
    if (index !in stack.indices || from == to || !isFaceUp(from, index)) {
        return false
    }
    if (index != stack.lastIndex) {
        if (from.pile != Pile.Lower || to.pile != Pile.Lower || !isRun(from, index)) {
            return false
        }
        if (variant == Variant.FreeCell && stack.size - index > freeCellCapacity(to)) {
            return false
        }
    }
    return accepts(stack[index], from.pile, to)
}

// The moves of a card at a time that carry a FreeCell run where move takes it, as its free cells and empty columns let
// it go: the cards above its first one to the free cells, that one across, and the rest after it from the cells; or,
// for a longer run, the top of it across to an empty column that way, the rest across the same way, then the top
// after it.  Any other move is a move of its own.
fun Table.freeCellSteps(move: Move): List<Move> {
    val count = cards(move.from).size - move.index
    if (variant != Variant.FreeCell || count < 2 || !canMove(move.from, move.index, move.to)) {
        return listOf(move)
    }
    val cells = cellSpots.filter { cards(it).isEmpty() }
    val steps = mutableListOf<Move>()
    var table = this
    fun step(from: Spot, to: Spot) {
        val index = table.cards(from).lastIndex
        steps += Move(from, index, to)
        table = table.move(from, index, to)
    }
    // Carries the top count cards of from to to, through the free cells and the empty columns in spare
    fun carry(count: Int, from: Spot, to: Spot, spare: List<Spot>) {
        if (count <= cells.size + 1) {
            val used = cells.take(count - 1)
            used.forEach { step(from, it) }
            step(from, to)
            used.reversed().forEach { step(it, to) }
            return
        }
        val via = spare.first()
        val rest = spare.drop(1)
        val top = minOf(count - 1, (cells.size + 1) shl rest.size)
        carry(top, from, via, rest)
        carry(count - top, from, to, rest)
        carry(top, via, to, rest)
    }
    carry(count, move.from, move.to, lowerSpots.filter { it != move.to && cards(it).isEmpty() })
    return steps
}

// The table after a move or deal: a face-down card on top of a column turns over, and in Spider a run from King to Ace
// of one suit goes up
internal fun Table.settled(): Table {
    var table = this
    if (variant == Variant.Spider) {
        while (true) {
            val column = table.lower.indices.firstOrNull { table.completesRun(it) } ?: break
            val stack = table.lower[column]
            val up = table.upper.indexOfFirst { it.isEmpty() }
            table = table.with(Spot.lower(column), stack.dropLast(13)).with(Spot.upper(up), stack.takeLast(13).reversed())
        }
    }
    val hidden = table.lower.indices.map { i -> minOf(table.hidden.getOrElse(i) { 0 }, maxOf(0, table.lower[i].size - 1)) }
    return if (hidden == table.hidden) table else table.copy(hidden = hidden)
}

// Whether the top 13 cards of a Spider column run from King to Ace in one suit, face up
private fun Table.completesRun(column: Int): Boolean {
    val stack = lower[column]
    return stack.size >= 13 && patienceIsRun(Spot.lower(column), stack.size - 13) && stack[stack.size - 13].rank == 13
}

// Klondike deals one or three cards from the deck onto the deal, or turns the deal back over when the deck is empty.
// Spider deals a card onto every column, if none is empty.
internal fun Table.patienceDealt(): Table = when (variant) {
    Variant.Klondike ->
        if (deck.isEmpty()) copy(deck = deal.reversed(), deal = emptyList())
        else minOf(draw, deck.size).let { count -> copy(deck = deck.dropLast(count), deal = deal + deck.takeLast(count).reversed()) }
    Variant.Spider ->
        if (!canDeal) {
            this
        }
        else {
            val dealing = deck.takeLast(lower.size).reversed()
            copy(deck = deck.dropLast(lower.size), lower = lower.mapIndexed { i, stack -> stack + dealing.getOrNull(i).let(::listOfNotNull) }).settled()
        }
    else -> this
}

// A move that gets somewhere: a card going up, or to a column from the deal or a free cell, or a run moving off a card
// it couldn't equally sit on.  A run moving off a card it could sit on only swaps it between two matching cards, so it
// doesn't count unless that uncovers a face-down card, lets the card under it go up, or leaves a new card to build on.
internal fun Table.patienceFindMove(): Move? {
    for (from in listOf(Spot.Deal) + cellSpots) {
        val stack = cards(from)
        val top = stack.lastOrNull() ?: continue
        destinationFor(top, from.pile)?.let { return Move(from, stack.lastIndex, it) }
    }
    for (from in lowerSpots) {
        val stack = cards(from)
        for (i in stack.indices) {
            if (!isRun(from, i)) {
                continue
            }
            if (i == stack.lastIndex) {
                upperFor(stack[i], from.pile)?.let { return Move(from, i, it) }
            }
            val below = stack.getOrNull(i - 1)
            for (to in lowerSpots) {
                if (to == from || !canMove(from, i, to)) {
                    continue
                }
                val useful = when {
                    // Empties a column
                    below == null -> cards(to).isNotEmpty()
                    // Uncovers a face-down card, or one the run doesn't follow on from
                    !isFaceUp(from, i - 1) || !isRun(from, i - 1) -> true
                    else -> upperSpots.any { accepts(below, Pile.Lower, it) }
                }
                if (useful) {
                    return Move(from, i, to)
                }
            }
        }
    }
    // A card to a free cell that lets the card under it go up
    val freeCell = cellSpots.firstOrNull { cards(it).isEmpty() }
    if (freeCell != null) {
        for (from in lowerSpots) {
            val stack = cards(from)
            val below = stack.getOrNull(stack.lastIndex - 1) ?: continue
            if (upperSpots.any { accepts(below, Pile.Lower, it) }) {
                return Move(from, stack.lastIndex, freeCell)
            }
        }
    }
    return null
}

// Every card left is face up and out of the deck, so they can all go up, lowest first
internal val Table.patienceWinIsCertain: Boolean
    get() {
        if (variant == Variant.Spider || deck.isNotEmpty() || deal.isNotEmpty() || hidden.any { it > 0 } || isWon) {
            return false
        }
        var table = this
        while (true) {
            val move = table.finishingMove() ?: break
            table = table.move(move.from, move.index, move.to)
        }
        return table.isWon
    }

internal fun Table.patiencePlayState(seen: Set<Table>): PlayState {
    // FreeCell says when it can't be won (see hint)
    if (variant != Variant.FreeCell && !mightGetFurther()) {
        return PlayState.Stuck
    }
    if (findMove()?.let { usefulMove(it, seen) } == true || plan(seen, lasting = seen.size >= WANDER_LIMIT) != null) {
        return PlayState.CanPlay
    }
    return when {
        dealHelps(seen) -> PlayState.NeedsDeal
        // FreeCell and Spider go on while any card can move, with a free cell or column to shuffle cards through
        variant != Variant.Klondike && seen.size < WANDER_LIMIT && anyMove(seen) != null -> PlayState.CanPlay
        else -> PlayState.Stuck
    }
}
