package net.dseelig.suzesolitaire.game

import java.util.PriorityQueue

// Finds a way to win a FreeCell game from a table, so Hint can point along it, as the iOS app does (its
// FreeCellSolver.swift).  Every card is face up, so the solver knows all a player does.  It searches the tables moves
// lead to, the most promising first (see promise), each card that's safe to put up going up as soon as it can (see
// putUpSafeCards), until it finds a win or has looked at SEARCH_LIMIT tables, then again weighing tables up another way
// (see GUESSES).  The win isn't the shortest, but it wins.
class FreeCellSolver(table: Table) {

    sealed interface Outcome {
        // The moves that win, in turn
        data class Win(val moves: List<Move>) : Outcome
        // No moves win
        data object Lost : Outcome
        // It gave up looking
        data object Unknown : Outcome
    }

    // How promise weighs up a table.  Each of GUESSES wins deals the others are slow to, so the solver tries them in
    // turn.
    data class Guess(val left: Int, val buried: Int, val soon: Int, val cells: Int, val breaks: Int, val empty: Int)

    // A table as the solver sees it: each card its id, 0-51, each free cell its card or -1, and for each suit, the rank
    // up on its upper stack and which upper stack that is, or -1 before its Ace goes up
    private class State(val columns: List<List<Int>>, val cells: IntArray, val home: IntArray, val upper: IntArray) {

        // The same for tables that differ only in which column or free cell is which
        val key: String by lazy {
            buildString {
                cells.sorted().forEach { append((it + 2).toChar()) }
                columns.map { column -> column.joinToString("") { (it + 2).toChar().toString() } }.sorted().forEach {
                    append(0.toChar())
                    append(it)
                }
            }
        }

        val isWon: Boolean get() = home.all { it == 13 }

        fun copy() = State(columns.map { it.toMutableList() }, cells.copyOf(), home.copyOf(), upper.copyOf())

        fun canGoUp(card: Int) = home[suit(card)] == rank(card) - 1

        // Whether nothing could still want to go on a card up there: the cards of the other color a rank below it are
        // up already
        fun isSafeUp(card: Int): Boolean {
            val rank = rank(card)
            val others = if (isRed(card)) listOf(0, 3) else listOf(1, 2)
            return rank <= 2 || others.all { home[it] >= rank - 1 }
        }

        // How many cards can move together to a column: one for each empty free cell and one more, doubled for each
        // empty column besides it
        fun capacity(toEmpty: Boolean): Int {
            val empty = columns.count { it.isEmpty() } - if (toEmpty) 1 else 0
            return (cells.count { it < 0 } + 1) shl maxOf(0, empty)
        }

        // How many cards at the top of a column count down in alternating colors
        fun runLength(column: Int): Int {
            val stack = columns[column]
            var length = if (stack.isEmpty()) 0 else 1
            while (length < stack.size && goesOn(stack[stack.size - length], stack[stack.size - length - 1])) {
                length += 1
            }
            return length
        }

        fun putUp(card: Int): Spot {
            val suit = suit(card)
            if (upper[suit] < 0) {
                upper[suit] = (0 until 4).first { it !in upper }
            }
            home[suit] += 1
            return Spot.upper(upper[suit])
        }

        @Suppress("UNCHECKED_CAST")
        fun column(i: Int) = columns[i] as MutableList<Int>

        // Puts each card that can safely go up there, as a player would without losing anything
        fun putUpSafeCards(moves: MutableList<Move>) {
            var going = true
            while (going) {
                going = false
                for (i in cells.indices) {
                    val card = cells[i]
                    if (card >= 0 && canGoUp(card) && isSafeUp(card)) {
                        moves += Move(Spot.cell(i), 0, putUp(card))
                        cells[i] = -1
                        going = true
                    }
                }
                for (i in columns.indices) {
                    val top = columns[i].lastOrNull() ?: continue
                    if (canGoUp(top) && isSafeUp(top)) {
                        moves += Move(Spot.lower(i), columns[i].size - 1, putUp(top))
                        column(i).removeAt(columns[i].size - 1)
                        going = true
                    }
                }
            }
        }

