//
//  ViewController+Variants.swift
//  Suze Solitaire
//

import UIKit

// The table as the rules see it (see Table.swift), and the games besides Suze.  Each stack on screen is one of the
// table's spots: the blind (fub), deck and deal, the upper stacks (suitStacks), the lower stacks (cardStacks), and
// FreeCell's free cells.  Each game has only the stacks it plays with, and is kept apart from the others, with its own
// saved game, record and stats, so switching to another and back picks up where it was left.
extension ViewController {
    static let variantKey     = "Game"
    static let spiderSuitsKey = "SpiderSuits"
    static let klondikeDrawKey = "KlondikeDraw"

    // The game picked in the menu's Game submenu
    static var savedVariant: Variant {
        get { UserDefaults.standard.string(forKey: ViewController.variantKey).flatMap(Variant.init) ?? .suze }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: ViewController.variantKey) }
    }

    // How many suits Spider deals with, from its next new game
    var spiderSuits: Int {
        get {
            let suits = UserDefaults.standard.integer(forKey: ViewController.spiderSuitsKey)
            return [1, 2, 4].contains(suits) ? suits : 1
        }
        set {
            UserDefaults.standard.set(newValue, forKey: ViewController.spiderSuitsKey)
            self.updateMenu()
        }
    }

    // How many cards Klondike deals at a time, from its next new game
    var klondikeDraw: Int {
        get { UserDefaults.standard.integer(forKey: ViewController.klondikeDrawKey) == 3 ? 3 : 1 }
        set {
            UserDefaults.standard.set(newValue, forKey: ViewController.klondikeDrawKey)
            self.updateMenu()
        }
    }

    // MARK: Stacks and spots

    // Every stack on the table, in the order of the table's spots
    var allStacks: [CardStack] {
        ([self.fub, self.deck, self.deal] + self.suitStacks + self.cardStacks).compactMap { $0 } + self.cells
    }

    // Stacks a card can be dropped on
    var dropStacks: [CardStack] {
        (self.suitStacks + self.cardStacks).compactMap { $0 } + self.cells
    }

    func spot(of stack: CardStack) -> Spot? {
        switch stack.stackType {
            case .fub:  return .blind
            case .deck: return .deck
            case .deal: return .deal
            case .suitstack: return self.suitStacks.firstIndex { $0 === stack }.map(Spot.upper)
            case .cardstack: return self.cardStacks.firstIndex { $0 === stack }.map(Spot.lower)
            case .cell:      return self.cells.firstIndex { $0 === stack }.map(Spot.cell)
        }
    }

    func stack(at spot: Spot) -> CardStack? {
        switch spot.pile {
            case .blind: return self.fub
            case .deck:  return self.deck
            case .deal:  return self.deal
            case .upper: return spot.index < self.suitStacks.count ? self.suitStacks[spot.index] : nil
            case .lower: return spot.index < self.cardStacks.count ? self.cardStacks[spot.index] : nil
            case .cell:  return spot.index < self.cells.count ? self.cells[spot.index] : nil
        }
    }

    func pile(_ type: cardStackType) -> Pile {
        switch type {
            case .fub:       return .blind
            case .deck:      return .deck
            case .deal:      return .deal
            case .suitstack: return .upper
            case .cardstack: return .lower
            case .cell:      return .cell
        }
    }

    func playingCard(_ card: Card) -> PlayingCard {
        PlayingCard(id: card.view.tag)
    }

    func card(_ card: PlayingCard) -> Card? {
        self.viewTagToCard[card.id] ?? nil
    }

    // The table the views show
    func table() -> Table {
        let ids = { (stack: CardStack?) in stack?.cards.map(self.playingCard) ?? [] }
        return Table(blind: ids(self.fub), deck: ids(self.deck), deal: ids(self.deal), upper: self.suitStacks.map(ids),
                     lower: self.cardStacks.map(ids), starter: self.variant == .suze ? self.suitStackStarter : 1,
                     variant: self.variant, cells: self.cells.map(ids),
                     hidden: self.variant == .suze ? [] : self.cardStacks.map { $0?.hidden ?? 0 }, suits: self.tableSuits,
                     draw: self.tableDraw)
    }

    // A move the rules found, as the card and stacks it moves between
    func stackMove(_ move: Move) -> (card: Card, from: CardStack, to: CardStack)? {
        guard let from = self.stack(at: move.from), let to = self.stack(at: move.to), from.cards.indices.contains(move.index) else {
            return nil
        }
        return (from.cards[move.index], from, to)
    }

    // MARK: Building and updating the table

    // Puts a new table on the felt for table, with a card view for each of its cards
    func build(_ table: Table) {
        self.cards.removeAll()
        self.variant = table.variant
        self.tableSuits = table.suits
        self.tableDraw  = table.draw
        self.suitStackStarter = table.starter
        let suits: [cardSuit] = [.Clubs, .Diamonds, .Hearts, .Spades]
        let makeStack = { (type: cardStackType, cards: [PlayingCard], hidden: Int) -> CardStack in
            let stack = CardStack(type: type)
            stack.hidden  = hidden
            // The other games stack their upper stacks and deal squarely, and Klondike and FreeCell's upper stacks show
            // where the Aces go, so they're told apart from the free cells
            stack.squared = table.variant != .suze && (type == .suitstack || type == .deal)
            if type == .suitstack && (table.variant == .klondike || table.variant == .freeCell) {
                stack.setPlaceholder("A")
            }
            for playing in cards {
                let card = Card(suit: suits[playing.suit], rank: playing.rank, tag: playing.id)
                stack.addCard(toadd: card)
                self.viewTagToCard[playing.id]  = card
                self.viewTagToStack[playing.id] = stack
            }
            return stack
        }
        let spots = Set(table.spots)
        self.fub  = spots.contains(.blind) ? makeStack(.fub, table.blind, 0) : nil
        self.deck = spots.contains(.deck) ? makeStack(.deck, table.deck, 0) : nil
        self.deal = spots.contains(.deal) ? makeStack(.deal, table.deal, 0) : nil
        self.suitStacks = table.upper.map { makeStack(.suitstack, $0, 0) }
        self.cardStacks = table.lower.indices.map { makeStack(.cardstack, table.lower[$0], table.hiddenIn(.lower($0))) }
        self.cells = table.cells.map { makeStack(.cell, $0, 0) }
        // Upper stacks under the lower ones, so cards dragged down from them pass over; the deck, deal and blind on top
        for stack in self.suitStacks + self.cardStacks + [self.deck, self.deal, self.fub] {
            if let stack = stack {
                self.view.addSubview(stack.view)
            }
        }
        for cell in self.cells {
            self.view.addSubview(cell.view)
        }
        self.refreshFaces()
        self.activeCard = nil
    }

    // Moves the card views to match table, which a move or deal by the rules left, without making new ones
    func show(_ table: Table) {
        let changed = table.spots.compactMap { spot -> (Spot, CardStack)? in
            guard let stack = self.stack(at: spot), stack.cards.map({ $0.view.tag }) != table.cards(spot).map({ $0.id }) else {
                return nil
            }
            return (spot, stack)
        }
        for (_, stack) in changed {
            for card in stack.cards.reversed() {
                card.cardParent = nil
                stack.removeCard(toRemove: card)
            }
        }
        for (spot, stack) in changed {
            for playing in table.cards(spot) {
                guard let card = self.card(playing) else {
                    continue
                }
                card.cardParent = nil
                stack.addCard(toadd: card)
                self.viewTagToStack[playing.id] = stack
            }
            stack.cards.last?.cardParent = nil
        }
        for (i, stack) in self.cardStacks.enumerated() {
            stack?.hidden = table.hiddenIn(.lower(i))
        }
        self.refreshFaces()
    }

    // Face-down cards show their backs, and the rest their faces
    func refreshFaces() {
        for case let stack? in self.cardStacks {
            for (i, card) in stack.cards.enumerated() {
                card.faceUp = i >= stack.hidden
                let image = card.faceUp ? card.faceImage : card.backImage
                if card.view.image !== image {
                    card.view.image = image
                }
            }
        }
    }

    // After a move in the other games: a face-down card left on top turns over, and in Spider a finished run goes up
    func settleTable() {
        guard self.variant != .suze else {
            return
        }
        let table = self.table()
        let settled = table.settled()
        if settled != table {
            self.show(settled)
        }
    }

    // Deals in the other games as the rules do: Klondike a card at a time, and Spider a card onto every column
    func dealPatience() {
        let table = self.table()
        guard table.canDeal else {
            return
        }
        self.recordTurn()
        let frames = self.cardFrames()
        let before = self.deckBeforeDeal()
        self.show(table.dealt())
        self.deckTaps = 0
        self.lastMove = nil
        self.canUndo  = true
        self.gameBeforeNewGame = nil
        self.activeCard = nil
        self.lastTouchDate = Date()
        self.layOutAndSlide(from: frames, duration: ViewController.dealDuration)
        self.turnOverDealtCards(since: before)
    }

    // MARK: Laying out the other games

    // A row of piles over a row of columns, as wide as the columns, as the Android app lays them out: Klondike's deck and
    // deal on the left and its upper stacks on the right, FreeCell's free cells then its upper stacks, with a wider gap
    // between them, and Spider's deck then its eight upper stacks.  In portrait the rows run from New Game's left edge to Undo's right, below them; in
    // landscape between them, starting level with them.
    func layOutPatience(left: CGFloat, right: CGFloat, top: CGFloat, tableBottom: CGFloat, landscape: Bool, roomy: Bool) {
        let columns = CGFloat(self.cardStacks.count)
        let gapFraction: CGFloat = roomy ? 0.12 : 0.08
        // FreeCell splits down the middle, between its free cells and upper stacks and the columns under them
        let splitFraction: CGFloat = self.variant == .freeCell ? 0.3 : 0
        var cardWidth = (right - left) / (columns + (columns - 1) * gapFraction + splitFraction)
        // Room in landscape for the top row and a column of a few cards under it
        let tallest = (tableBottom - top) / (roomy ? 2.6 : 2.3)
        if cardWidth * Card.aspectRatio > tallest {
            cardWidth = tallest / Card.aspectRatio
        }
        let cardHeight = cardWidth * Card.aspectRatio
        let gap = cardWidth * gapFraction
        let split = cardWidth * splitFraction
        let rowLeft = left + (right - left - (columns * cardWidth + (columns - 1) * gap + split)) / 2
        let half = self.cardStacks.count / 2
        let x = { (column: Int) in rowLeft + CGFloat(column) * (cardWidth + gap) + (column >= half ? split : 0) }
        let firstRow = landscape ? top : top + cardHeight * 0.1
        let second = firstRow + cardHeight * 1.15
        let place = { (stack: CardStack?, point: CGPoint) in
            stack?.resize(point: point, width: Int(cardWidth), cardHeight: Int(cardHeight), maxHeight: Int(tableBottom - point.y), compact: !roomy)
        }
        switch self.variant {
            case .klondike:
                place(self.deck, CGPoint(x: x(0), y: firstRow))
                place(self.deal, CGPoint(x: x(1), y: firstRow))
                for (i, stack) in self.suitStacks.enumerated() {
                    place(stack, CGPoint(x: x(3 + i), y: firstRow))
                }
            case .freeCell:
                for (i, cell) in self.cells.enumerated() {
                    place(cell, CGPoint(x: x(i), y: firstRow))
                }
                for (i, stack) in self.suitStacks.enumerated() {
                    place(stack, CGPoint(x: x(4 + i), y: firstRow))
                }
            default:
                place(self.deck, CGPoint(x: x(0), y: firstRow))
                for (i, stack) in self.suitStacks.enumerated() {
                    place(stack, CGPoint(x: x(2 + i), y: firstRow))
                }
        }
        for (i, stack) in self.cardStacks.enumerated() {
            place(stack, CGPoint(x: x(i), y: second))
        }
    }

    // MARK: Switching games

    // Where each game is saved: Suze's where it always was, and the others' beside it
    static func savedGameURL(for variant: Variant) -> URL {
        let suze = ViewController.savedGameURL
        return variant == .suze ? suze
            : suze.deletingLastPathComponent().appendingPathComponent("\(suze.deletingPathExtension().lastPathComponent)-\(variant.rawValue).json")
    }

    // Switches to the game picked in the menu, saving this one and picking that one up where it was left, or dealing it
    func switchGame(to variant: Variant) {
        guard variant != self.variant, !self.finishingWin else {
            return
        }
        self.stopAutoMoves()
        self.pauseGameClock()
        self.saveGame()
        if let banner = self.noMovesBanner {
            self.removeBanner(banner, animated: false)
            self.noMovesBanner = nil
        }
        self.endCelebration()
        self.clearTable()
        self.justWon = false
        self.undoHistory.removeAll()
        self.gameBeforeNewGame = nil
        self.lastMove = nil
        self.deckTaps = 0
        self.canUndo  = false
        self.accessibilitySelection = nil
        self.variant = variant
        ViewController.savedVariant = variant
        self.loadGame()
        self.redrawTable()
        self.updateMenu()
        self.updateNoMovesBanner()
        self.announce(variant.title)
    }

    // Puts this game's saved game on the table, or deals a new one
    func loadGame() {
        if let saved = self.loadSavedGame() {
            self.score  = saved.score
            self.wins   = saved.wins
            self.losses = saved.losses
            self.autoMoves = saved.autocomplete
            self.restoreStats(from: saved, game: true)
            if saved.board == nil || !self.restoreBoard(saved.board!, suitStackStarter: saved.suitStackStarter, suits: saved.suits ?? self.spiderSuits,
                                                        draw: saved.draw ?? 1) {
                // The saved game had been won (or couldn't be read), so deal a new one
                self.score -= self.variant == .suze ? 45 : 0
                self.initTable()
                self.startGameStats()
            }
            else {
                // The turns before it, for Unlimited Undo, as far as they're all this game's own
                let turns = saved.history ?? []
                self.undoHistory = Array(turns.reversed().prefix { $0.board != nil && ($0.variant ?? .suze) == self.variant }.reversed())
            }
        }
        else {
            self.score  = self.variant == .suze ? -45 : 0
            self.wins   = 0
            self.losses = 0
            self.initTable()
            self.startGameStats()
        }
    }
}

