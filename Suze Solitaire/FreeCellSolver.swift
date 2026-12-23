//
//  FreeCellSolver.swift
//  Suze Solitaire
//

// Finds a way to win a FreeCell game from a table, so Hint can point along it, as the Android app does (its
// game/FreeCellSolver.kt).  Every card is face up, so the solver knows all a player does.  It searches the tables moves
// lead to, the most promising first (see promise), each card that's safe to put up going up as soon as it can (see
// putUpSafeCards), until it finds a win or has looked at searchLimit tables, then again weighing tables up another way
// (see guesses).  The win isn't the shortest, but it wins.
struct FreeCellSolver {

    enum Outcome: Equatable {
        // The moves that win, in turn
        case win([Move])
        // No moves win
        case lost
        // It gave up looking
        case unknown
    }

    // How many tables it looks at with each guess before giving up.  Together they win almost every deal, nearly all
    // in a fraction of a second.
    static let searchLimit = 20_000

    // A table as the solver sees it: each card its id, 0-51, each free cell its card or none, and for each suit, the
    // rank up on its upper stack and which upper stack that is, or -1 before its Ace goes up
    struct State {
        var columns: [[Int]]
        var cells: [Int]
        var home: [Int]
        var upper: [Int]

        // The same for tables that differ only in which column or free cell is which
        var key: [Int] {
            var key = self.cells.sorted()
            for column in self.columns.sorted(by: { $0.lexicographicallyPrecedes($1) }) {
                key.append(-2)
                key.append(contentsOf: column)
            }
            return key
        }

        var isWon: Bool { self.home.allSatisfy { $0 == 13 } }

        static func suit(_ card: Int) -> Int { card / 13 }
        static func rank(_ card: Int) -> Int { card % 13 + 1 }
        static func isRed(_ card: Int) -> Bool { (1...2).contains(card / 13) }
        static func goesOn(_ card: Int, _ under: Int) -> Bool {
            rank(card) == rank(under) - 1 && isRed(card) != isRed(under)
        }

        func canGoUp(_ card: Int) -> Bool { self.home[State.suit(card)] == State.rank(card) - 1 }

        // Whether nothing could still want to go on a card up there: the cards of the other color a rank below it are
        // up already
        func isSafeUp(_ card: Int) -> Bool {
            let rank = State.rank(card)
            let others = State.isRed(card) ? [0, 3] : [1, 2]
            return rank <= 2 || others.allSatisfy { self.home[$0] >= rank - 1 }
        }

        // How many cards can move together to a column: one for each empty free cell and one more, doubled for each
        // empty column besides it
        func capacity(toEmpty: Bool) -> Int {
            let empty = self.columns.filter { $0.isEmpty }.count - (toEmpty ? 1 : 0)
            return (self.cells.filter { $0 < 0 }.count + 1) << max(0, empty)
        }

        // How many cards at the top of a column count down in alternating colors
        func runLength(_ column: Int) -> Int {
            let stack = self.columns[column]
            var length = stack.isEmpty ? 0 : 1
            while length < stack.count && State.goesOn(stack[stack.count - length], stack[stack.count - length - 1]) {
                length += 1
            }
            return length
        }

        mutating func putUp(_ card: Int) -> Spot {
            let suit = State.suit(card)
            if self.upper[suit] < 0 {
                self.upper[suit] = (0..<4).first { !self.upper.contains($0) }!
            }
            self.home[suit] += 1
            return .upper(self.upper[suit])
        }

        // Puts each card that can safely go up there, as a player would without losing anything
        mutating func putUpSafeCards(_ moves: inout [Move]) {
            var going = true
            while going {
                going = false
                for i in self.cells.indices where self.cells[i] >= 0 && self.canGoUp(self.cells[i]) && self.isSafeUp(self.cells[i]) {
                    moves.append(Move(from: .cell(i), index: 0, to: self.putUp(self.cells[i])))
                    self.cells[i] = -1
                    going = true
                }
                for i in self.columns.indices {
                    if let top = self.columns[i].last, self.canGoUp(top), self.isSafeUp(top) {
                        moves.append(Move(from: .lower(i), index: self.columns[i].count - 1, to: self.putUp(top)))
                        self.columns[i].removeLast()
                        going = true
                    }
                }
            }
        }

