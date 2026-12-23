//
//  Hints.swift
//  Suze Solitaire
//

// What Hint points at: moves to make in turn, or the deck.  Or, in FreeCell, that no moves win from here any more.
enum Hint: Equatable {
    case moves([Move])
    case deal
    case cantWin
}

extension Table {

    // How far ahead Hint looks for moves that together get somewhere, and how many tables it looks at on the way, so it
    // answers at once
    static let planDepth  = 3
    static let planTables = 400
    // How many tables a game goes through without getting lastingly further before Hint suggests only moves that do
    static let wanderLimit = 60
    // How many tables canGetFurther looks through before taking it that the game still could
    static let reachLimit = 300

    // What Hint suggests.  In FreeCell, the moves that win, if the solver finds them (see FreeCellSolver), or that it
    // can't be won, so Hint can say so rather than lead on to a loss.  Otherwise,
    // so it always has something while anything new can be done: a move that gets somewhere (see
    // findMove); failing that, a few moves that together get somewhere (see plan); then dealing, if a card the deck
    // turns up could be played; then any other move; then dealing anyway.  None of them leads back to a table in seen,
    // the ones the game has been through since it last got lastingly further (see Visited), so following hints never
    // goes round in circles.  Nor do they wander on without getting anywhere: once seen reaches wanderLimit, Hint
    // suggests only moves that get lastingly further, and if there's none, there's no hint, and no moves left.  Nor is
    // there when no table it could lead to gets lastingly further, however the cards are shuffled about (see
    // canGetFurther).
    func hint(seen: Set<Table> = []) -> Hint? {
        if self.variant == .freeCell {
            switch FreeCellSolver(self).solve() {
                case .win(let moves) where !moves.isEmpty:       return .moves(moves)
                // With no move at all, it's No moves left, as in the other games
                case .lost where !self.candidateMoves().isEmpty: return .cantWin
                default:                                         break
            }
        }
        // Nor does it shuffle cards about when nothing it could lead to ever gets further (FreeCell's solver has
        // already said whether it can)
        guard self.variant == .freeCell || self.mightGetFurther() else {
            return nil
        }
        let wandering = seen.count >= Table.wanderLimit
        if let move = self.findMove(), self.isUseful(move, seen: seen) {
            return .moves([move])
        }
        if let plan = self.plan(seen: seen, lasting: wandering) {
            return .moves(plan)
        }
        if self.dealHelps(seen: seen) {
            return .deal
        }
        if wandering {
            return nil
        }
        if let move = self.anyMove(seen: seen) {
            return .moves([move])
        }
        return self.canDeal && !seen.contains(self.dealt()) ? .deal : nil
    }

    // Whether findMove's move is worth a hint: it doesn't lead back to a table in seen, and once the game is wandering,
    // it gets lastingly further
    func isUseful(_ move: Move, seen: Set<Table>) -> Bool {
        let after = self.move(move)
        return !seen.contains(after) && (seen.count < Table.wanderLimit || after.settledFurther(than: self))
    }

    // The fewest moves, up to a few, that together get further (or, if lasting, lastingly further), without passing
    // through a table in seen: such as moving a card to a free cell so the one under it can go onto another column and
    // uncover a card that goes up
    func plan(seen: Set<Table> = [], lasting: Bool = false) -> [Move]? {
        var reached: Set<Table> = [self]
        var looked = 0
        var frontier: [(table: Table, path: [Move])] = [(self, [])]
        for _ in 0..<Table.planDepth {
            var next: [(table: Table, path: [Move])] = []
            for (table, path) in frontier {
                for move in table.candidateMoves() {
                    let after = table.move(move)
                    guard !seen.contains(after), reached.insert(after).inserted else {
                        continue
                    }
                    if lasting ? after.settledFurther(than: self) : after.gotFurther(than: self) {
                        return path + [move]
                    }
                    looked += 1
                    if looked >= Table.planTables {
                        return nil
                    }
                    next.append((after, path + [move]))
                }
            }
            frontier = next
        }
        return nil
    }

    // Whether the game can still get lastingly further: soon, by findMove's move, a few moves (see plan) or dealing,
    // or else, looking through every table it can reach, at all
    func mightGetFurther() -> Bool {
        if let move = self.findMove(), self.move(move).settledFurther(than: self) {
            return true
        }
        return self.plan(lasting: true) != nil || self.dealHelps() || self.canGetFurther()
    }

