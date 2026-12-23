//
//  Table.swift
//  Suze Solitaire
//

import Foundation

// The games' rules, apart from the views that show them, as the Android app has them (its game/Table.kt and
// Patience.kt).  ViewController asks a Table what can move where, what to hint and when the game is stuck, and makes
// its card views match the table a move or deal leaves.

// The games: Suze, the app's own, and three other well-known ones (see Patience.swift for their rules)
enum Variant: String, CaseIterable, Codable {
    case suze, klondike, freeCell, spider

    var title: String {
        switch self {
            case .suze:     return "Suze"
            case .klondike: return "Klondike"
            case .freeCell: return "FreeCell"
            case .spider:   return "Spider"
        }
    }

    var detail: String {
        switch self {
            case .suze:     return "The app's own, with a 13-card blind"
            case .klondike: return "The classic, dealt one or three at a time"
            case .freeCell: return "Every card face up, and four free cells"
            case .spider:   return "Two decks in ten columns"
        }
    }
}

// A card, numbered as the views' tags are (Clubs, Diamonds, Hearts, then Spades, Ace to King).  Spider plays with more
// than one deck, whose cards go on counting past 51: each card is the same as the card face below 52 it's a copy of.
struct PlayingCard: Hashable, Comparable, CustomStringConvertible {
    let id: Int

    // Which of the 52 faces it shows
    var face: Int { self.id % 52 }
    // 0 Clubs, 1 Diamonds, 2 Hearts, 3 Spades
    var suit: Int { self.face / 13 }
    // Ace is 1, King is 13
    var rank: Int { self.id % 13 + 1 }
    var isRed: Bool { self.suit == 1 || self.suit == 2 }

    // e.g. "Queen of Hearts"
    var name: String {
        let ranks = [1: "Ace", 11: "Jack", 12: "Queen", 13: "King"]
        return "\(ranks[self.rank] ?? String(self.rank)) of \(["Clubs", "Diamonds", "Hearts", "Spades"][self.suit])"
    }

    var description: String { self.name }

    static func < (a: PlayingCard, b: PlayingCard) -> Bool { a.id < b.id }

    static func of(_ rank: Int, _ suit: Int, copy: Int = 0) -> PlayingCard {
        PlayingCard(id: copy * 52 + suit * 13 + rank - 1)
    }

    static let all = (0..<52).map(PlayingCard.init)
}

// Cells are FreeCell's free cells.  The other games call their piles as Suze does: the deck and deal are the stock and
// waste, the upper stacks the foundations, and the lower stacks the columns.
enum Pile: Hashable {
    case blind, deck, deal, upper, lower, cell
}

// A place cards can be: the blind, deck or deal, or one of the upper or lower stacks or free cells
struct Spot: Hashable, CustomStringConvertible {
    let pile: Pile
    var index = 0

    static let blind = Spot(pile: .blind)
    static let deck  = Spot(pile: .deck)
    static let deal  = Spot(pile: .deal)
    static func upper(_ i: Int) -> Spot { Spot(pile: .upper, index: i) }
    static func lower(_ i: Int) -> Spot { Spot(pile: .lower, index: i) }
    static func cell(_ i: Int) -> Spot { Spot(pile: .cell, index: i) }

    var description: String { "\(self.pile) \(self.index)" }
}

// A card at a spot that can be moved somewhere useful, with the cards on top of it
struct Move: Equatable {
    let from: Spot
    let index: Int
    let to: Spot
}

enum PlayState: Equatable {
    // A card on the table can be played
    case canPlay
    // Only a card from further into the deck can be played
    case needsDeal
    // Nothing can be played, even going through the whole deck
    case stuck
}

// Where every card is.  Each list runs bottom to top, so the last card is the one showing on top.  starter is the rank
// of the card first dealt to the upper stacks, which every upper stack starts with: in Suze, whichever card is dealt
// there, and in the other games an Ace.  hidden counts the cards face down at the bottom of each lower stack in Klondike
// and Spider, suits how many suits Spider plays with, and draw how many cards Klondike deals at a time.
struct Table: Hashable {
    var blind: [PlayingCard]
    var deck: [PlayingCard]
    var deal: [PlayingCard]
    var upper: [[PlayingCard]]
    var lower: [[PlayingCard]]
    var starter: Int
    var variant = Variant.suze
    var cells: [[PlayingCard]] = []
    var hidden: [Int] = []
    var suits = 4
    var draw = 1