#if DEBUG
extension ViewController {

    // The App Store screenshots' games besides Suze (AppStore/Screenshots/game-*.json) were made with -PlayHints <count>
    // and -HintSeed <seed>: deal this game from seed, follow count hints, and save it there
    func playHints(_ count: Int, seed: UInt64) {
        var generator = SeededGenerator(seed: seed)
        var table = Table.deal(self.variant, suits: self.spiderSuits, draw: self.klondikeDraw, using: &generator)
        var visited = Visited()
        for _ in 0..<count {
            visited.add(table)
            switch table.hint(seen: visited.seen) {
                case .moves(let moves):
                    table = table.move(moves[0])
                case .deal:
                    table = table.dealt()
                case .cantWin, nil:
                    break
            }
        }
        self.clearTable()
        self.build(table)
        self.redrawTable()
        self.saveGame()
    }

    // -DemoCantWin YES deals a FreeCell game a move from lost, makes the move (putting the Six of Clubs up too soon, so
    // the Five of Diamonds has nowhere to go) and asks for a hint, to see the banner that says it can't be won
    func demoCantWin() {
        let cards = { (names: String) in names.split(separator: " ").map { name -> PlayingCard in
            PlayingCard.of(["A": 1, "J": 11, "Q": 12, "K": 13][String(name.dropLast())] ?? Int(name.dropLast())!,
                           "CDHS".firstIndex(of: name.last!)!.utf16Offset(in: "CDHS"))
        } }
        let table = Table(blind: [], deck: [], deal: [],
                          upper: [cards("AH 2H 3H 4H 5H 6H"), cards("AS 2S 3S 4S 5S 6S 7S 8S"), cards("AC 2C 3C 4C 5C"), []],
                          lower: [cards("5D"), cards("JC 10D"), cards("JD 10S 9H"), cards("AD 10C 7H QS"), cards("8C 7D 6C"),
                                  cards("KD QC JH"), cards("9C QD 8H KH KS QH JS 10H 9S 8D 7C 6D"), cards("9D")],
                          starter: 1, variant: .freeCell, cells: [cards("3D"), cards("2D"), cards("4D"), cards("KC")],
                          hidden: Array(repeating: 0, count: 8))
        self.clearTable()
        self.build(table)
        self.redrawTable()
        self.undoHistory.removeAll()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            if let (card, from, to) = self.stackMove(Move(from: .lower(4), index: 2, to: .upper(2))) {
                self.performMove(card: card, from: from, to: to)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                self.showHint()
            }
        }
    }

    // scripts/freecell-video.sh passes -DemoFreeCellRun YES to deal a FreeCell game with a run of six from the Jack of
    // Hearts down, two free cells and a column empty, then drag the run onto the Queen of Clubs, with a dot for the
    // finger, to see it go through them
    func demoFreeCellRun() {
        let card = { (rank: Int, suit: Int) in PlayingCard.of(rank, suit) }
        let run = [card(11, 2), card(10, 3), card(9, 2), card(8, 3), card(7, 2), card(6, 3)]
        let queen = card(12, 0), held = [card(2, 0), card(3, 1)]
        let rest = PlayingCard.all.filter { !(run + held).contains($0) && $0 != queen }
        let columns = (0..<5).map { i in Array(rest[(i * rest.count / 5)..<((i + 1) * rest.count / 5)]) }
        let table = Table(blind: [], deck: [], deal: [], upper: Array(repeating: [], count: 4), lower: [run, [queen]] + columns + [[]],
                          starter: 1, variant: .freeCell, cells: held.map { [$0] } + [[], []], hidden: Array(repeating: 0, count: 8))
        self.clearTable()
        self.build(table)
        self.redrawTable()

        let finger = UIView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        finger.layer.cornerRadius = 22
        finger.backgroundColor = UIColor.white.withAlphaComponent(0.45)
        finger.layer.borderColor = UIColor.white.withAlphaComponent(0.8).cgColor
        finger.layer.borderWidth = 2
        finger.alpha = 0
        self.view.addSubview(finger)
        let jack = self.cardStacks[0]!.cards[0]
        let start = self.view.convert(CGPoint(x: jack.view.bounds.midX, y: 12), from: jack.view)
        let queenView = self.cardStacks[1]!.cards[0].view
        let end = self.view.convert(CGPoint(x: queenView.bounds.midX, y: queenView.bounds.height * 0.6), from: queenView)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            finger.center = start
            finger.alpha = 1
            self.view.bringSubviewToFront(finger)
            self.beginTouch(at: start, on: jack.view)
        }
        let frames = 30
        for i in 1...frames {
            let t = CGFloat(i) / CGFloat(frames)
            let eased = 1 - pow(1 - t, 2)
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.3 + 0.7 * Double(t)) {
                let point = CGPoint(x: start.x + (end.x - start.x) * eased, y: start.y + (end.y - start.y) * eased)
                finger.center = point
                self.view.bringSubviewToFront(finger)
                self.activeCard?.setPos(point: CGPoint(x: point.x - CGFloat(self.xCap), y: point.y - CGFloat(self.yCap)))
                self.updateDropHighlight()
                if i == frames {
                    self.endTouch(at: point)
                    UIView.animate(withDuration: 0.3) { finger.alpha = 0 }
                }
            }
        }
    }
}
#endif