        // The tables each move leads to, with the move and any cards that then go up safely
        fun successors(): List<Pair<List<Move>, State>> {
            val next = mutableListOf<Pair<List<Move>, State>>()
            fun add(from: Spot, index: Int, to: Spot?, change: (State) -> Spot?) {
                val state = copy()
                // A card going up goes to its suit's upper stack, known once the move is made
                val moves = mutableListOf(Move(from, index, change(state) ?: to!!))
                state.putUpSafeCards(moves)
                next += moves to state
            }
            val firstEmptyColumn = columns.indexOfFirst { it.isEmpty() }
            val firstEmptyCell = cells.indexOfFirst { it < 0 }
            // Up
            for (i in cells.indices) {
                val card = cells[i]
                if (card >= 0 && canGoUp(card)) {
                    add(Spot.cell(i), 0, null) { state -> state.cells[i] = -1; state.putUp(card) }
                }
            }
            for (i in columns.indices) {
                val top = columns[i].lastOrNull() ?: continue
                if (canGoUp(top)) {
                    add(Spot.lower(i), columns[i].size - 1, null) { state -> state.column(i).removeAt(columns[i].size - 1); state.putUp(top) }
                }
            }
            // Runs between columns: onto the card each fits, or any number that can go to an empty column, short of the
            // whole column.  Every move counts, so a game the solver can't win is lost.
            for (from in columns.indices) {
                val stack = columns[from]
                if (stack.isEmpty()) {
                    continue
                }
                val run = runLength(from)
                for (to in columns.indices) {
                    if (to == from) {
                        continue
                    }
                    val under = columns[to].lastOrNull()
                    val counts = if (under != null) {
                        listOfNotNull((1..run).firstOrNull { goesOn(stack[stack.size - it], under) }?.takeIf { it <= capacity(toEmpty = false) })
                    }
                    else if (to == firstEmptyColumn) {
                        (minOf(run, capacity(toEmpty = true)) downTo 1).filter { it < stack.size }
                    }
                    else {
                        emptyList()
                    }
                    for (count in counts) {
                        add(Spot.lower(from), stack.size - count, Spot.lower(to)) { state ->
                            state.column(to).addAll(stack.takeLast(count))
                            repeat(count) { state.column(from).removeAt(state.columns[from].size - 1) }
                            null
                        }
                    }
                }
            }
            // From a free cell to a column
            for (i in cells.indices) {
                val card = cells[i]
                if (card < 0) {
                    continue
                }
                for (to in columns.indices) {
                    val under = columns[to].lastOrNull()
                    if (if (under != null) goesOn(card, under) else to == firstEmptyColumn) {
                        add(Spot.cell(i), 0, Spot.lower(to)) { state -> state.cells[i] = -1; state.column(to).add(card); null }
                    }
                }
            }
            // To a free cell
            if (firstEmptyCell >= 0) {
                for (from in columns.indices) {
                    val top = columns[from].lastOrNull() ?: continue
                    add(Spot.lower(from), columns[from].size - 1, Spot.cell(firstEmptyCell)) { state ->
                        state.column(from).removeAt(columns[from].size - 1)
                        state.cells[firstEmptyCell] = top
                        null
                    }
                }
            }
            return next
        }

        // How far from won it looks, lower the better, as a guess weighs it up: the cards not up yet, the cards on top
        // of each card due to go up soon, the free cells in use, the cards that don't go on the one under them, and the
        // empty columns, which count against
        fun promise(guess: Guess): Int {
            var buried = 0
            var breaks = 0
            for (column in columns) {
                column.forEachIndexed { i, card ->
                    if (rank(card) - home[suit(card)] <= guess.soon) {
                        buried += column.size - 1 - i
                    }
                    if (i > 0 && !goesOn(card, column[i - 1])) {
                        breaks += 1
                    }
                }
            }
            return (52 - home.sum()) * guess.left + buried * guess.buried + cells.count { it >= 0 } * guess.cells +
                breaks * guess.breaks - columns.count { it.isEmpty() } * guess.empty
        }
    }

    private val start = State(
        table.lower.map { stack -> stack.map { it.id }.toMutableList() },
        table.cells.map { it.firstOrNull()?.id ?: -1 }.toIntArray(),
        IntArray(4) { suit -> table.upper.firstOrNull { it.firstOrNull()?.suit?.ordinal == suit }?.size ?: 0 },
        IntArray(4) { suit -> table.upper.indexOfFirst { it.firstOrNull()?.suit?.ordinal == suit } },
    )

    fun solve(limit: Int = SEARCH_LIMIT): Outcome {
        for (guess in GUESSES) {
            val outcome = solve(guess, limit)
            if (outcome != Outcome.Unknown) {
                return outcome
            }
        }
        return Outcome.Unknown
    }

    fun solve(guess: Guess, limit: Int): Outcome {
        val start = start.copy()
        val opening = mutableListOf<Move>()
        start.putUpSafeCards(opening)
        if (start.isWon) {
            return Outcome.Win(opening)
        }
        // Each table found, with the one before it and the moves between them
        val states = mutableListOf(start)
        val parents = mutableListOf(-1)
        val steps = mutableListOf<List<Move>>(opening)
        val seen = hashSetOf(start.key)
        // The tables still to look at, the most promising first, and of those, the first found
        val queue = PriorityQueue<LongArray>(compareBy<LongArray>({ it[0] }, { it[1] }))
        queue += longArrayOf(start.promise(guess).toLong(), 0)
        var looked = 0
        while (queue.isNotEmpty()) {
            val node = queue.poll()[1].toInt()
            looked += 1
            if (looked > limit) {
                return Outcome.Unknown
            }
            for ((moves, state) in states[node].successors()) {
                if (!seen.add(state.key)) {
                    continue
                }
                states += state
                parents += node
                steps += moves
                if (state.isWon) {
                    val path = mutableListOf<List<Move>>()
                    var at = states.size - 1
                    while (at >= 0) {
                        path += steps[at]
                        at = parents[at]
                    }
                    return Outcome.Win(path.reversed().flatten())
                }
                queue += longArrayOf(state.promise(guess).toLong(), states.size - 1L)
            }
        }
        return Outcome.Lost
    }

    companion object {
        // How many tables it looks at with each guess before giving up.  Together they win almost every deal, nearly
        // all in a fraction of a second.
        const val SEARCH_LIMIT = 20_000

        val GUESSES = listOf(
            Guess(left = 4, buried = 2, soon = 2, cells = 2, breaks = 0, empty = 8),
            Guess(left = 6, buried = 2, soon = 1, cells = 2, breaks = 0, empty = 4),
            Guess(left = 8, buried = 1, soon = 2, cells = 2, breaks = 1, empty = 2),
        )

        private fun suit(card: Int) = card / 13
        private fun rank(card: Int) = card % 13 + 1
        private fun isRed(card: Int) = card / 13 in 1..2
        private fun goesOn(card: Int, under: Int) = rank(card) == rank(under) - 1 && isRed(card) != isRed(under)
    }
}
