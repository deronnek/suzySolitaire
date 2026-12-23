//
//  ViewController+NoMoves.swift
//  Suze Solitaire
//

import UIKit

// After each turn, a banner points out when nothing on the table can be played: it offers to deal when a card the deck
// would turn up can be played, and a new game when going through the whole deck wouldn't help either.  It can be
// turned on in the "..." menu (it's off on a fresh install, like the other hints).  It goes away whenever cards are dealt,
// and only comes up once the screen has gone untouched for a few seconds, so it doesn't interrupt a player still looking
// for a move.
extension ViewController {

    static let showsNoMovesKey = "ShowsNoMoves"
    // How long the screen goes untouched, and cards undealt, before saying there's nothing to play
    static let noMovesBannerDelay: TimeInterval = 8

    var showsNoMoves: Bool {
        get {
            UserDefaults.standard.object(forKey: ViewController.showsNoMovesKey) as? Bool ?? false
        }
        set {
            UserDefaults.standard.set(newValue, forKey: ViewController.showsNoMovesKey)
            self.updateNoMovesBanner()
            self.updateMenu()
        }
    }

    func playState() -> PlayState {
        return self.table().playState(seen: self.visited.seen)
    }

    // Whether a visible card can make a move that gets somewhere
    func tableHasMove() -> Bool {
        return self.findMove() != nil
    }

    // A move of a visible card that gets somewhere (see Table.findMove)
    func findMove() -> (card: Card, from: CardStack, to: CardStack)? {
        return self.table().findMove().flatMap(self.stackMove)
    }

    // Whether card, at the top of a stack of sourceType, could go to an upper or lower stack
    func hasDestination(_ card: Card, from sourceType: cardStackType) -> Bool {
        return self.table().destination(for: self.playingCard(card), from: self.pile(sourceType)) != nil
    }

    // An upper or lower stack that card, at the top of source, could go to
    func destination(for card: Card, from source: CardStack) -> CardStack? {
        return self.table().destination(for: self.playingCard(card), from: self.pile(source.stackType)).flatMap(self.stack(at:))
    }

    // forHint shows the banner even when it's turned off or the game was just dealt
    func updateNoMovesBanner(forHint: Bool = false) {
        // Called after every turn, so it notes each table the game goes through, which hints don't lead back to
        self.visited.add(self.table())
        self.noMovesBannerTimer?.cancel()
        self.noMovesBannerTimer = nil
        var state = self.justWon || !(self.showsNoMoves || forHint) ? .canPlay : self.playState()
        // A touch since the timer was set pushes the banner back: it runs this again, which waits out the rest
        if state != .canPlay, !forHint, let touched = self.lastTouchDate, -touched.timeIntervalSinceNow < ViewController.noMovesBannerDelay {
            let timer = DispatchWorkItem { [weak self] in
                self?.updateNoMovesBanner()
            }
            self.noMovesBannerTimer = timer
            DispatchQueue.main.asyncAfter(deadline: .now() + ViewController.noMovesBannerDelay + touched.timeIntervalSinceNow, execute: timer)
            state = .canPlay
        }
        let message: String?
        switch state {
            case .canPlay:   message = nil
            case .needsDeal: message = "Nothing to play"
            case .stuck:     message = "No moves left"
        }
        // Leave a banner that already says the same thing alone, so it doesn't flicker
        if let banner = self.noMovesBanner, banner.accessibilityIdentifier == message {
            return
        }
        if let banner = self.noMovesBanner {
            self.removeBanner(banner, animated: true)
            self.noMovesBanner = nil
        }
        guard let message = message else {
            self.updateAccessibility()
            return
        }

        let banner: UIView
        if state == .needsDeal {
            let turnOver = self.deck?.cards.isEmpty ?? true
            let dealing = self.variant == .spider ? "Deals a card onto every column" : self.variant == .klondike && self.tableDraw == 1 ? "Deals another card" : "Deals three more cards"
            banner = self.addBanner(message: message, buttonTitle: turnOver ? "Turn Over" : "Deal",
                                    symbol: turnOver ? "arrow.2.squarepath" : "rectangle.stack",
                                    hint: turnOver ? "Turns the deal back over" : dealing) { [unowned self] in
                self.tapDeck()
                self.finishTurn()
            }
        }
        else {
            banner = self.addBanner(message: message, buttonTitle: "New Game", symbol: "arrow.triangle.2.circlepath",
                                    hint: "Deals a new game") { [unowned self] in
                self.startNewGameWithSender(sender: self)
            }
        }
        banner.accessibilityIdentifier = message
        self.noMovesBanner = banner
        self.updateAccessibility()
        self.announce(message)
    }
}