        // The tables each move leads to, with the move and any cards that then go up safely
        func successors() -> [([Move], State)] {
            var next = [([Move], State)]()
            func add(_ move: Move, _ change: (inout State) -> Void) {
                var state = self
                change(&state)
                var moves = [move]
                state.putUpSafeCards(&moves)
                next.append((moves, state))
            }
            let firstEmptyColumn = self.columns.indices.first { self.columns[$0].isEmpty }
            let firstEmptyCell = self.cells.indices.first { self.cells[$0] < 0 }
            // Up
            for i in self.cells.indices where self.cells[i] >= 0 && self.canGoUp(self.cells[i]) {
                add(Move(from: .cell(i), index: 0, to: .upper(0))) { state in
                    state.cells[i] = -1
                    _ = state.putUp(self.cells[i])
                }
            }
            for i in self.columns.indices {
                if let top = self.columns[i].last, self.canGoUp(top) {
                    add(Move(from: .lower(i), index: self.columns[i].count - 1, to: .upper(0))) { state in
                        state.columns[i].removeLast()
                        _ = state.putUp(top)
                    }
                }
            }
            // Runs between columns: onto the card each fits, or any number that can go to an empty column, short of the
            // whole column.  Every move counts, so a game the solver can't win is lost.
            for from in self.columns.indices where !self.columns[from].isEmpty {
                let stack = self.columns[from]
                let run = self.runLength(from)
                for to in self.columns.indices where to != from {
                    var counts = [Int]()
                    if let under = self.columns[to].last {
                        if let count = (1...run).first(where: { State.goesOn(stack[stack.count - $0], under) }), count <= self.capacity(toEmpty: false) {
                            counts = [count]
                        }
                    }
                    else if to == firstEmptyColumn {
                        counts = Array((1...min(run, self.capacity(toEmpty: true))).reversed()).filter { $0 < stack.count }
                    }
                    for count in counts {
                        add(Move(from: .lower(from), index: stack.count - count, to: .lower(to))) { state in
                            state.columns[to] += stack.suffix(count)
                            state.columns[from].removeLast(count)
                        }
                    }
                }
            }
            // From a free cell to a column
            for i in self.cells.indices where self.cells[i] >= 0 {
                let card = self.cells[i]
                for to in self.columns.indices where self.columns[to].last.map({ State.goesOn(card, $0) }) ?? (to == firstEmptyColumn) {
                    add(Move(from: .cell(i), index: 0, to: .lower(to))) { state in
                        state.cells[i] = -1
                        state.columns[to].append(card)
                    }
                }
            }
            // To a free cell
            if let cell = firstEmptyCell {
                for from in self.columns.indices {
                    if let top = self.columns[from].last {
                        add(Move(from: .lower(from), index: self.columns[from].count - 1, to: .cell(cell))) { state in
                            state.columns[from].removeLast()
                            state.cells[cell] = top
                        }
                    }
                }
            }
            return next.map { moves, state in
                // A card going up goes to its suit's upper stack, known once the move is made
                (moves.enumerated().map { i, move in
                    i == 0 && move.to.pile == .upper ? Move(from: move.from, index: move.index, to: .upper(state.upper[State.suit(self.card(at: move))])) : move
                }, state)
            }
        }

        func card(at move: Move) -> Int {
            move.from.pile == .cell ? self.cells[move.from.index] : self.columns[move.from.index][move.index]
        }

