package net.dseelig.suzesolitaire.game

// What Hint points at: moves to make in turn, or the deck.  Or, in FreeCell, that no moves win from here any more.
sealed interface Hint {
    data class Moves(val moves: List<Move>) : Hint
    data object Deal : Hint
    data object CantWin : Hint
}

// How far ahead Hint looks for moves that together get somewhere, and how many tables it looks at on the way, so it
// answers at once
private const val PLAN_DEPTH = 3
private const val PLAN_TABLES = 400
// How many tables a game goes through without getting lastingly further before Hint suggests only moves that do
const val WANDER_LIMIT = 60
// How many tables canGetFurther looks through before taking it that the game still could
private const val REACH_LIMIT = 300

// What Hint suggests.  In FreeCell, the moves that win, if the solver finds them (see FreeCellSolver), or that it can't
// be won, so Hint can say so rather than lead on to a loss.  Otherwise, so it always has something while anything new can be done: a move that gets somewhere (see findMove); failing that, a few
// moves that together get somewhere (see plan); then dealing, if a card the deck turns up could be played; then any
// other move; then dealing anyway.  None of them leads back to a table in seen, the ones the game has been through
// since it last got lastingly further (see Visited), so following hints never goes round in circles.  Nor do they wander on without getting anywhere: once seen reaches WANDER_LIMIT, Hint suggests only moves
// that get lastingly further, and if there's none, there's no hint, and no moves left.  Nor is there when no table it
// could lead to gets lastingly further, however the cards are shuffled about (see canGetFurther).
fun Table.hint(seen: Set<Table> = emptySet()): Hint? {
    if (variant == Variant.FreeCell) {
        when (val outcome = FreeCellSolver(this).solve()) {
            is FreeCellSolver.Outcome.Win -> if (outcome.moves.isNotEmpty()) return Hint.Moves(outcome.moves)
            // With no move at all, it's No moves left, as in the other games
            FreeCellSolver.Outcome.Lost -> if (candidateMoves().isNotEmpty()) return Hint.CantWin
            FreeCellSolver.Outcome.Unknown -> {}
        }
    }
    // Nor does it shuffle cards about when nothing it could lead to ever gets further (FreeCell's solver has already
    // said whether it can)
    if (variant != Variant.FreeCell && !mightGetFurther()) {
        return null
    }
    val wandering = seen.size >= WANDER_LIMIT
    findMove()?.takeIf { usefulMove(it, seen, wandering) }?.let { return Hint.Moves(listOf(it)) }
    plan(seen, lasting = wandering)?.let { return Hint.Moves(it) }
    if (dealHelps(seen)) {
        return Hint.Deal
    }
    if (wandering) {
        return null
    }
    anyMove(seen)?.let { return Hint.Moves(listOf(it)) }
    return if (canDeal && dealt() !in seen) Hint.Deal else null
}

// Whether the game can still get lastingly further: soon, by findMove's move, a few moves (see plan) or dealing, or
// else, looking through every table it can reach, at all
internal fun Table.mightGetFurther(): Boolean {
    findMove()?.let { if (move(it.from, it.index, it.to).settledFurtherThan(this)) return true }
    return plan(lasting = true) != null || dealHelps() || canGetFurther()
}

// Whether any table moves and deals can reach from this one gets lastingly further (see settledFurtherThan), looking
// through up to REACH_LIMIT of them; past that, it might
internal fun Table.canGetFurther(): Boolean {
    val reached = hashSetOf(this)
    val frontier = ArrayDeque(listOf(this))
    while (frontier.isNotEmpty()) {
        val table = frontier.removeLast()
        val next = table.candidateMoves().map { table.move(it.from, it.index, it.to) } + (if (table.canDeal) listOf(table.dealt()) else emptyList())
        for (after in next) {
            if (!reached.add(after)) {
                continue
            }
            if (after.settledFurtherThan(this) || reached.size >= REACH_LIMIT) {
                return true
            }
            frontier.addLast(after)
        }
    }
    return false
}

// Whether findMove's move is worth a hint: it doesn't lead back to a table in seen, and once the game is wandering, it
// gets lastingly further
internal fun Table.usefulMove(move: Move, seen: Set<Table>, wandering: Boolean = seen.size >= WANDER_LIMIT): Boolean {
    val after = move(move.from, move.index, move.to)
    return after !in seen && (!wandering || after.settledFurtherThan(this))
}

internal fun Table.leadsSomewhereNew(move: Move, seen: Set<Table>) = move(move.from, move.index, move.to) !in seen

