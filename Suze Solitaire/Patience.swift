//
//  Patience.swift
//  Suze Solitaire
//

import Foundation

// The rules of the well-known games, as Table uses them for any variant but Suze, the same as the Android app's
// Patience.kt.  Each builds its upper stacks (foundations) from Ace to King, without going round, and its lower stacks
// (columns) down:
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
extension Table {

    // Deals a new game of variant (not Suze) using generator.  Spider plays with suits suits, and Klondike deals draw
    // cards at a time.
    static func deal<G: RandomNumberGenerator>(_ variant: Variant, suits: Int = 4, draw: Int = 1, using generator: inout G) -> Table {
        switch variant {
            case .klondike:
                return Table.klondike(PlayingCard.all.shuffled(using: &generator), draw: draw)
            case .freeCell:
                let cards = PlayingCard.all.shuffled(using: &generator)
                let lower = (0..<8).map { column in cards.indices.filter { $0 % 8 == column }.map { cards[$0] } }
                return Table(blind: [], deck: [], deal: [], upper: Array(repeating: [], count: 4), lower: lower, starter: 1,
                             variant: variant, cells: Array(repeating: [], count: 4), hidden: Array(repeating: 0, count: 8))
            case .spider:
                let cards = Table.spiderDeck(suits: suits).shuffled(using: &generator)
                var next = 0
                let lower = (0..<10).map { i -> [PlayingCard] in
                    let count = i < 4 ? 6 : 5
                    defer { next += count }
                    return Array(cards[next..<(next + count)])
                }
                return Table(blind: [], deck: Array(cards[next...]), deal: [], upper: Array(repeating: [], count: 8), lower: lower,
                             starter: 1, variant: variant, hidden: lower.map { $0.count - 1 }, suits: suits)
            case .suze:
                return Table.deal(PlayingCard.all.shuffled(using: &generator))
        }
    }

    // Klondike dealt from shuffled: the columns from the first 28 cards, a column at a time, and the rest the deck,
    // the last card on top
    static func klondike(_ shuffled: [PlayingCard], draw: Int = 1) -> Table {
        var next = 0
        let lower = (0..<7).map { i -> [PlayingCard] in
            defer { next += i + 1 }
            return Array(shuffled[next..<(next + i + 1)])
        }
        return Table(blind: [], deck: Array(shuffled[next...]), deal: [], upper: Array(repeating: [], count: 4), lower: lower,
                     starter: 1, variant: .klondike, hidden: Array(0..<7), draw: draw)
    }

    static func deal(_ variant: Variant, suits: Int = 4, draw: Int = 1) -> Table {
        var generator = SystemRandomNumberGenerator()
        return Table.deal(variant, suits: suits, draw: draw, using: &generator)
    }

    // Spider's 104 cards: two whole decks, or with two suits four decks' Spades and Hearts, or with one suit eight
    // decks' Spades
    static func spiderDeck(suits: Int) -> [PlayingCard] {
        let played = suits == 1 ? [3] : suits == 2 ? [3, 2] : [0, 1, 2, 3]
        let copies = 8 / played.count
        return (0..<copies).flatMap { copy in played.flatMap { suit in (1...13).map { PlayingCard.of($0, suit, copy: copy) } } }
    }

    var patienceIsValid: Bool {
        let all = self.spots.flatMap(self.cards)
        let expected = self.variant == .spider ? Table.spiderDeck(suits: self.suits) : PlayingCard.all
        let shape: Bool
        switch self.variant {
            case .klondike:
                shape = self.upper.count == 4 && self.lower.count == 7 && self.cells.isEmpty && [1, 3].contains(self.draw)
            case .freeCell:
                shape = self.upper.count == 4 && self.lower.count == 8 && self.cells.count == 4 && self.cells.allSatisfy { $0.count <= 1 } &&
                    self.deck.isEmpty && self.deal.isEmpty
            case .spider:
                shape = self.upper.count == 8 && self.lower.count == 10 && self.cells.isEmpty && self.deal.isEmpty &&
                    self.upper.allSatisfy { $0.isEmpty || $0.count == 13 }
            case .suze:
                shape = false
        }
        return shape && all.count == expected.count && Set(all) == Set(expected) && self.starter == 1 &&
            self.hidden.count == self.lower.count && self.lower.indices.allSatisfy { (0...max(0, self.lower[$0].count - 1)).contains(self.hidden[$0]) } &&
            self.upper.allSatisfy { stack in stack.enumerated().allSatisfy { i, card in card.rank == i + 1 && card.suit == stack[0].suit } }
    }