// When Hint finds FreeCell can't be won from here, a banner says so, with Undo back to where it still could be, if Undo
// can take back that many turns, or else New Game
extension ViewController {

    // How far back Undo looks for a table that can still be won, so the banner comes up at once
    static let cantWinLookBack = 30

    func showCantWinBanner() {
        self.noMovesBannerTimer?.cancel()
        self.noMovesBannerTimer = nil
        if let banner = self.noMovesBanner {
            self.removeBanner(banner, animated: false)
        }
        let message = "Can't be won from here"
        let banner: UIView
        if let turns = self.turnsBackToAWin() {
            banner = self.addBanner(message: message, buttonTitle: "Undo", symbol: "arrow.uturn.backward",
                                    hint: turns == 1 ? "Takes back the last move" : "Takes back \(turns) moves, to where it can still be won") { [unowned self] in
                self.undoTurns(turns)
            }
        }
        else {
            banner = self.addBanner(message: message, buttonTitle: "New Game", symbol: "arrow.triangle.2.circlepath",
                                    hint: "Deals a new game") { [unowned self] in
                self.startNewGameWithSender(sender: self)
            }
        }
        banner.accessibilityIdentifier = message
        self.noMovesBanner = banner
        self.updateAccessibility()
        self.announce(message)
    }

    // How many turns Undo has to take back to get to a table the solver doesn't find lost, if it can take back that many
    func turnsBackToAWin() -> Int? {
        // Right after New Game, Undo brings back the game it replaced instead
        guard self.gameBeforeNewGame == nil else {
            return nil
        }
        let reach = self.hasUnlimitedUndo ? min(self.undoHistory.count, ViewController.cantWinLookBack) : self.canUndo ? min(self.undoHistory.count, 1) : 0
        return (0..<reach).first { back in
            let game = self.undoHistory[self.undoHistory.count - 1 - back]
            guard let board = game.board else {
                return false
            }
            return FreeCellSolver(self.table(board, suitStackStarter: game.suitStackStarter)).solve() != .lost
        }.map { $0 + 1 }
    }

    // Takes back turns all at once, the cards sliding straight to where they were
    func undoTurns(_ turns: Int) {
        if !self.hasUnlimitedUndo {
            self.undoMove(self)
            return
        }
        self.stopAutoMoves()
        let frames = self.cardFrames()
        for _ in 0..<turns {
            self.undoTurn(slidingFrom: frames)
        }
    }
}

// Notes every touch anywhere in the view it's added to, including drags that are let go without moving a card, without
// ever recognizing a gesture, so the touches still reach the cards and controls as before
class TouchWatcher: UIGestureRecognizer {
    private let touched: () -> Void
    // Each touch as it goes down, before the cards or controls get it
    private let began: (UITouch) -> Void

    init(began: @escaping (UITouch) -> Void = { _ in }, touched: @escaping () -> Void) {
        self.began   = began
        self.touched = touched
        super.init(target: nil, action: nil)
        self.cancelsTouchesInView = false
        self.delaysTouchesEnded   = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        touches.forEach(self.began)
        self.touched()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        self.touched()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        self.touched()
        self.state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        self.touched()
        self.state = .failed
    }
}