    // Whether any table moves and deals can reach from this one gets lastingly further (see settledFurther), looking
    // through up to reachLimit of them; past that, it might
    func canGetFurther() -> Bool {
        var reached: Set<Table> = [self]
        var frontier = [self]
        while let table = frontier.popLast() {
            var next = table.candidateMoves().map { table.move($0) }
            if table.canDeal {
                next.append(table.dealt())
            }
            for after in next where reached.insert(after).inserted {
                if after.settledFurther(than: self) || reached.count >= Table.reachLimit {
                    return true
                }
                frontier.append(after)
            }
        }
        return false
    }

    // Whether a move got somewhere from start: lastingly (see settledFurther), or by emptying a lower stack
    func gotFurther(than start: Table) -> Bool {
        self.settledFurther(than: start) || self.lower.filter(\.isEmpty).count > start.lower.filter(\.isEmpty).count
    }

    // Whether more cards are up, or fewer face down, in the blind or in the deck and deal than at start, none of which
    // play can take back
    func settledFurther(than start: Table) -> Bool {
        func up(_ table: Table) -> Int { table.upper.reduce(0) { $0 + $1.count } }
        return up(self) > up(start) || self.hidden.reduce(0, +) < start.hidden.reduce(0, +) || self.blind.count < start.blind.count ||
            self.deck.count + self.deal.count < start.deck.count + start.deal.count
    }

    // Any move to a table not in seen, the ones most likely to help first: playing from the blind or deal, then between
    // lower stacks, then to a free cell, then back from one
    func anyMove(seen: Set<Table> = []) -> Move? {
        func rank(_ move: Move) -> Int {
            switch (move.from.pile, move.to.pile) {
                case (.blind, _), (.deal, _): return 0
                case (.lower, .lower):        return 1
                case (_, .cell):              return 2
                default:                      return 3
            }
        }
        return self.candidateMoves().filter { !seen.contains(self.move($0)) }.min { rank($0) < rank($1) }
    }

    // Whether dealing would let a card be played, to a table not in seen: in Suze and Klondike, one the deck turns up as
    // it's dealt through, and in Spider, any deal, as the deck only gets smaller
    func dealHelps(seen: Set<Table> = []) -> Bool {
        switch self.variant {
            case .freeCell: return false
            case .spider:   return self.canDeal
            default:
                // Through the deck and the deal turned back over, until it's back where it started
                var table = self.dealt()
                for _ in 0..<(2 * (self.deck.count + self.deal.count) + 3) where table != self {
                    if let top = table.deal.last, let to = table.destination(for: top, from: .deal),
                       !seen.contains(table.move(.deal, table.deal.count - 1, to: to)) {
                        return true
                    }
                    table = table.dealt()
                }
                return false
        }
    }

    // Every move that changes something.  A card or run going to an empty stack goes only to the first of its kind, as
    // the others would leave the same table, and a whole lower stack doesn't move to an empty one, nor a card between
    // free cells, which only swap places.
    func candidateMoves() -> [Move] {
        let spots = self.spots
        var moves: [Move] = []
        for from in spots where from.pile != .upper && from.pile != .deck {
            let stack = self.cards(from)
            for i in stack.indices.reversed() {
                // Only a top card leaves anything but a lower stack, and only a run moves together
                if i != stack.count - 1 && (from.pile != .lower || !self.isRun(from, i)) {
                    break
                }
                var emptyTried: Set<Pile> = []
                for to in spots where to != from && !(from.pile == .cell && to.pile == .cell) {
                    if self.cards(to).isEmpty {
                        if i == 0 && from.pile == .lower && to.pile == .lower || !emptyTried.insert(to.pile).inserted {
                            continue
                        }
                    }
                    if self.canMove(from, i, to: to) {
                        moves.append(Move(from: from, index: i, to: to))
                    }
                }
            }
        }
        return moves
    }
}

// The tables a game has been through since it last got lastingly further: since a card went up, turned over or left the
// blind, deck or deal for good, or since the game was dealt or a turn undone took one of those back.  Hint steers clear
// of them.  An emptied lower stack doesn't count, as filling it again would start them over and let hints go round in
// circles.
struct Visited {
    // A new deal that gets no further than the last (say, a FreeCell game started before a card went up) doesn't clear
    // them, so they're let go at this many
    static let maxVisited = 5000

    private var since: Table?
    private(set) var seen: Set<Table> = []

    mutating func add(_ table: Table) {
        if let start = self.since, !table.settledFurther(than: start), !start.settledFurther(than: table),
           table.variant == start.variant, self.seen.count < Visited.maxVisited {
            self.seen.insert(table)
            return
        }
        self.since = table
        self.seen  = [table]
    }
}
