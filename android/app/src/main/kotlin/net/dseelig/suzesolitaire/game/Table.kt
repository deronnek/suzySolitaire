package net.dseelig.suzesolitaire.game

// The games: Suze, the app's own, and three other well-known ones (see Patience.kt for their rules)
enum class Variant(val title: String, val detail: String) {
    Suze("Suze", "The app's own, with a 13-card blind"),
    Klondike("Klondike", "The classic, dealt one or three at a time"),
    FreeCell("FreeCell", "Every card face up, and four free cells"),
    Spider("Spider", "Two decks in ten columns"),
}

// Cells are FreeCell's free cells.  The other games call their piles as Suze does: the deck and deal are the stock
// and waste, the upper stacks the foundations, and the lower stacks the columns.
enum class Pile { Blind, Deck, Deal, Upper, Lower, Cell }

// A place cards can be: the blind, deck or deal, or one of the upper or lower stacks or free cells
data class Spot(val pile: Pile, val index: Int = 0) {
    val name: String
        get() = when (pile) {
            Pile.Blind -> "Blind"
            Pile.Deck -> "Deck"
            Pile.Deal -> "Deal"
            Pile.Upper -> "Upper stack ${index + 1}"
            Pile.Lower -> "Lower stack ${index + 1}"
            Pile.Cell -> "Free cell ${index + 1}"
        }

    companion object {
        val Blind = Spot(Pile.Blind)
        val Deck = Spot(Pile.Deck)
        val Deal = Spot(Pile.Deal)
        fun upper(i: Int) = Spot(Pile.Upper, i)
        fun lower(i: Int) = Spot(Pile.Lower, i)
        fun cell(i: Int) = Spot(Pile.Cell, i)
        val uppers = (0 until 4).map(::upper)
        val lowers = (0 until 4).map(::lower)
        val all = listOf(Blind, Deck, Deal) + uppers + lowers
    }
}

// A card at a spot that can be moved somewhere useful, with the cards on top of it
data class Move(val from: Spot, val index: Int, val to: Spot)

enum class PlayState {
    // A card on the table can be played
    CanPlay,
    // Only a card from further into the deck can be played
    NeedsDeal,
    // Nothing can be played, even going through the whole deck
    Stuck,
}