        // How far from won it looks, lower the better, as a guess weighs it up: the cards not up yet, the cards on top
        // of each card due to go up soon, the free cells in use, the cards that don't go on the one under them, and the
        // empty columns, which count against
        func promise(_ guess: Guess) -> Int {
            var buried = 0, breaks = 0
            for column in self.columns {
                for (i, card) in column.enumerated() where State.rank(card) - self.home[State.suit(card)] <= guess.soon {
                    buried += column.count - 1 - i
                }
                for i in column.indices.dropFirst() where !State.goesOn(column[i], column[i - 1]) {
                    breaks += 1
                }
            }
            return (52 - self.home.reduce(0, +)) * guess.left + buried * guess.buried + self.cells.filter { $0 >= 0 }.count * guess.cells
                + breaks * guess.breaks - self.columns.filter { $0.isEmpty }.count * guess.empty
        }
    }

    // How promise weighs up a table.  Each of guesses wins deals the others are slow to, so the solver tries them in turn.
    struct Guess {
        let left, buried, soon, cells, breaks, empty: Int
    }

    static let guesses = [Guess(left: 4, buried: 2, soon: 2, cells: 2, breaks: 0, empty: 8),
                          Guess(left: 6, buried: 2, soon: 1, cells: 2, breaks: 0, empty: 4),
                          Guess(left: 8, buried: 1, soon: 2, cells: 2, breaks: 1, empty: 2)]

    let start: State

    init(_ table: Table) {
        self.start = State(columns: table.lower.map { $0.map(\.id) },
                           cells: table.cells.map { $0.first?.id ?? -1 },
                           home: (0..<4).map { suit in table.upper.first { $0.first?.suit == suit }?.count ?? 0 },
                           upper: (0..<4).map { suit in table.upper.firstIndex { $0.first?.suit == suit } ?? -1 })
    }

    func solve(limit: Int = FreeCellSolver.searchLimit) -> Outcome {
        for guess in FreeCellSolver.guesses {
            let outcome = self.solve(guess, limit: limit)
            if outcome != .unknown {
                return outcome
            }
        }
        return .unknown
    }

    func solve(_ guess: Guess, limit: Int) -> Outcome {
        var start = self.start
        var opening = [Move]()
        start.putUpSafeCards(&opening)
        if start.isWon {
            return .win(opening)
        }
        // Each table found, with the one before it and the moves between them
        var states = [start]
        var parents = [-1]
        var steps = [opening]
        var seen: Set<[Int]> = [start.key]
        var queue = Heap()
        queue.push(start.promise(guess), 0)
        var looked = 0
        while let node = queue.pop() {
            looked += 1
            if looked > limit {
                return .unknown
            }
            for (moves, state) in states[node].successors() where seen.insert(state.key).inserted {
                states.append(state)
                parents.append(node)
                steps.append(moves)
                if state.isWon {
                    var path = [[Move]]()
                    var at = states.count - 1
                    while at >= 0 {
                        path.append(steps[at])
                        at = parents[at]
                    }
                    return .win(path.reversed().flatMap { $0 })
                }
                queue.push(state.promise(guess), states.count - 1)
            }
        }
        return .lost
    }

    // The tables still to look at, the most promising first, and of those, the first found
    struct Heap {
        private var items = [(priority: Int, order: Int, node: Int)]()
        private var count = 0

        mutating func push(_ priority: Int, _ node: Int) {
            self.count += 1
            self.items.append((priority, self.count, node))
            var i = self.items.count - 1
            while i > 0 {
                let parent = (i - 1) / 2
                if !self.precedes(i, parent) {
                    break
                }
                self.items.swapAt(i, parent)
                i = parent
            }
        }

        mutating func pop() -> Int? {
            guard let first = self.items.first else {
                return nil
            }
            let last = self.items.removeLast()
            if !self.items.isEmpty {
                self.items[0] = last
                var i = 0
                while true {
                    let left = 2 * i + 1, right = left + 1
                    var best = i
                    if left < self.items.count && self.precedes(left, best) { best = left }
                    if right < self.items.count && self.precedes(right, best) { best = right }
                    if best == i {
                        break
                    }
                    self.items.swapAt(i, best)
                    i = best
                }
            }
            return first.node
        }

        private func precedes(_ a: Int, _ b: Int) -> Bool {
            (self.items[a].priority, self.items[a].order) < (self.items[b].priority, self.items[b].order)
        }
    }
}