    func cards(_ spot: Spot) -> [PlayingCard] {
        switch spot.pile {
            case .blind: return self.blind
            case .deck:  return self.deck
            case .deal:  return self.deal
            case .upper: return self.upper[spot.index]
            case .lower: return self.lower[spot.index]
            case .cell:  return self.cells[spot.index]
        }
    }

    func top(_ spot: Spot) -> PlayingCard? { self.cards(spot).last }

    var upperSpots: [Spot] { self.upper.indices.map(Spot.upper) }
    var lowerSpots: [Spot] { self.lower.indices.map(Spot.lower) }
    var cellSpots: [Spot] { self.cells.indices.map(Spot.cell) }

    // This game's spots, in the order they're drawn
    var spots: [Spot] {
        switch self.variant {
            case .suze:     return [.blind, .deck, .deal] + self.upperSpots + self.lowerSpots
            case .klondike: return [.deck, .deal] + self.upperSpots + self.lowerSpots
            case .freeCell: return self.cellSpots + self.upperSpots + self.lowerSpots
            case .spider:   return [.deck] + self.upperSpots + self.lowerSpots
        }
    }

    // How many cards at the bottom of the stack at spot are face down, and whether card index there is face up
    func hiddenIn(_ spot: Spot) -> Int {
        spot.pile == .lower && spot.index < self.hidden.count ? self.hidden[spot.index] : 0
    }

    func isFaceUp(_ spot: Spot, _ index: Int) -> Bool {
        spot.pile != .deck && index >= self.hiddenIn(spot)
    }

    // What a spot is called in this game, for VoiceOver
    func name(_ spot: Spot) -> String {
        switch (spot.pile, self.variant == .suze) {
            case (.blind, _):     return "Blind"
            case (.deck, true):   return "Deck"
            case (.deal, true):   return "Deal"
            case (.upper, true):  return "Upper stack \(spot.index + 1)"
            case (.lower, true):  return "Lower stack \(spot.index + 1)"
            case (.deck, false):  return "Stock"
            case (.deal, false):  return "Waste"
            case (.upper, false): return "Foundation \(spot.index + 1)"
            case (.lower, false): return "Column \(spot.index + 1)"
            case (.cell, _):      return "Free cell \(spot.index + 1)"
        }
    }

    func spot(of card: PlayingCard) -> Spot? {
        self.spots.first { self.cards($0).contains(card) }
    }

    func with(_ spot: Spot, _ cards: [PlayingCard]) -> Table {
        var table = self
        switch spot.pile {
            case .blind: table.blind = cards
            case .deck:  table.deck = cards
            case .deal:  table.deal = cards
            case .upper: table.upper[spot.index] = cards
            case .lower: table.lower[spot.index] = cards
            case .cell:  table.cells[spot.index] = cards
        }
        return table
    }

    var isWon: Bool { self.upper.allSatisfy { $0.count == 13 } }

    // Every card exactly once, four of each kind of stack, and upper stacks that follow the rules
    var isValid: Bool {
        if self.variant != .suze {
            return self.patienceIsValid
        }
        let all = self.spots.flatMap(self.cards)
        return all.count == 52 && Set(all).count == 52 && all.allSatisfy { $0.id < 52 } && self.upper.count == 4 &&
            self.lower.count == 4 && (1...13).contains(self.starter) && self.upper.allSatisfy { stack in
                stack.isEmpty || stack[0].rank == self.starter && zip(stack, stack.dropFirst()).allSatisfy { a, b in
                    b.suit == a.suit && b.rank == Table.next(a.rank)
                }
            }
    }

    // MARK: Rules

    // Whether card, on top of a stack of kind from, may go on top of to
    func accepts(_ card: PlayingCard, from: Pile, to: Spot) -> Bool {
        if self.variant != .suze {
            return self.patienceAccepts(card, from: from, to: to)
        }
        if from == .upper || from == .deck {
            return false
        }
        let onTop = self.cards(to).last
        switch to.pile {
            case .upper:
                guard let onTop = onTop else {
                    return card.rank == self.starter
                }
                return card.suit == onTop.suit && card.rank == Table.next(onTop.rank)
            case .lower:
                guard let onTop = onTop else {
                    // Until the blind is empty, only its cards fill an empty lower stack; after that, the card one below
                    // the starter
                    return from == .blind || self.blind.isEmpty && card.rank == Table.previous(self.starter)
                }
                return card.isRed != onTop.isRed && card.rank == Table.previous(onTop.rank)
            default:
                return false
        }
    }