// The fewest moves, up to a few, that together get further (or, if lasting, lastingly further), without passing through
// a table in seen: such as moving a card to a free cell so the one under it can go onto another
// column and uncover a card that goes up
internal fun Table.plan(seen: Set<Table> = emptySet(), lasting: Boolean = false): List<Move>? {
    val reached = hashSetOf(this)
    var looked = 0
    var frontier = listOf(this to emptyList<Move>())
    repeat(PLAN_DEPTH) {
        val next = mutableListOf<Pair<Table, List<Move>>>()
        for ((table, path) in frontier) {
            for (move in table.candidateMoves()) {
                val after = table.move(move.from, move.index, move.to)
                if (after in seen || !reached.add(after)) {
                    continue
                }
                if (if (lasting) after.settledFurtherThan(this) else after.gotFurtherThan(this)) {
                    return path + move
                }
                if (++looked >= PLAN_TABLES) {
                    return null
                }
                next += after to path + move
            }
        }
        frontier = next
    }
    return null
}

// Whether a move got somewhere from start: lastingly (see settledFurtherThan), or by emptying a lower stack
internal fun Table.gotFurtherThan(start: Table): Boolean =
    settledFurtherThan(start) || lower.count { it.isEmpty() } > start.lower.count { it.isEmpty() }

// Whether more cards are up, or fewer face down, in the blind or in the deck and deal than at start, none of which play
// can take back
internal fun Table.settledFurtherThan(start: Table): Boolean =
    upper.sumOf { it.size } > start.upper.sumOf { it.size } || hidden.sum() < start.hidden.sum() || blind.size < start.blind.size ||
        deck.size + deal.size < start.deck.size + start.deal.size

// Any move to a table not in seen, the ones most likely to help first: playing from the blind or deal, then between lower
// stacks, then to a free cell, then back from one
internal fun Table.anyMove(seen: Set<Table> = emptySet()): Move? = candidateMoves().filter { leadsSomewhereNew(it, seen) }.minByOrNull {
    when {
        it.from.pile == Pile.Blind || it.from.pile == Pile.Deal -> 0
        it.from.pile == Pile.Lower && it.to.pile == Pile.Lower -> 1
        it.to.pile == Pile.Cell -> 2
        else -> 3
    }
}

// Whether dealing would let a card be played, to a table not in seen: in Suze and Klondike, one the deck turns up as it's
// dealt through, and in Spider, any deal, as the deck only gets smaller
internal fun Table.dealHelps(seen: Set<Table> = emptySet()): Boolean = when (variant) {
    Variant.FreeCell -> false
    Variant.Spider -> canDeal
    else -> {
        // Through the deck and the deal turned back over, until it's back where it started
        var table = dealt()
        var helps = false
        for (step in 0 until 2 * (deck.size + deal.size) + 3) {
            if (table == this) {
                break
            }
            val to = table.deal.lastOrNull()?.let { table.destinationFor(it, Pile.Deal) }
            if (to != null && table.leadsSomewhereNew(Move(Spot.Deal, table.deal.lastIndex, to), seen)) {
                helps = true
                break
            }
            table = table.dealt()
        }
        helps
    }
}

// Every move that changes something.  A card or run going to an empty stack goes only to the first of its kind, as the
// others would leave the same table, and a whole lower stack doesn't move to an empty one, nor a card between free
// cells, which only swap places.
internal fun Table.candidateMoves(): List<Move> {
    val moves = mutableListOf<Move>()
    for (from in spots) {
        if (from.pile == Pile.Upper || from.pile == Pile.Deck) {
            continue
        }
        val stack = cards(from)
        for (i in stack.indices.reversed()) {
            // Only a top card leaves anything but a lower stack, and only a run moves together
            if (i != stack.lastIndex && (from.pile != Pile.Lower || !isRun(from, i))) {
                break
            }
            val emptyTried = mutableSetOf<Pile>()
            for (to in spots) {
                if (to == from || (from.pile == Pile.Cell && to.pile == Pile.Cell)) {
                    continue
                }
                if (cards(to).isEmpty()) {
                    if (i == 0 && from.pile == Pile.Lower && to.pile == Pile.Lower || !emptyTried.add(to.pile)) {
                        continue
                    }
                }
                if (canMove(from, i, to)) {
                    moves += Move(from, i, to)
                }
            }
        }
    }
    return moves
}

// The tables a game has been through since it last got lastingly further: since a card went up, turned over or left the
// blind, deck or deal for good, or since the game was dealt or a turn undone took one of those back.  Hint steers clear of them.
// An emptied lower stack doesn't count, as filling it again would start them over and let hints go round in circles.
class Visited {
    private var since: Table? = null
    private val tables = hashSetOf<Table>()

    val seen: Set<Table> get() = tables

    fun add(table: Table) {
        val start = since
        if (start == null || table.settledFurtherThan(start) || start.settledFurtherThan(table) || table.variant != start.variant ||
            tables.size >= MAX_VISITED) {
            since = table
            tables.clear()
        }
        tables += table
    }

    private companion object {
        // A new deal that gets no further than the last (say, a FreeCell game started before a card went up) doesn't
        // clear them, so they're let go at this many
        const val MAX_VISITED = 5000
    }
}