    // Whether card, on top of a stack of kind from, may go on top of to
    func patienceAccepts(_ card: PlayingCard, from: Pile, to: Spot) -> Bool {
        if from == .upper || from == .deck || from == .blind {
            return false
        }
        let onTop = self.cards(to).last
        switch to.pile {
            case .upper:
                guard self.variant != .spider else {
                    return false
                }
                guard let onTop = onTop else {
                    return card.rank == 1
                }
                return card.suit == onTop.suit && card.rank == onTop.rank + 1
            case .lower:
                guard let onTop = onTop else {
                    return self.variant != .klondike || card.rank == 13
                }
                if self.variant == .spider {
                    return card.rank == onTop.rank - 1
                }
                return card.isRed != onTop.isRed && card.rank == onTop.rank - 1
            case .cell:
                return onTop == nil
            default:
                return false
        }
    }

    // Whether the cards in a lower stack from index up are face up and count down: in alternating colors, or in Spider
    // in one suit
    func patienceIsRun(_ spot: Spot, _ index: Int) -> Bool {
        let stack = self.cards(spot)
        guard stack.indices.contains(index), self.isFaceUp(spot, index) else {
            return false
        }
        let run = stack[index...]
        return zip(run, run.dropFirst()).allSatisfy { below, above in
            above.rank == below.rank - 1 && (self.variant == .spider ? above.suit == below.suit : above.isRed != below.isRed)
        }
    }

    // How many cards FreeCell lets move together to to: a card for each free cell and one more, doubled for each empty
    // column besides to
    func freeCellCapacity(to: Spot) -> Int {
        let emptyColumns = self.lower.filter { $0.isEmpty }.count - (to.pile == .lower && self.cards(to).isEmpty ? 1 : 0)
        return (self.cells.filter { $0.isEmpty }.count + 1) << max(0, emptyColumns)
    }

    func patienceCanMove(_ from: Spot, _ index: Int, to: Spot) -> Bool {
        let stack = self.cards(from)
        guard stack.indices.contains(index), from != to, self.isFaceUp(from, index) else {
            return false
        }
        if index != stack.count - 1 {
            if from.pile != .lower || to.pile != .lower || !self.isRun(from, index) {
                return false
            }
            if self.variant == .freeCell && stack.count - index > self.freeCellCapacity(to: to) {
                return false
            }
        }
        return self.accepts(stack[index], from: from.pile, to: to)
    }

    // The moves of a card at a time that carry a FreeCell run where move takes it, as its free cells and empty columns
    // let it go: the cards above its first one to the free cells, that one across, and the rest after it from the cells;
    // or, for a longer run, the top of it across to an empty column that way, the rest across the same way, then the top
    // after it.  Any other move is a move of its own.
    func freeCellSteps(_ move: Move) -> [Move] {
        let count = self.cards(move.from).count - move.index
        guard self.variant == .freeCell, count > 1, self.canMove(move.from, move.index, to: move.to) else {
            return [move]
        }
        let cells = self.cellSpots.filter { self.cards($0).isEmpty }
        var steps = [Move]()
        var table = self
        func step(_ from: Spot, _ to: Spot) {
            let index = table.cards(from).count - 1
            steps.append(Move(from: from, index: index, to: to))
            table = table.move(from, index, to: to)
        }
        // Carries the top count cards of from to to, through the free cells and the empty columns in spare
        func carry(_ count: Int, _ from: Spot, _ to: Spot, _ spare: [Spot]) {
            if count <= cells.count + 1 {
                let used = cells.prefix(count - 1)
                used.forEach { step(from, $0) }
                step(from, to)
                used.reversed().forEach { step($0, to) }
                return
            }
            let via = spare[0]
            let rest = Array(spare.dropFirst())
            let top = min(count - 1, (cells.count + 1) << rest.count)
            carry(top, from, via, rest)
            carry(count - top, from, to, rest)
            carry(top, via, to, rest)
        }
        carry(count, move.from, move.to, self.lowerSpots.filter { $0 != move.to && self.cards($0).isEmpty })
        return steps
    }

    // The table after a move or deal: a face-down card on top of a column turns over, and in Spider a run from King to
    // Ace of one suit goes up
    func settled() -> Table {
        var table = self
        if self.variant == .spider {
            while let column = table.lower.indices.first(where: { table.completesRun($0) }) {
                let stack = table.lower[column]
                let up = table.upper.firstIndex { $0.isEmpty }!
                table = table.with(.lower(column), Array(stack.dropLast(13))).with(.upper(up), stack.suffix(13).reversed())
            }
        }
        let hidden = table.lower.indices.map { i in min(i < table.hidden.count ? table.hidden[i] : 0, max(0, table.lower[i].count - 1)) }
        table.hidden = hidden
        return table
    }