    // Whether the cards in a lower stack from index up count down in alternating colors
    func isRun(_ spot: Spot, _ index: Int) -> Bool {
        if self.variant != .suze {
            return self.patienceIsRun(spot, index)
        }
        let stack = self.cards(spot)
        guard stack.indices.contains(index) else {
            return false
        }
        let run = stack[index...]
        return zip(run, run.dropFirst()).allSatisfy { below, above in
            above.isRed != below.isRed && above.rank == Table.previous(below.rank)
        }
    }

    // Cards on top of the one picked up go with it.  Only the top card can leave the blind or deal, a single card at a
    // time goes to an upper stack, and runs only move between lower stacks.
    func canMove(_ from: Spot, _ index: Int, to: Spot) -> Bool {
        if self.variant != .suze {
            return self.patienceCanMove(from, index, to: to)
        }
        let stack = self.cards(from)
        guard stack.indices.contains(index), from != to else {
            return false
        }
        if index != stack.count - 1 && (from.pile != .lower || to.pile != .lower || !self.isRun(from, index)) {
            return false
        }
        return self.accepts(stack[index], from: from.pile, to: to)
    }

    func move(_ from: Spot, _ index: Int, to: Spot) -> Table {
        let stack = self.cards(from)
        let moving = Array(stack[index...])
        let left = self.with(from, Array(stack[..<index]))
        let moved = left.with(to, left.cards(to) + moving)
        return self.variant == .suze ? moved : moved.settled()
    }

    func move(_ move: Move) -> Table {
        self.move(move.from, move.index, to: move.to)
    }

    // Whether tapping the deck does anything
    var canDeal: Bool {
        switch self.variant {
            case .suze, .klondike: return !self.deck.isEmpty || !self.deal.isEmpty
            case .freeCell:        return false
            case .spider:          return !self.deck.isEmpty && !self.lower.contains { $0.isEmpty }
        }
    }

    // Three more cards from the deck onto the deal, or the deal turned back over when the deck is empty (see
    // patienceDealt for the other games)
    func dealt() -> Table {
        if self.variant != .suze {
            return self.patienceDealt()
        }
        var table = self
        if self.deck.isEmpty {
            table.deck = self.deal.reversed()
            table.deal = []
        }
        else {
            let count = min(3, self.deck.count)
            table.deal = self.deal + self.deck.suffix(count).reversed()
            table.deck = Array(self.deck.dropLast(count))
        }
        return table
    }

    // The move Auto Moves makes next: the lowest-ranked top card that can go up, so the upper stacks rise together
    func autoMove() -> Move? {
        switch self.variant {
            case .suze:   return self.lowestPutUp(self.lowerSpots + [.blind, .deal])
            case .spider: return nil
            default:      return self.lowestPutUp(self.lowerSpots + self.cellSpots + [.deal])
        }
    }

    // MARK: Looking for moves

    // A move of a visible card that gets somewhere.  Moving a run off a card it could equally sit on only swaps it
    // between two matching cards, so it doesn't count unless the card under it can then go up.
    func findMove() -> Move? {
        if self.variant != .suze {
            return self.patienceFindMove()
        }
        for from in [Spot.blind, .deal] {
            if let top = self.top(from), let to = self.destination(for: top, from: from.pile) {
                return Move(from: from, index: self.cards(from).count - 1, to: to)
            }
        }
        for from in self.lowerSpots {
            let stack = self.cards(from)
            for i in stack.indices where self.isRun(from, i) {
                let below = i > 0 ? stack[i - 1] : nil
                let destinations = (i == stack.count - 1 ? self.upperSpots : []) + self.lowerSpots
                for to in destinations where to != from && self.canMove(from, i, to: to) {
                    if to.pile == .upper {
                        return Move(from: from, index: i, to: self.upperFor(stack[i], from: from.pile) ?? to)
                    }
                    if let below = below {
                        // Uncovers a card that isn't part of the run, frees one to go up, or splits the run into an
                        // empty stack, leaving a new card to build on
                        let uncoversNewCard = !self.isRun(from, i - 1)
                        let belowCanGoUp = self.upperSpots.contains { self.accepts(below, from: .lower, to: $0) }
                        if uncoversNewCard || belowCanGoUp || self.cards(to).isEmpty {
                            return Move(from: from, index: i, to: to)
                        }
                    }
                    else if !self.cards(to).isEmpty {
                        // Empties a lower stack
                        return Move(from: from, index: i, to: to)
                    }
                }
            }
        }
        return nil
    }