// Where every card is.  Each list runs bottom to top, so the last card is the one showing on top.  starter is the rank
// of the card first dealt to the upper stacks, which every upper stack starts with: in Suze, whichever card is dealt
// there, and in the other games an Ace.  hidden counts the cards face down at the bottom of each lower stack in Klondike
// and Spider, suits how many suits Spider plays with, and draw how many cards Klondike deals at a time.
data class Table(
    val blind: List<Card>,
    val deck: List<Card>,
    val deal: List<Card>,
    val upper: List<List<Card>>,
    val lower: List<List<Card>>,
    val starter: Int,
    val variant: Variant = Variant.Suze,
    val cells: List<List<Card>> = emptyList(),
    val hidden: List<Int> = emptyList(),
    val suits: Int = 4,
    val draw: Int = 1,
) {
    fun cards(spot: Spot): List<Card> = when (spot.pile) {
        Pile.Blind -> blind
        Pile.Deck -> deck
        Pile.Deal -> deal
        Pile.Upper -> upper[spot.index]
        Pile.Lower -> lower[spot.index]
        Pile.Cell -> cells[spot.index]
    }

    fun top(spot: Spot): Card? = cards(spot).lastOrNull()

    // This game's spots, in the order they're drawn
    val spots: List<Spot>
        get() = when (variant) {
            Variant.Suze -> Spot.all
            Variant.Klondike -> listOf(Spot.Deck, Spot.Deal) + upperSpots + lowerSpots
            Variant.FreeCell -> cellSpots + upperSpots + lowerSpots
            Variant.Spider -> listOf(Spot.Deck) + upperSpots + lowerSpots
        }
    val upperSpots: List<Spot> get() = upper.indices.map(Spot::upper)
    val lowerSpots: List<Spot> get() = lower.indices.map(Spot::lower)
    val cellSpots: List<Spot> get() = cells.indices.map(Spot::cell)

    // How many cards at the bottom of the stack at spot are face down, and whether card index there is face up
    fun hiddenIn(spot: Spot): Int = if (spot.pile == Pile.Lower) hidden.getOrElse(spot.index) { 0 } else 0
    fun isFaceUp(spot: Spot, index: Int): Boolean = spot.pile != Pile.Deck && index >= hiddenIn(spot)

    // What a spot is called in this game, for TalkBack
    fun name(spot: Spot): String = if (variant == Variant.Suze) spot.name else when (spot.pile) {
        Pile.Deck -> "Stock"
        Pile.Deal -> "Waste"
        Pile.Upper -> "Foundation ${spot.index + 1}"
        Pile.Lower -> "Column ${spot.index + 1}"
        else -> spot.name
    }

    fun spotOf(card: Card): Spot = spots.first { card in cards(it) }

    fun with(spot: Spot, cards: List<Card>): Table = when (spot.pile) {
        Pile.Blind -> copy(blind = cards)
        Pile.Deck -> copy(deck = cards)
        Pile.Deal -> copy(deal = cards)
        Pile.Upper -> copy(upper = upper.toMutableList().also { it[spot.index] = cards })
        Pile.Lower -> copy(lower = lower.toMutableList().also { it[spot.index] = cards })
        Pile.Cell -> copy(cells = cells.toMutableList().also { it[spot.index] = cards })
    }

    val isWon: Boolean get() = upper.all { it.size == 13 }

    // Every card exactly once, four of each kind of stack, and upper stacks that follow the rules
    val isValid: Boolean
        get() {
            if (variant != Variant.Suze) {
                return patienceIsValid
            }
            val all = Spot.all.flatMap(::cards)
            return all.size == 52 && all.toSet().size == 52 && upper.size == 4 && lower.size == 4 && starter in 1..13 &&
                upper.all { stack -> stack.isEmpty() || stack.first().rank == starter && stack.zipWithNext().all { (a, b) -> b.suit == a.suit && b.rank == next(a.rank) } }
        }

    // MARK: Rules

    // Whether card, on top of a stack of kind from, may go on top of to
    fun accepts(card: Card, from: Pile, to: Spot): Boolean {
        if (variant != Variant.Suze) {
            return patienceAccepts(card, from, to)
        }
        if (from == Pile.Upper || from == Pile.Deck) {
            return false
        }
        val stack = cards(to)
        val onTop = stack.lastOrNull()
        return when (to.pile) {
            Pile.Upper ->
                if (onTop == null) card.rank == starter else card.suit == onTop.suit && card.rank == next(onTop.rank)
            Pile.Lower ->
                when {
                    // Until the blind is empty, only its cards fill an empty lower stack; after that, the card one below the
                    // starter
                    onTop == null -> from == Pile.Blind || blind.isEmpty() && card.rank == previous(starter)
                    else -> card.isRed != onTop.isRed && card.rank == previous(onTop.rank)
                }
            else -> false
        }
    }

    // Whether the cards in a lower stack from index up count down in alternating colors
    fun isRun(spot: Spot, index: Int): Boolean {
        if (variant != Variant.Suze) {
            return patienceIsRun(spot, index)
        }
        val stack = cards(spot)
        if (index !in stack.indices) {
            return false
        }
        return stack.drop(index).zipWithNext().all { (below, above) -> above.isRed != below.isRed && above.rank == previous(below.rank) }
    }

    // Cards on top of the one picked up go with it.  Only the top card can leave the blind or deal, a single card at a
    // time goes to an upper stack, and runs only move between lower stacks.
    fun canMove(from: Spot, index: Int, to: Spot): Boolean {
        if (variant != Variant.Suze) {
            return patienceCanMove(from, index, to)
        }
        val stack = cards(from)
        if (index !in stack.indices || from == to) {
            return false
        }
        if (index != stack.lastIndex && (from.pile != Pile.Lower || to.pile != Pile.Lower || !isRun(from, index))) {
            return false
        }
        return accepts(stack[index], from.pile, to)
    }

    fun move(from: Spot, index: Int, to: Spot): Table {
        val moving = cards(from).drop(index)
        val moved = with(from, cards(from).take(index)).let { it.with(to, it.cards(to) + moving) }
        return if (variant == Variant.Suze) moved else moved.settled()
    }

    // Whether tapping the deck does anything
    val canDeal: Boolean
        get() = when (variant) {
            Variant.Suze, Variant.Klondike -> deck.isNotEmpty() || deal.isNotEmpty()
            Variant.FreeCell -> false
            Variant.Spider -> deck.isNotEmpty() && lower.none { it.isEmpty() }
        }

    // Three more cards from the deck onto the deal, or the deal turned back over when the deck is empty (see
    // patienceDealt for the other games)
    fun dealt(): Table =
        if (variant != Variant.Suze) {
            patienceDealt()
        }
        else if (deck.isEmpty()) {
            copy(deck = deal.reversed(), deal = emptyList())
        }
        else {
            val count = minOf(3, deck.size)
            copy(deck = deck.dropLast(count), deal = deal + deck.takeLast(count).reversed())
        }

    // The move Auto Moves makes next: the lowest-ranked top card of a lower stack, the blind or the deal that can go up,
    // so the upper stacks rise together
    fun autoMove(): Move? = when (variant) {
        Variant.Suze -> lowestPutUp(Spot.lowers + Spot.Blind + Spot.Deal)
        Variant.Spider -> null
        else -> lowestPutUp(lowerSpots + cellSpots + Spot.Deal)
    }

    // MARK: Looking for moves

    // A move of a visible card that gets somewhere.  Moving a run off a card it could equally sit on only swaps it between
    // two matching cards, so it doesn't count unless the card under it can then go up.
    fun findMove(): Move? {
        if (variant != Variant.Suze) {
            return patienceFindMove()
        }
        for (from in listOf(Spot.Blind, Spot.Deal)) {
            val top = top(from) ?: continue
            destinationFor(top, from.pile)?.let { return Move(from, cards(from).lastIndex, it) }
        }
        for (from in Spot.lowers) {
            val stack = cards(from)
            for (i in stack.indices) {
                if (!isRun(from, i)) {
                    continue
                }
                val below = stack.getOrNull(i - 1)
                val destinations = (if (i == stack.lastIndex) Spot.uppers else emptyList()) + Spot.lowers
                for (to in destinations) {
                    if (to == from || !canMove(from, i, to)) {
                        continue
                    }
                    if (to.pile == Pile.Upper) {
                        return Move(from, i, upperFor(stack[i], from.pile) ?: to)
                    }
                    if (below != null) {
                        // Uncovers a card that isn't part of the run, frees one to go up, or splits the run into an empty
                        // stack, leaving a new card to build on
                        val uncoversNewCard = !isRun(from, i - 1)
                        val belowCanGoUp = Spot.uppers.any { accepts(below, Pile.Lower, it) }
                        if (uncoversNewCard || belowCanGoUp || cards(to).isEmpty()) {
                            return Move(from, i, to)
                        }
                    }
                    else if (cards(to).isNotEmpty()) {
                        // Empties a lower stack
                        return Move(from, i, to)
                    }
                }
            }
        }
        return null
    }

    // An upper or lower stack that card, on top of a stack of kind from, could go to
    fun destinationFor(card: Card, from: Pile): Spot? = upperFor(card, from) ?: lowerSpots.firstOrNull { accepts(card, from, it) }

    // A card's rank counted from the starter, the order the upper stacks build in
    fun upRank(card: Card) = (card.rank - starter + 13) % 13

    // Whether every card left is on the lower stacks, in an order that lets them all go up
    val winIsCertain: Boolean
        get() {
            if (variant != Variant.Suze) {
                return patienceWinIsCertain
            }
            if (blind.isNotEmpty() || deck.isNotEmpty() || deal.isNotEmpty() || lower.all { it.isEmpty() }) {
                return false
            }
            var table = this
            while (true) {
                val move = table.finishingMove() ?: break
                table = table.move(move.from, move.index, move.to)
            }
            return table.lower.all { it.isEmpty() }
        }

    // The lowest-ranked card a lower stack can put up, so the upper stacks rise together as a won game finishes
    fun finishingMove(): Move? = if (variant == Variant.Suze) lowestPutUp(Spot.lowers) else lowestPutUp(lowerSpots + cellSpots + Spot.Deal)

    internal fun lowestPutUp(from: List<Spot>): Move? = from.mapNotNull { spot ->
        top(spot)?.let { card -> upperFor(card, spot.pile)?.let { Move(spot, cards(spot).lastIndex, it) } }
    }.minByOrNull { upRank(top(it.from)!!) }

    // The upper stack card would go to, if any will take it.  A card starting a stack goes where the colors keep
    // alternating across the upper stacks: the leftmost empty stack at odds with the fewest cards already up.
    fun upperFor(card: Card, from: Pile): Spot? {
        if (variant != Variant.Suze) {
            return upperSpots.firstOrNull { accepts(card, from, it) && cards(it).isNotEmpty() } ?: upperSpots.firstOrNull { accepts(card, from, it) }
        }
        fun conflicts(to: Spot) = Spot.uppers.count { other ->
            val up = cards(other).firstOrNull()
            up != null && (up.isRed == card.isRed) != ((to.index - other.index) % 2 == 0)
        }
        return Spot.uppers.filter { accepts(card, from, it) }.minByOrNull(::conflicts)
    }

    // The cards that will be on top of the deal as the deck is dealt through, turning it over once, without playing any
    fun cardsTheDeckWillDeal(): List<Card> {
        var table = this
        val shown = mutableListOf<Card>()
        repeat(2 * (deck.size + deal.size) + 3) {
            table = table.dealt()
            table.deal.lastOrNull()?.let(shown::add)
            if (table.deck == deck && table.deal == deal) {
                return shown
            }
        }
        return shown
    }

    // seen are the tables the game has been through since it last got further (see Visited), which moves leading back to
    // don't count
    fun playState(seen: Set<Table> = emptySet()): PlayState {
        if (variant != Variant.Suze) {
            return patiencePlayState(seen)
        }
        if (!mightGetFurther()) {
            return PlayState.Stuck
        }
        if (findMove()?.let { usefulMove(it, seen) } == true || plan(seen, lasting = seen.size >= WANDER_LIMIT) != null) {
            return PlayState.CanPlay
        }
        return if (dealHelps(seen)) PlayState.NeedsDeal else PlayState.Stuck
    }

    companion object {
        // The rank after rank, going up: a King is followed by an Ace
        fun next(rank: Int) = if (rank == 13) 1 else rank + 1
        fun previous(rank: Int) = if (rank == 1) 13 else rank - 1

        // Deals a shuffled deck as the iOS app does: 13 cards to the blind, one to the first upper stack (its rank starts
        // them all), 34 to the deck, and one to each lower stack
        fun deal(shuffled: List<Card>): Table {
            require(shuffled.size == 52 && shuffled.toSet().size == 52)
            val starter = shuffled[13]
            return Table(
                blind = shuffled.subList(0, 13).toList(),
                deck = shuffled.subList(14, 48).toList(),
                deal = emptyList(),
                upper = listOf(listOf(starter), emptyList(), emptyList(), emptyList()),
                lower = (0 until 4).map { listOf(shuffled[48 + it]) },
                starter = starter.rank,
            )
        }
    }
}