    // Whether the top 13 cards of a Spider column run from King to Ace in one suit, face up
    private func completesRun(_ column: Int) -> Bool {
        let stack = self.lower[column]
        return stack.count >= 13 && self.patienceIsRun(.lower(column), stack.count - 13) && stack[stack.count - 13].rank == 13
    }

    // Klondike deals one or three cards from the deck onto the deal, or turns the deal back over when the deck is empty.
    // Spider deals a card onto every column, if none is empty.
    func patienceDealt() -> Table {
        var table = self
        switch self.variant {
            case .klondike:
                if !self.deck.isEmpty {
                    let count = min(self.draw, self.deck.count)
                    table.deal = self.deal + self.deck.suffix(count).reversed()
                    table.deck = Array(self.deck.dropLast(count))
                }
                else {
                    table.deck = self.deal.reversed()
                    table.deal = []
                }
                return table
            case .spider:
                guard self.canDeal else {
                    return self
                }
                let dealing = Array(self.deck.suffix(self.lower.count).reversed())
                table.deck = Array(self.deck.dropLast(self.lower.count))
                for i in table.lower.indices where i < dealing.count {
                    table.lower[i].append(dealing[i])
                }
                return table.settled()
            default:
                return self
        }
    }

    // A move that gets somewhere: a card going up, or to a column from the deal or a free cell, or a run moving off a card
    // it couldn't equally sit on.  A run moving off a card it could sit on only swaps it between two matching cards, so
    // it doesn't count unless that uncovers a face-down card or lets the card under it go up.
    func patienceFindMove() -> Move? {
        for from in [Spot.deal] + self.cellSpots {
            let stack = self.cards(from)
            if let top = stack.last, let to = self.destination(for: top, from: from.pile) {
                return Move(from: from, index: stack.count - 1, to: to)
            }
        }
        for from in self.lowerSpots {
            let stack = self.cards(from)
            for i in stack.indices where self.isRun(from, i) {
                if i == stack.count - 1, let to = self.upperFor(stack[i], from: from.pile) {
                    return Move(from: from, index: i, to: to)
                }
                let below = i > 0 ? stack[i - 1] : nil
                for to in self.lowerSpots where to != from && self.canMove(from, i, to: to) {
                    let useful: Bool
                    if let below = below {
                        // Uncovers a face-down card, or one the run doesn't follow on from, or frees the one under it to go up
                        useful = !self.isFaceUp(from, i - 1) || !self.isRun(from, i - 1) ||
                            self.upperSpots.contains { self.accepts(below, from: .lower, to: $0) }
                    }
                    else {
                        // Empties a column
                        useful = !self.cards(to).isEmpty
                    }
                    if useful {
                        return Move(from: from, index: i, to: to)
                    }
                }
            }
        }
        // A card to a free cell that lets the card under it go up
        if let freeCell = self.cellSpots.first(where: { self.cards($0).isEmpty }) {
            for from in self.lowerSpots {
                let stack = self.cards(from)
                guard stack.count >= 2 else {
                    continue
                }
                let below = stack[stack.count - 2]
                if self.upperSpots.contains(where: { self.accepts(below, from: .lower, to: $0) }) {
                    return Move(from: from, index: stack.count - 1, to: freeCell)
                }
            }
        }
        return nil
    }

    // Every card left is face up and out of the deck, so they can all go up, lowest first
    var patienceWinIsCertain: Bool {
        if self.variant == .spider || !self.deck.isEmpty || !self.deal.isEmpty || self.hidden.contains(where: { $0 > 0 }) || self.isWon {
            return false
        }
        var table = self
        while let move = table.finishingMove() {
            table = table.move(move)
        }
        return table.isWon
    }

    func patiencePlayState(seen: Set<Table>) -> PlayState {
        // FreeCell says when it can't be won (see hint)
        guard self.variant == .freeCell || self.mightGetFurther() else {
            return .stuck
        }
        if self.findMove().map({ self.isUseful($0, seen: seen) }) == true || self.plan(seen: seen, lasting: seen.count >= Table.wanderLimit) != nil {
            return .canPlay
        }
        if self.dealHelps(seen: seen) {
            return .needsDeal
        }
        // FreeCell and Spider go on while any card can move, with a free cell or column to shuffle cards through
        return self.variant != .klondike && seen.count < Table.wanderLimit && self.anyMove(seen: seen) != nil ? .canPlay : .stuck
    }
}