    // An upper or lower stack that card, on top of a stack of kind from, could go to
    func destination(for card: PlayingCard, from: Pile) -> Spot? {
        self.upperFor(card, from: from) ?? self.lowerSpots.first { self.accepts(card, from: from, to: $0) }
    }

    // A card's rank counted from the starter, the order the upper stacks build in
    func upRank(_ card: PlayingCard) -> Int { (card.rank - self.starter + 13) % 13 }

    // Whether every card left is on the lower stacks, in an order that lets them all go up
    var winIsCertain: Bool {
        if self.variant != .suze {
            return self.patienceWinIsCertain
        }
        if !self.blind.isEmpty || !self.deck.isEmpty || !self.deal.isEmpty || self.lower.allSatisfy({ $0.isEmpty }) {
            return false
        }
        var table = self
        while let move = table.finishingMove() {
            table = table.move(move)
        }
        return table.lower.allSatisfy { $0.isEmpty }
    }

    // The lowest-ranked card that can go up, so the upper stacks rise together as a won game finishes
    func finishingMove() -> Move? {
        self.variant == .suze ? self.lowestPutUp(self.lowerSpots) : self.lowestPutUp(self.lowerSpots + self.cellSpots + [.deal])
    }

    func lowestPutUp(_ from: [Spot]) -> Move? {
        from.compactMap { spot -> Move? in
            guard let card = self.top(spot), let to = self.upperFor(card, from: spot.pile) else {
                return nil
            }
            return Move(from: spot, index: self.cards(spot).count - 1, to: to)
        }.min { self.upRank(self.top($0.from)!) < self.upRank(self.top($1.from)!) }
    }

    // The upper stack card would go to, if any will take it.  In Suze, a card starting a stack goes where the colors
    // keep alternating across the upper stacks: the leftmost empty stack at odds with the fewest cards already up.
    func upperFor(_ card: PlayingCard, from: Pile) -> Spot? {
        let candidates = self.upperSpots.filter { self.accepts(card, from: from, to: $0) }
        if self.variant != .suze {
            return candidates.first { !self.cards($0).isEmpty } ?? candidates.first
        }
        func conflicts(_ to: Spot) -> Int {
            self.upperSpots.filter { other in
                guard let up = self.cards(other).first else {
                    return false
                }
                return (up.isRed == card.isRed) != ((to.index - other.index) % 2 == 0)
            }.count
        }
        return candidates.min { conflicts($0) < conflicts($1) }
    }

    // The cards that will be on top of the deal as the deck is dealt through, turning it over once, without playing any
    func cardsTheDeckWillDeal() -> [PlayingCard] {
        var table = self
        var shown = [PlayingCard]()
        for _ in 0..<(2 * (self.deck.count + self.deal.count) + 3) {
            table = table.dealt()
            if let top = table.deal.last {
                shown.append(top)
            }
            if table.deck == self.deck && table.deal == self.deal {
                break
            }
        }
        return shown
    }

    // seen are the tables the game has been through since it last got further (see Visited), which moves leading back
    // to don't count
    func playState(seen: Set<Table> = []) -> PlayState {
        if self.variant != .suze {
            return self.patiencePlayState(seen: seen)
        }
        guard self.mightGetFurther() else {
            return .stuck
        }
        if self.findMove().map({ self.isUseful($0, seen: seen) }) == true || self.plan(seen: seen, lasting: seen.count >= Table.wanderLimit) != nil {
            return .canPlay
        }
        return self.dealHelps(seen: seen) ? .needsDeal : .stuck
    }

    // The rank after rank, going up: a King is followed by an Ace
    static func next(_ rank: Int) -> Int { rank == 13 ? 1 : rank + 1 }
    static func previous(_ rank: Int) -> Int { rank == 1 ? 13 : rank - 1 }

    // Deals a shuffled deck as Suze does: 13 cards to the blind, one to the first upper stack (its rank starts them
    // all), 34 to the deck, and one to each lower stack
    static func deal(_ shuffled: [PlayingCard]) -> Table {
        let starter = shuffled[13]
        return Table(blind: Array(shuffled[0..<13]), deck: Array(shuffled[14..<48]), deal: [],
                     upper: [[starter], [], [], []], lower: (0..<4).map { [shuffled[48 + $0]] }, starter: starter.rank)
    }
}
