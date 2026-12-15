//
//  ViewController.swift
//  Suze Solitaire
//
//  Created by Kevin DeRonne on 2/7/16.
//  Copyright © 2016 Kevin DeRonne. All rights reserved.
//

//
// DONE:
// Add popup to confirm new game (instead, New Game offers Undo for a few seconds)
// Fix cards on suitstacks after rotating device (the table re-lays out on every size change; covered by a test)
// Fix dragging stack of cards makes top card dissappear (moved runs lost the links that lift them together when dragged)
// Go through all functions in ssViewController and make sure you either don't need them or have a swift version (Objective-C version removed)
// Fix card parents not being cleaned properly after auto move (card links are checked through play by a test)
// Fix bug where autobucks makes a move from the deal, then you tap undo. (undo now disabled after any autobucks action)
// Enable autocomplete button; fix code that changes its state
// Implement Undo
// Rename "Help" to "How to play"
// Add Segue to get to how to play screen
// Fix tapping on empty deck
// Fix borders appearing when they shouldn't  (was a debug statement in cardStack.swift)
// Implement state restoration (now saves the game to a file when the app is backgrounded)
// Fix auto move emptying a cardstack not leaving a border (index problem in findCardForSuitStack making it so that the card wasn't in the stack we were trying to remove it from)
// Fix bug where a card from the FUB can't be placed on an empty cardstack after an autobucks move (same bug as above)
// Implement initTableTrivial
// Test Winning
// Fix bug where you can stick something to an empty deck

import UIKit
import UIKit.UIGestureRecognizerSubclass


class ViewController: UIViewController {

    // MARK: OutletProperties
    
    @IBOutlet weak var bucksBarButtonItem: UIBarButtonItem!
    @IBOutlet weak var winsBarButtonItem: UIBarButtonItem!
    @IBOutlet weak var lossesBarButtonItem: UIBarButtonItem!
    // Held strongly, since they leave the navigation bar except in iPhone Duo's strip (see ViewController+Controls.swift)
    @IBOutlet var undoBarButtonItem: UIBarButtonItem!
    var newGameBarButtonItem: UIBarButtonItem!
    @IBOutlet weak var toolbar: UIToolbar!
    // The table's own New Game, Undo and "..." buttons in its corners
    lazy var newGameButton = self.makeCornerButton(symbol: "arrow.triangle.2.circlepath", label: "New Game") { [unowned self] in self.startNewGameWithSender(sender: self) }
    lazy var undoButton    = self.makeCornerButton(symbol: "arrow.uturn.backward", label: "Undo") { [unowned self] in self.undoMove(self) }
    lazy var menuButton    = self.makeMenuButton()
    // The score, wins and losses written on the felt beside the "..." button
    let chalkLine = UILabel()
    lazy var scoreCounter = ScoreCounter { [unowned self] in self.updateChalk() }
    // The size the table was last laid out for (see viewDidLayoutSubviews)
    var laidOutSize = CGSize.zero
    // Banners sit this far above the toolbar, and the table stops short of them
    static let bannerSpacing: CGFloat = 12
    static let bannerHeight: CGFloat  = 44
    
    // Whether any card that can go up to a suit stack is moved there automatically
    var autoMoves = false {
        didSet {
            self.updateMenu()
        }
    }
    
    // MARK: Computed Properties
    var score: Int {
        get {
            let components = bucksBarButtonItem.title?.components(separatedBy:"$")
            return Int(components![1])!
        }
        set(newScore) {
            bucksBarButtonItem.title = String(format: "$%d", newScore)
            // Once the table is showing, the score on the felt counts its way to the new one
            self.scoreCounter.count(to: newScore, animated: self.view.window != nil && !self.doInitTable)
            if newScore < 0 {
                bucksBarButtonItem.tintColor = .systemRed
            }
            else {
                bucksBarButtonItem.tintColor = .label
            }
            self.updateChalk()
        }
    }
    
    var wins: Int {
        get {
            let components = winsBarButtonItem.title?.components(separatedBy:" ")
            return Int(components![1])!
        }
        set(newWins) {
            winsBarButtonItem.title = String(format: "Wins: %d", newWins)
            self.updateChalk()
        }
    }
    
    var losses: Int {
        get {
            let components = lossesBarButtonItem.title?.components(separatedBy:" ")
            return Int(components![1])!
        }
        set(newLosses) {
            lossesBarButtonItem.title = String(format:"Losses: %d", newLosses)
            self.updateChalk()
        }
    }
    
    // MARK: Properties
    var doInitTable = true
    var xCap = 0
    var yCap = 0;
    
    var activeCard:                      Card? = nil
    // The finger moving activeCard; other fingers are ignored until it lifts
    var activeTouch:                  UITouch? = nil
    var activeCardSourceStack:      CardStack? = nil
    // Until the first move or deal after New Game, the game Undo would bring back (see ViewController+NewGameUndo.swift)
    var gameBeforeNewGame: SavedGame? = nil
    // The table before each turn, oldest first, for Unlimited Undo (see ViewController+UnlimitedUndo.swift), saved with the
    // game
    var undoHistory = [SavedGame]() {
        didSet {
            self.refreshUndo()
        }
    }
    var hasUnlimitedUndo = false {
        didSet {
            self.refreshUndo()
            self.updateMenu()
        }
    }
    // The banner saying there's nothing to play (see ViewController+NoMoves.swift)
    var noMovesBanner: UIView? = nil
    // When the player last touched the screen or cards were dealt, and the timer that shows the no-moves banner once it's
    // been a few seconds
    var lastTouchDate: Date? = nil
    // Stats over finished games, and this game's moves and time so far (see ViewController+Stats.swift).  gameMoves is
    // nil for a game begun before stats were kept, and the clock runs from gameClockStart while the app is open.
    var stats = GameStats()
    var gameMoves: Int? = 0
    var gameSeconds: TimeInterval = 0
    var gameClockStart: Date? = nil
    var noMovesBannerTimer: DispatchWorkItem? = nil
    // Outlines where the card being dragged would land (see ViewController+Hints.swift)
    var dropHighlight: UIView? = nil
    weak var dropHighlightTarget: CardStack? = nil
    // Where the card being moved was picked up, to tell a drag from a tap
    var dragStart: CGPoint? = nil
    // Where a touch that started on the empty table went down, so lifting it nearby deals
    var tableTapStart: CGPoint? = nil
    // Spreading out Suze's deal to see every card in it: the tap that does it, the touch that put it back (which does
    // nothing else), and when (see handleDealTap)
    var dealTap: UITapGestureRecognizer? = nil
    weak var dealClosingTouch: UITouch? = nil
    var dealClosedAt: Date? = nil
    // Every card's shadow when cardFrames last took their frames, before a move (see layOutAndSlide)
    var shadowsBefore: [Int: (opacity: Float, path: CGPath?)]? = nil
    // The cards being covered by cards dealt over them, by view tag, going blank where those have passed (see CoveringSweep)
    var coverings = [Int: CoveringSweep]()
    // When the current touch went down, and whether it has strayed from where it did; only a quick touch that stays put
    // is a tap that spreads out the deal (see lastTouchWasTap)
    var touchStartDate: Date? = nil
    var touchStrayed = false
    var lastTouchWasTap = false
    
    // The card a VoiceOver user has selected to move, and the stack it's in (see ViewController+Accessibility.swift)
    var accessibilitySelection: (card: Card, stack: CardStack)? = nil
    
    // The last card move, so it can be undone: the cards moved (bottom to top), and the stacks they came from and went to
    var lastMove: (cards: [Card], from: CardStack, to: CardStack)? = nil
    
    var deckTaps   = 0
    var justWon    = false
    // Whether the cards are going up on their own to win (see finishWin)
    var finishingWin = false
    // When the last FreeCell run going through the free cells gets where it's going, which auto moves and a won game
    // finishing wait for
    var passageEnds: Date?
    // Whether Auto Moves is putting cards up, and which run of them it is, so one that Undo or New Game stopped doesn't
    // carry on (see startAutoMoves)
    var autoMoving = false
    var autoMoveRun = 0
    // Where each card sliding is going, by view tag, so a layout that leaves it going there lets it get there
    var slideTargets = [Int: CGRect]()
    // The celebration of a win, over the table until New Game (see ViewController+Victory.swift)
    var victoryView: VictoryView? = nil
    // The pill showing what an edge swipe will do, and whether letting go now would do it (see ViewController+Swipes.swift)
    var swipePill: SwipePill? = nil
    var swipeArmed = false
    // The rank of the first card in the suitStacks
    var suitStackStarter = -1
    
    // Initial deck to pull cards from when setting up a game
    var cards      = [Card?]()
    // The ordered stacks at the top
    var suitStacks = [CardStack?]()
    // The working stacks at the bottom
    var cardStacks = [CardStack?]()
    // The "face up blind" stack
    var fub:  CardStack? = nil
    // The stack from which cards are drawn
    var deck: CardStack? = nil
    // The stack containing previously drawn cards
    var deal: CardStack? = nil
    // FreeCell's free cells
    var cells = [CardStack]()
    // The tables the game has been through since it last got further, which hints don't lead back to, and the table the
    // last hint's move leaves with the moves Hint planned after it (see ViewController+Hints.swift)
    var visited = Visited()
    var plannedHint: (table: Table, hint: Hint)?
    // Which game is on the table (see ViewController+Variants.swift), and how many suits Spider's was dealt with
    var variant = ViewController.savedVariant
    var tableSuits = 4
    // How many cards Klondike's game deals at a time
    var tableDraw = 1
    
    // Allows us to quickly figure out which card was tapped
    var viewTagToCard  = [Int:Card?]()
    // Allows us to quickly figure out which stack was tapped
    var viewTagToStack = [Int:CardStack?]()
    
    
    // MARK: Methods
    override func viewDidLoad() {
        super.viewDidLoad()
        //self.navigationController?.navigationBarHidden = true // might need in viewDidAppear
        //let tapGesture = UITapGestureRecognizer(target: self, action: #selector(self.handleTapGesture(sender:_:)))
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(self.handleTapGesture))
        tapGesture.numberOfTapsRequired = 2
        // By default every touch's end waits until the double tap fails, which made taps and drops feel slow
        tapGesture.delaysTouchesEnded = false
        // Quick taps on the deck or the table each deal, rather than the second being taken as a double tap
        tapGesture.delegate = self
        self.view.addGestureRecognizer(tapGesture)
        // A tap on Suze's deal, once it's clear it isn't a double tap putting its top card up, spreads it out
        let dealTap = UITapGestureRecognizer(target: self, action: #selector(self.handleDealTap))
        dealTap.require(toFail: tapGesture)
        dealTap.cancelsTouchesInView = false
        dealTap.delaysTouchesEnded   = false
        dealTap.delegate = self
        self.view.addGestureRecognizer(dealTap)
        self.dealTap = dealTap
        self.view.addGestureRecognizer(TouchWatcher(began: { [weak self] touch in
            self?.closeDeal(for: touch)
        }) { [weak self] in
            self?.lastTouchDate = Date()
        })
        self.setUpAppearance()
        
        NotificationCenter.default.addObserver(self, selector: #selector(self.saveGame), name: UIScene.didEnterBackgroundNotification, object: nil)
        
        self.setUpChalk()
        self.setUpStatsTap()
        self.setUpGameClock()
        self.setUpDebugAccess()
        self.setUpEdgeSwipes()
        // New Game is a plus, like the New Game button in the "No moves left" banner
        self.newGameBarButtonItem = self.navigationItem.leftBarButtonItem
        self.newGameBarButtonItem.title = nil
        self.newGameBarButtonItem.image = UIImage(systemName: "arrow.triangle.2.circlepath")
        self.newGameBarButtonItem.accessibilityLabel = "New Game"
        self.hasUnlimitedUndo = UndoStore.shared.isPurchased
        NotificationCenter.default.addObserver(self, selector: #selector(self.unlimitedUndoChanged), name: UndoStore.changedNotification, object: nil)
    }
    
    override func viewDidAppear(_ animated: Bool) {
        // The view's traits aren't settled in viewDidLoad, so cards could be dealt in the wrong appearance
        self.applyAppearance()
        // scripts/layout-screenshots.sh passes -ScreenshotOrientation landscape to see the landscape layout
        if UserDefaults.standard.string(forKey: "ScreenshotOrientation") == "landscape" {
            self.view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
        }
        // scripts/screenshots.sh passes -ShowHowToPlay YES to open the rules
        if UserDefaults.standard.bool(forKey: "ShowHowToPlay") && self.navigationController?.topViewController == self {
            self.showHowToPlay()
        }
        #if DEBUG
        // scripts/win-video.sh passes -FinishTurnAfter <seconds> to put up the saved game's next card untouched, which
        // the rest follow up when the win is certain
        let finishAfter = UserDefaults.standard.double(forKey: "FinishTurnAfter")
        if finishAfter > 0 && self.doInitTable {
            DispatchQueue.main.asyncAfter(deadline: .now() + finishAfter) {
                if let move = self.findMove(), move.to.stackType == .suitstack {
                    self.putUp(card: move.card, from: move.from)
                }
                self.finishTurn()
            }
        }
        if UserDefaults.standard.bool(forKey: "DemoEdgeSwipes") && self.doInitTable {
            self.demoEdgeSwipes()
        }
        let hints = UserDefaults.standard.integer(forKey: "PlayHints")
        if hints > 0 && self.doInitTable {
            DispatchQueue.main.async {
                self.playHints(hints, seed: UInt64(UserDefaults.standard.integer(forKey: "HintSeed")))
            }
        }
        // -DealTimes <n> deals n times, a second apart or -DealEvery <seconds>, to see the cards turned over off the deck
        let deals = UserDefaults.standard.integer(forKey: "DealTimes")
        let every = UserDefaults.standard.double(forKey: "DealEvery")
        if deals > 0 && self.doInitTable {
            for i in 1...deals {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2 + Double(i) * (every > 0 ? every : 1)) {
                    self.tapDeck()
                    self.finishTurn()
                }
            }
        }
        // -SpreadDeal YES shows Suze's deal spread out, as a tap on it does
        if UserDefaults.standard.bool(forKey: "SpreadDeal") && self.doInitTable {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                self.spreadDeal()
            }
        }
        if UserDefaults.standard.bool(forKey: "DemoCantWin") && self.doInitTable {
            DispatchQueue.main.async {
                self.demoCantWin()
            }
        }
        if UserDefaults.standard.bool(forKey: "DemoFreeCellRun") && self.doInitTable {
            DispatchQueue.main.async {
                self.demoFreeCellRun()
            }
        }
        #endif
        if self.doInitTable {
            self.loadGame()
            self.doInitTable = false
        }
        self.redrawTable()
        self.updateNoMovesBanner()
    }
    
    // Folding or unfolding iPhone Duo, or resizing a window, can change the table's size at any time, not just on rotation
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if self.view.bounds.size != self.laidOutSize {
            self.laidOutSize = self.view.bounds.size
            self.redrawTable()
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { _ in
            self.redrawTable()
        }
    }
    
    // MARK: Saving and restoring games
    
    // A snapshot of the game.  Cards are identified by their view tag (see createCards), and each stack lists its
    // cards bottom to top.
    struct SavedGame: Codable {
        struct Board: Codable {
            var fub:        [Int]
            var deck:       [Int]
            var deal:       [Int]
            var suitStacks: [[Int]]
            var cardStacks: [[Int]]
            // The other games' free cells, and how many cards at the bottom of each lower stack are face down
            var cells:      [[Int]]? = nil
            var hidden:     [Int]?   = nil
        }
        var score:            Int
        var wins:             Int
        var losses:           Int
        var autocomplete:     Bool
        var suitStackStarter: Int
        // nil if the game was just won; the next launch deals a new game
        var board:            Board?
        // nil in games saved before stats were kept
        var stats:            GameStats? = nil
        var gameMoves:        Int?       = nil
        var gameSeconds:      Double?    = nil
        // Which game, how many suits Spider was dealt with, and how many cards Klondike deals at a time; nil in Suze's,
        // as they always were
        var variant:          Variant?   = nil
        var suits:            Int?       = nil
        var draw:             Int?       = nil
        // The game before each turn, oldest first, for Unlimited Undo to take back after the app's been closed; nil in
        // the snapshots themselves, and in games saved before it was kept
        var history:          [SavedGame]? = nil
    }
    
    static var savedGameURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("SavedGame.json")
    
    // A snapshot of the game as it stands, or nil before the first deal
    func currentGame() -> SavedGame? {
        guard !self.suitStacks.isEmpty else {
            return nil
        }
        let table = self.table()
        let ids = { (cards: [PlayingCard]) in cards.map { $0.id } }
        var board = SavedGame.Board(fub: ids(table.blind), deck: ids(table.deck), deal: ids(table.deal),
                                    suitStacks: table.upper.map(ids), cardStacks: table.lower.map(ids))
        let suze = self.variant == .suze
        if !suze {
            board.cells  = table.cells.map(ids)
            board.hidden = table.hidden
        }
        return SavedGame(score: self.score, wins: self.wins, losses: self.losses, autocomplete: self.autoMoves,
                         suitStackStarter: self.suitStackStarter, board: self.justWon ? nil : board,
                         stats: self.stats, gameMoves: self.gameMoves, gameSeconds: self.gameElapsed,
                         variant: suze ? nil : self.variant, suits: suze ? nil : self.tableSuits, draw: suze ? nil : self.tableDraw)
    }
    
    @objc func saveGame() {
        guard var game = self.currentGame() else {
            return
        }
        // Right after New Game, the game it replaced can only be brought back until the first turn, and not once the app's
        // been closed, so the turns before it aren't kept
        if game.board != nil, self.gameBeforeNewGame == nil, !self.undoHistory.isEmpty {
            game.history = self.undoHistory
        }
        do {
            try JSONEncoder().encode(game).write(to: ViewController.savedGameURL(for: self.variant), options: .atomic)
        }
        catch {
            print("Failed to save game: \(error)")
        }
    }
    
    func loadSavedGame() -> SavedGame? {
        guard let data = try? Data(contentsOf: ViewController.savedGameURL(for: self.variant)) else {
            return nil
        }
        return try? JSONDecoder().decode(SavedGame.self, from: data)
    }
    
    // The table a saved board of the other games holds
    func table(_ board: SavedGame.Board, suitStackStarter: Int, suits: Int? = nil, draw: Int? = nil) -> Table {
        let cards = { (ids: [Int]) in ids.map(PlayingCard.init) }
        return Table(blind: cards(board.fub), deck: cards(board.deck), deal: cards(board.deal),
                     upper: board.suitStacks.map(cards), lower: board.cardStacks.map(cards), starter: suitStackStarter,
                     variant: self.variant, cells: (board.cells ?? []).map(cards), hidden: board.hidden ?? [],
                     suits: suits ?? self.tableSuits, draw: draw ?? self.tableDraw)
    }

    // Returns false if the saved board isn't a valid deal, in which case the caller should start a new table.  suits is
    // how many Spider was dealt with, and draw how many cards Klondike deals at a time.
    func restoreBoard(_ board: SavedGame.Board, suitStackStarter: Int, suits: Int? = nil, draw: Int? = nil) -> Bool {
        if self.variant != .suze {
            let table = self.table(board, suitStackStarter: suitStackStarter, suits: suits, draw: draw)
            guard table.isValid else {
                print("Saved board is invalid; ignoring it")
                return false
            }
            self.canUndo = false
            self.build(table)
            return true
        }
        let allTags = board.fub + board.deck + board.deal + board.suitStacks.joined() + board.cardStacks.joined()
        guard allTags.sorted() == Array(0..<52), board.suitStacks.count == 4, board.cardStacks.count == 4 else {
            print("Saved board is invalid; ignoring it")
            return false
        }
        
        self.canUndo = false
        self.cards.removeAll()
        self.createCards()
        var cardsByTag = [Int: Card]()
        for case let card? in self.cards {
            cardsByTag[card.view.tag] = card
        }
        self.cards.removeAll()
        
        // Rebuild each stack the same way initTable does, so card parents get set up by addCard
        let makeStack = { (type: cardStackType, tags: [Int]) -> CardStack in
            let stack = CardStack(type: type)
            for tag in tags {
                let aCard = cardsByTag[tag]!
                stack.addCard(toadd: aCard)
                self.viewTagToCard[tag]  = aCard
                self.viewTagToStack[tag] = stack
            }
            return stack
        }
        
        self.suitStackStarter = suitStackStarter
        self.fub        = makeStack(.fub, board.fub)
        self.suitStacks = board.suitStacks.map { makeStack(.suitstack, $0) }
        self.deck       = makeStack(.deck, board.deck)
        self.deal       = makeStack(.deal, board.deal)
        self.cardStacks = board.cardStacks.map { makeStack(.cardstack, $0) }
        
        for stack in self.suitStacks + self.cardStacks + [self.deck, self.deal, self.fub] {
            self.view.addSubview(stack!.view)
        }
        self.activeCard = nil
        return true
    }
    
    @objc func handleTapGesture(sender: UITapGestureRecognizer) {
        if sender.state == UIGestureRecognizer.State.recognized {
            // handling code
            
            let point = sender.location(in: self.view)
            // Put up the card under point if possible
            self.tryToPutUpCardAtPoint(point: point)
        }
    }
    
    // Spreads out Suze's deal, so every card in it shows, until the next touch
    @objc func handleDealTap(sender: UITapGestureRecognizer) {
        // Not for the tap that just put it back
        guard sender.state == .recognized, self.dealClosedAt.map({ Date().timeIntervalSince($0) > 0.6 }) ?? true,
              self.lastTouchWasTap else {
            return
        }
        self.spreadDeal()
    }

    // Whether the touch ending at point was a tap: quick, and never more than a little way from where it went down, even
    // if it came back (pulling a card off and letting it snap back isn't a tap, nor is holding it)
    func touchWasTap(endingAt point: CGPoint) -> Bool {
        guard let start = self.dragStart, let began = self.touchStartDate else {
            return false
        }
        return !self.touchStrayed && hypot(point.x - start.x, point.y - start.y) < 10 && Date().timeIntervalSince(began) < 0.5
    }

    func spreadDeal() {
        guard let deal = self.deal, !deal.expanded, deal.cards.count > 1 else {
            return
        }
        let frames = self.cardFrames()
        deal.expanded = true
        self.layOutAndSlide(from: frames)
        // Over the stacks it spreads across
        self.view.bringSubviewToFront(deal.view)
        self.keepControlsInFront()
    }

    // Whether a touch on view is on Suze's deal, with cards in it to spread out
    func isOnDeal(_ view: UIView?) -> Bool {
        guard self.variant == .suze, let deal = self.deal, deal.cards.count > 1, let view else {
            return false
        }
        return view === deal.view || view.superview === deal.view
    }

    // Puts the spread-out deal back as any touch goes down, anywhere; on the table, that's all the touch does
    func closeDeal(for touch: UITouch) {
        guard let deal = self.deal, deal.expanded else {
            return
        }
        self.dealClosingTouch = touch
        self.dealClosedAt = Date()
        let frames = self.cardFrames()
        deal.expanded = false
        self.layOutAndSlide(from: frames)
    }

    // Whether a double tap starting on view could put up a card: it has to be a card that isn't in the deck
    func doubleTapCouldPutUp(_ view: UIView?) -> Bool {
        guard let view = view as? UIImageView, let stack = self.viewTagToStack[view.tag] ?? nil else {
            return false
        }
        return stack.stackType != .deck
    }

    func tryToPutUpCardAtPoint(point: CGPoint) {
        // The second tap's touch is cancelled once the double tap is recognized, before or after this; either way the card
        // is no longer being moved
        self.activeTouch = nil
        self.activeCard  = nil
        guard let view = self.view.hitTest(point, with: nil) as? UIImageView, let card = self.viewTagToCard[view.tag] ?? nil,
              let sourceStack = self.viewTagToStack[view.tag] ?? nil, sourceStack.stackType != .deck, card === sourceStack.cards.last else {
            return
        }
        card.cancelMove()
        sourceStack.updateFaces()
        if self.putUp(card: card, from: sourceStack) {
            self.activeCard = nil
            self.finishTurn()
        }
    }
    
    // Moves a card to whichever upper stack will take it; returns whether one did
    @discardableResult
    func putUp(card: Card, from sourceStack: CardStack) -> Bool {
        self.activeCard = card
        guard let destination = self.upperStack(for: card, from: sourceStack),
              self.acceptCardMove(sourceStack: sourceStack, destinationStack: destination, onTopOfCard: destination.cards.last) else {
            return false
        }
        self.performMove(card: card, from: sourceStack, to: destination)
        return true
    }

    // The upper stack card would go to, if any will take it (see Table.upperFor)
    func upperStack(for card: Card, from sourceStack: CardStack) -> CardStack? {
        return self.table().upperFor(self.playingCard(card), from: self.pile(sourceStack.stackType)).flatMap(self.stack(at:))
    }

    
    // Removes every stack and its cards from the screen
    func clearTable() {
        self.stopAutoMoves()
        self.cards.removeAll()
        
        for viewContainer in self.allStacks {
            viewContainer.view.subviews.forEach({ $0.removeFromSuperview() })
            viewContainer.view.removeFromSuperview()
        }
        self.cells.removeAll()
        // The next table makes its own cards; Spider's has more than the others
        self.viewTagToCard.removeAll()
        self.viewTagToStack.removeAll()
    }
    
    @IBAction func startNewGameWithSender(sender: AnyObject) {
        // A game that's already won has nothing to lose, so only unfinished games can be brought back
        let previousGame = self.justWon ? nil : self.currentGame()
        if !self.justWon {
            // Counted while its cards are still on the table
            self.recordGame(won: false)
        }
        
        self.clearTable()
        
        if self.justWon {
            self.endCelebration()
            self.justWon = false
        }
        else {
            self.losses += 1
        }
        
        // Only Suze plays for money
        if self.variant == .suze {
            self.score -= 45
        }
        self.initTable()
        self.startGameStats()
        // MARK: Debug trivial table
        // self.initTableTrivial()
        self.activeCard = nil
        self.redrawTable()
        self.lastTouchDate = Date()
        // Over the new table
        if self.variant == .suze {
            self.floatOffScore("-$45", red: true)
        }
        print("Found \(self.suitStacks.count) suitstacks")
        
        self.gameBeforeNewGame = nil
        if let previousGame = previousGame {
            self.undoHistory.append(previousGame)
            self.offerNewGameUndo(restoring: previousGame)
        }
        self.updateNoMovesBanner()
    }
    
    // The storyboard connects the undo button to undoMove:, so the parameter must be unlabeled
    @IBAction func undoMove(_ sender: Any) {
        self.stopAutoMoves()
        if self.hasUnlimitedUndo {
            self.undoTurn()
            return
        }
        if self.variant != .suze {
            // The free undo brings back the table from before the last turn, or the game New Game replaced
            self.canUndo = false
            self.undoTurn()
            return
        }
        // You only get one undo, which takes the table back to before the last turn
        self.canUndo = false
        _ = self.undoHistory.popLast()
        if self.gameBeforeNewGame != nil {
            self.undoNewGame()
            return
        }
        let frames = self.cardFrames()
        
        if self.deckTaps > 0 {
            self.undoDeckTap()
        }
        else if let move = self.lastMove, move.cards.allSatisfy({ card in move.to.cards.contains(card) }) {
            // Put the cards back in the same order, which also restores their parent links
            for card in move.cards {
                if move.to.stackType == .suitstack {
                    self.score -= 5
                }
                move.to.removeCard(toRemove: card)
                move.from.addCard(toadd: card)
                self.viewTagToStack[card.view.tag] = move.from
            }
            move.to.cards.last?.cardParent = nil
            move.cards.last?.cardParent    = nil
        }
        self.lastMove   = nil
        self.activeCard = nil
        self.layOutAndSlide(from: frames)
        self.updateNoMovesBanner()
    }
    
    // Moves a card, and any cards on top of it, and remembers the move so it can be undone
    func performMove(card: Card, from source: CardStack, to destination: CardStack) {
        self.recordTurn()
        let frames = self.cardFrames()
        // A FreeCell run goes a card at a time, through the free cells and empty columns
        let before = self.table()
        var steps = [Move]()
        if self.variant == .freeCell, let from = self.spot(of: source), let to = self.spot(of: destination),
           let index = source.cards.firstIndex(of: card) {
            steps = before.freeCellSteps(Move(from: from, index: index, to: to))
        }
        let countBefore = destination.cards.count
        self.moveCardBetweenStacks(cardToMove: card, sourceStack: source, destinationStack: destination)
        self.lastMove = (Array(destination.cards[countBefore...]), source, destination)
        self.settleTable()
        self.countMove()
        self.deckTaps = 0
        self.gameBeforeNewGame = nil
        self.canUndo = true
        if steps.count > 1 {
            self.layOutAndSlide(through: steps.dropLast().reduce(into: [before]) { $0.append($0.last!.move($1)) })
        }
        else {
            self.layOutAndSlide(from: frames)
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    
    // MARK: Animation
    
    // Where every card on the table is on screen, partway through a slide or not, in the main view's coordinates, by
    // view tag
    func cardFrames() -> [Int: CGRect] {
        self.shadowsBefore = self.shownShadows()
        var frames = [Int: CGRect]()
        for case let card? in self.viewTagToCard.values {
            if let superview = card.view.superview {
                var frame = card.view.frame
                if card.view.layer.animation(forKey: "position") != nil, let center = card.view.layer.presentation()?.position {
                    frame.origin = CGPoint(x: center.x - frame.width / 2, y: center.y - frame.height / 2)
                }
                frames[card.view.tag] = self.view.convert(frame, from: superview)
            }
        }
        return frames
    }
    
    static let slideDuration: TimeInterval = 0.2

    // Lays out the table, then slides each card that moved from where it was (see cardFrames) to its new place.  A card
    // still sliding from an earlier move, such as when the deck is tapped quickly or Auto Moves is putting cards up,
    // carries on to where it was going, or turns from where it is toward its new place.
    func layOutAndSlide(from oldFrames: [Int: CGRect], duration: TimeInterval = ViewController.slideDuration) {
        // The shadows as they were along with the frames, before the move changed them
        let shadows = self.shadowsBefore ?? self.shownShadows()
        self.shadowsBefore = nil
        self.redrawTable()
        // A card uncovered again, as by Undo before the cards dealt over it land, shows its face again at once
        for (tag, sweep) in self.coverings where self.viewTagToStack[tag]??.cards.last === sweep.card {
            sweep.card.view.layer.removeAnimation(forKey: "covering")
            self.coverings.removeValue(forKey: tag)?.stop()
        }
        if UIAccessibility.isReduceMotionEnabled {
            return
        }
        let moved = self.viewTagToCard.values.compactMap { $0 }.compactMap { card -> (Card, CGRect, CGRect)? in
            guard let superview = card.view.superview, let old = oldFrames[card.view.tag] else {
                return nil
            }
            let end = card.view.frame
            if card.view.layer.animation(forKey: "position") != nil && self.slideTargets[card.view.tag] == end {
                return nil
            }
            let start = superview.convert(old, from: self.view)
            return start.origin == end.origin ? nil : (card, start, end)
        }
        for (card, start, end) in moved {
            let superview = card.view.superview!
            // Keep the moving card above the stacks it passes over, but for the deck's cards settling into its thinner
            // layers, which would otherwise come over the cards just dealt off it
            if !(superview === self.deck?.view && superview.bounds.contains(CGPoint(x: start.midX, y: start.midY))) {
                self.view.bringSubviewToFront(superview)
            }
            card.view.layer.removeAnimation(forKey: "position")
            card.view.layer.removeAnimation(forKey: "bounds")
            // A card moved again, as by Undo, stops turning over or showing what it showed, and casts its shadow as it does now
            card.view.layer.removeAnimation(forKey: "turn")
            card.view.layer.removeAnimation(forKey: "covering")
            self.coverings.removeValue(forKey: card.view.tag)?.stop()
            card.view.layer.removeAnimation(forKey: "shadow")
            card.view.frame = start
            self.slideTargets[card.view.tag] = end
            UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                card.view.frame = end
            }
        }
        if !moved.isEmpty {
            self.keepShadowsUntilCovered(from: shadows, movedCards: Set(moved.map { $0.0 }), duration: duration)
        }
        self.keepControlsInFront()
    }

    // Every card's shadow as it shows now, part way through any change of it
    func shownShadows() -> [Int: (opacity: Float, path: CGPath?)] {
        Dictionary(uniqueKeysWithValues: self.viewTagToCard.values.compactMap { $0 }.map { card in
            let shown = card.view.layer.presentation() ?? card.view.layer
            return (card.view.tag, (opacity: shown.shadowOpacity, path: shown.shadowPath))
        })
    }

    // A card that stays put while cards slide over it, such as the deal's top card as more are dealt onto it, keeps the
    // shadow it cast until they land, then gives it up, blending into its new one over the end of their slide, so it's
    // all gone the moment they're down.  A shadow that grows, as a card is uncovered, shows at once, as the card leaving
    // lets the light in.
    func keepShadowsUntilCovered(from shadows: [Int: (opacity: Float, path: CGPath?)], movedCards: Set<Card>, duration: TimeInterval) {
        for card in self.viewTagToCard.values.compactMap({ $0 }) where !movedCards.contains(card) {
            let layer = card.view.layer
            guard let old = shadows[card.view.tag] else {
                continue
            }
            // Fainter, or cut back, as a card in the middle of the deal's fan only shadows its sides.  One that isn't, say
            // uncovered again by Undo before the cards landed, shows its shadow as it is now.
            let trimmed = old.path.flatMap { from in layer.shadowPath.map { !$0.boundingBoxOfPath.contains(from.boundingBoxOfPath) } } ?? false
            guard old.opacity > 0 && (layer.shadowOpacity < old.opacity || layer.shadowOpacity > 0 && trimmed) else {
                layer.removeAnimation(forKey: "shadow")
                continue
            }
            let keyTimes: [NSNumber] = [0, 0.6, 1]
            let opacity = CAKeyframeAnimation(keyPath: "shadowOpacity")
            opacity.values   = [old.opacity, old.opacity, layer.shadowOpacity]
            opacity.keyTimes = keyTimes
            var animations: [CAAnimation] = [opacity]
            if let from = old.path, let to = layer.shadowPath {
                let path = CAKeyframeAnimation(keyPath: "shadowPath")
                path.values   = [from, from, to]
                path.keyTimes = keyTimes
                animations.append(path)
            }
            let group = CAAnimationGroup()
            group.animations = animations
            group.duration   = duration
            animations.forEach { $0.duration = duration }
            layer.add(group, forKey: "shadow")
        }
    }
    
    static let passageStepDuration: TimeInterval = 0.115

    // How long a card dealt off the deck, or turned back into it, takes to slide and turn over
    static let dealDuration: TimeInterval = 0.3

    // The cards in the deck, and what every card shows, before a deal (see turnOverDealtCards)
    func deckBeforeDeal() -> (deck: Set<Card>, images: [Card: UIImage?]) {
        let cards = self.viewTagToCard.values.compactMap { $0 }
        return (Set(self.deck?.cards ?? []), Dictionary(uniqueKeysWithValues: cards.map { ($0, $0.view.image) }))
    }

    // Turns over the cards a deal took off the deck, which leave it as a face-down packet, and those turned back into it:
    // the deal turned over as a whole, so each shows its face, in the deal's order, until it comes round to its back
    func turnOverDealtCards(since before: (deck: Set<Card>, images: [Card: UIImage?])) {
        let deck = self.deck?.cards ?? []
        let now = Set(deck)
        let dealt = before.deck.subtracting(now).map { (card: $0, from: Optional(Card.backImage), to: UIImage?.none, under: 0) }
        let returned = deck.enumerated().filter { !before.deck.contains($0.element) }
            .map { (card: $0.element, from: Optional($0.element.faceImage), to: Optional(Card.backImage), under: deck.count - $0.offset) }
        self.turnOver(dealt + returned)
    }

    // Turns over each card that came off the deck, or went back into it, as it slides there, from what it showed (its
    // back, or its face) to what it shows now, or to, about its upright middle, as a card is turned over by hand.  It's
    // all in the animation: the card already shows what it will, and is flat on the table, whatever happens while it
    // turns.  Cards turned over together stack the other way up until they come round, each under cards above it.
    func turnOver(_ cards: [(card: Card, from: UIImage?, to: UIImage?, under: Int)], duration: TimeInterval = ViewController.dealDuration) {
        guard !UIAccessibility.isReduceMotionEnabled else {
            return
        }
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / 600
        let turned = { (angle: CGFloat) in NSValue(caTransform3D: CATransform3DRotate(perspective, angle, 0, 1, 0)) }
        for (card, from, to, under) in cards {
            guard let from, from !== card.view.image || to != nil else {
                continue
            }
            // Edge on halfway, when the other side comes round
            let turn = CAKeyframeAnimation(keyPath: "transform")
            turn.values   = [turned(0), turned(-.pi / 2), turned(.pi / 2), turned(0)]
            turn.keyTimes = [0, 0.5, 0.5, 1]
            turn.timingFunctions = [CAMediaTimingFunction(name: .easeIn), CAMediaTimingFunction(name: .linear), CAMediaTimingFunction(name: .easeOut)]
            // The side it showed, until then, and the side it comes round to, until it lands
            let sides = CAKeyframeAnimation(keyPath: "contents")
            sides.calculationMode = .discrete
            sides.values   = [ViewController.sharp(from, on: card.view) as Any, (to ?? card.view.image).flatMap { ViewController.sharp($0, on: card.view) } as Any]
            sides.keyTimes = [0, 0.5, 1]
            // Held up off the table, so the side turning away doesn't go under the cards beside it
            let width = card.view.bounds.width
            let lift = CAKeyframeAnimation(keyPath: "zPosition")
            lift.values   = [width + CGFloat(under), width + CGFloat(under), width, width]
            lift.keyTimes = [0, 0.5, 0.5, 1]
            let group = CAAnimationGroup()
            group.animations = [turn, sides, lift]
            group.duration   = duration
            turn.duration  = duration
            sides.duration = duration
            lift.duration  = duration
            card.view.layer.add(group, forKey: "turn")
        }
    }

    // Shows image on a card for a while, over what it shows
    // An image drawn at a view's size in the screen's pixels, to show on its layer in an animation.  The faces are drawn
    // from vector art, which a card's view draws sharp at its size, but whose own bitmap, cgImage, is small, and blurred
    // when stretched over the card.
    static func sharp(_ image: UIImage, on view: UIView) -> CGImage? {
        let size  = view.bounds.size
        let scale = view.window?.screen.scale ?? view.traitCollection.displayScale
        guard size.width > 0, size.height > 0 else {
            return image.cgImage
        }
        let key = "\(ObjectIdentifier(image).hashValue) \(image.size.width)x\(image.size.height) \(size.width)x\(size.height)@\(scale)" as NSString
        if let drawn = ViewController.sharpImages.object(forKey: key) {
            return drawn.cgImage
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let drawn = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        ViewController.sharpImages.setObject(drawn, forKey: key)
        return drawn.cgImage
    }
    static let sharpImages = NSCache<NSString, UIImage>()

    func holding(_ image: UIImage, on view: UIView, for duration: TimeInterval) -> CAAnimation {
        let hold = CABasicAnimation(keyPath: "contents")
        let sharp = ViewController.sharp(image, on: view)
        hold.fromValue = sharp
        hold.toValue   = sharp
        hold.duration  = duration
        return hold
    }

    // Lays out the table, then puts the cards of a FreeCell run back in its column at once, if it was dropped
    // elsewhere, and slides them through tables, the ones the run passes through as it goes a card at a time (see
    // Table.freeCellSteps), a step at a time, each card waiting while the others go
    func layOutAndSlide(through tables: [Table]) {
        let end = self.table()
        var stops = [[Int: CGRect]]()
        for table in tables + [end] {
            self.show(table)
            self.redrawTable()
            var frames = [Int: CGRect]()
            for case let card? in self.viewTagToCard.values {
                if let superview = card.view.superview {
                    frames[card.view.tag] = self.view.convert(card.view.frame, from: superview)
                }
            }
            stops.append(frames)
        }
        if UIAccessibility.isReduceMotionEnabled {
            return
        }
        let moving = self.viewTagToCard.values.compactMap { $0 }.filter { card in
            let origins = stops.compactMap { $0[card.view.tag]?.origin }
            return origins.contains { $0 != origins[0] }
        }
        let durations = Array(repeating: ViewController.passageStepDuration, count: stops.count - 1)
        let total = durations.reduce(0, +)
        let keyTimes = durations.reduce(into: [0.0]) { $0.append($0.last! + $1) }.map { NSNumber(value: $0 / total) }
        for card in moving {
            let superview = card.view.superview!
            let frames = stops.map { $0[card.view.tag]! }
            self.view.bringSubviewToFront(superview)
            card.view.layer.removeAnimation(forKey: "position")
            card.view.layer.removeAnimation(forKey: "bounds")
            let animation = CAKeyframeAnimation(keyPath: "position")
            animation.values = frames.map { frame in
                let frame = superview.convert(frame, from: self.view)
                return NSValue(cgPoint: CGPoint(x: frame.midX, y: frame.midY))
            }
            animation.keyTimes = keyTimes
            animation.timingFunctions = durations.map { _ in CAMediaTimingFunction(name: .easeInEaseOut) }
            animation.duration = total
            card.view.layer.add(animation, forKey: "position")
            self.slideTargets[card.view.tag] = card.view.frame
        }
        self.passageEnds = Date(timeIntervalSinceNow: total)
        self.keepControlsInFront()
    }

    // How long until a FreeCell run going through the free cells gets where it's going
    var passageTimeLeft: TimeInterval {
        max(0, self.passageEnds?.timeIntervalSinceNow ?? 0)
    }

    func undoDeckTap() {
        print("KDR Undoing deck tap")
        
        if self.deal!.cards.isEmpty {
            /* Move everything from the deck back to the deal */
           let deckCount = self.deck!.cards.count
            for _ in 0..<deckCount {
                let aCard = self.deck?.getTopCard()
                aCard!.cardParent = nil
                self.deal!.addCard(toadd: aCard!)
                self.deal!.cards.last!.faceUp = true
                self.viewTagToStack[aCard!.view.tag] = self.deal
            }
        }
        else {
            /* Take the top 3 cards from the deal and move them to the deck */
            let dealCount = self.deal!.cards.count
            var i = 0
            while i < self.deckTaps && i < dealCount {

                let aCard = self.deal!.getTopCard()
                // Set child cards of card being moved back to have no parent, so they aren't linked to things in the deck.
                
                self.deck!.addCard(toadd: aCard!)
                
                self.deal!.cards.last?.cardParent = nil
                
                self.deck!.cards.last?.faceUp = false
                self.viewTagToStack[aCard!.view.tag] = self.deck;
                i += 1
            }
        }
        
        self.activeCard = nil

        print("Deck has \(self.deck!.cards.count) cards")
        print("Deal has \(self.deal!.cards.count) cards")
    }
    
    
    func initTable() {
        print("Init table called")
        self.canUndo = false
        
        self.view.restorationIdentifier = "mainView"
        
        guard self.cards.count == 0 else {
            // We already have cards.  This should never happen.
            print("Bailing from initTable: cards count: \(self.cards.count)")
            return
        }
        if self.variant != .suze {
            self.build(Table.deal(self.variant, suits: self.spiderSuits, draw: self.klondikeDraw))
            return
        }
        
        
        // Create cards and shuffle them
        self.createCards()
        // scripts/screenshots.sh passes -ScreenshotSeed so the App Store screenshots always show the same deal
        if UserDefaults.standard.object(forKey: "ScreenshotSeed") != nil {
            var generator = SeededGenerator(seed: UInt64(UserDefaults.standard.integer(forKey: "ScreenshotSeed")))
            self.cards.shuffle(using: &generator)
        }
        else if let tags = self.dealing.deals?.shuffledTags() {
            // createCards made them in tag order
            self.cards = tags.map { self.cards[$0] }
        }
        else {
            self.cards.shuffle()
        }
        
        // Make sure the suitStack and cardStack arrays are clear (maybe this should be in startNewGame instead?)
        self.suitStacks.removeAll()
        self.cardStacks.removeAll()
        
        print("Cards created: \(self.cards.count)")
        
        // Create the face up blind (fub)
        
        self.fub = CardStack(type: .fub)
        for _ in 0..<13 {
            addCardToStack(dest: self.fub!)
        }

        // Create the suitstacks (upper stacks)
        for i in 0..<4 {
            let aSuitStack = CardStack(type: .suitstack)
            if i == 0 {
                let aCard = self.addCardToStack(dest: aSuitStack)
                self.suitStackStarter = aCard.rank
            }
            self.suitStacks.append(aSuitStack)
            self.view.addSubview(aSuitStack.view)
        }
        
        // Create the deck
        self.deck = CardStack(type: .deck)
        for _ in 0..<34 {
            self.addCardToStack(dest: self.deck!)
        }
        
        // Create the deal
        self.deal = CardStack(type: .deal)
        
        // Create the four card stacks (lower stacks)
        for _ in 0..<4 {
            let aCardStack = CardStack(type: .cardstack)
            self.addCardToStack(dest: aCardStack)
            self.cardStacks.append(aCardStack)
            self.view.addSubview(aCardStack.view)
        }
        
        self.view.addSubview(self.deck!.view)
        self.view.addSubview(self.deal!.view)
        self.view.addSubview(self.fub!.view)
        self.activeCard = nil
        
        print("Deck has \(self.deck!.cards.count)")
    }
    
    
    
    @discardableResult
    func addCardToStack(dest: CardStack) -> Card{
        let aCard = self.cards.removeFirst()!
        dest.addCard(toadd: aCard)
        self.viewTagToCard[aCard.view.tag]  = aCard
        self.viewTagToStack[aCard.view.tag] = dest
        return aCard

    }
   
    
    func initTableTrivial() {
        print("Init table TRIVIAL called")
        self.canUndo = false
        
        self.view.restorationIdentifier = "mainView"
        
        guard self.cards.count == 0 else {
            // We already have cards.  This should never happen.
            print("Bailing from initTableTrivial: cards count: \(self.cards.count)")
            return
        }
        
        
        // Create cards and shuffle them
        self.createCards()
        
        // Make sure the suitStack and cardStack arrays are clear (maybe this should be in startNewGame instead?)
        self.suitStacks.removeAll()
        self.cardStacks.removeAll()
        self.fub!.cards.removeAll()
        self.deck!.cards.removeAll()
        self.deal!.cards.removeAll()
        
        print("Cards created: \(self.cards.count)")
        
        // Create the suitstacks and cardstacks
        for i in 0..<4 {
            let aSuitStack = CardStack(type: .suitstack)
            for _ in 0..<10 {
                self.addCardToStack(dest: aSuitStack)
            }
            self.suitStacks.append(aSuitStack)
            self.view.addSubview(aSuitStack.view)
            
            let aCardStack = CardStack(type: .cardstack)
            let topCard    = self.cards.removeFirst()!
            let middleCard = self.cards.removeFirst()!
            let bottomCard = self.cards.removeFirst()!
            
            topCard.faceUp    = true
            middleCard.faceUp = true
            bottomCard.faceUp = true
            
            if i == 2 {
                self.fub!.addCard(toadd: topCard)
                aCardStack.addCard(toadd: bottomCard)
                aCardStack.addCard(toadd: middleCard)
            }
            else if(i==3) {
                self.deal!.addCard(toadd: topCard)
                aCardStack.addCard(toadd: bottomCard)
                aCardStack.addCard(toadd: middleCard)
            }
            else {
                aCardStack.addCard(toadd: bottomCard)
                aCardStack.addCard(toadd: middleCard)
                aCardStack.addCard(toadd: topCard)
            }
            self.viewTagToCard[topCard.view.tag]  = topCard;
            self.viewTagToStack[topCard.view.tag] = aCardStack;
            
            self.viewTagToCard[bottomCard.view.tag]  = bottomCard;
            self.viewTagToStack[bottomCard.view.tag] = aCardStack;
            
            self.viewTagToCard[middleCard.view.tag]  = middleCard;
            self.viewTagToStack[middleCard.view.tag] = aCardStack;
            
            
            self.cardStacks.append(aCardStack)
            self.view.addSubview(aCardStack.view)
        }

        self.view.addSubview(self.deck!.view)
        self.view.addSubview(self.deal!.view)
        self.view.addSubview(self.fub!.view)
        
        print("Deck has \(self.deck!.cards.count)")
    }

    
    /*
        This function (redrawTable) is where the table layout actually gets done.  initTable just sets up the structures
        All of this is pretty hiddeous, with way too many constants but at least they're (mostly) based off of the screen size handed to us.
    */

    func redrawTable() {
        guard !self.suitStacks.isEmpty else {
            // No table yet
            return
        }
        let controls = self.updateControlPlacement()
        self.view.layoutIfNeeded()
        let bounds = self.view.bounds
        let safe   = self.view.safeAreaInsets
        // Below New Game and Undo, or the top of the safe area beside iPhone Duo's strip
        let barBottom = controls.undo.map { $0.maxY + 10 } ?? safe.top
        let landscape = self.isLandscape
        let strip     = self.barsInStrip
        // Fanned stacks may reach down to the row of the "..." button and the score, or in portrait to just above the
        // banners over it
        let tableBottom = landscape
            ? controls.menu.minY - 8
            : controls.menu.minY - ViewController.bannerSpacing - ViewController.bannerHeight - 8
        // The roomy layout and its big cards, whatever the device: a full iPad, or iPhone Duo unfolded.  Narrow windows
        // (Split View, Slide Over, Stage Manager, a folded Duo) use the compact layout.
        let isPad = self.roomyTable
        self.updateCardFaces()
        if self.variant != .suze {
            let left  = landscape ? (strip ? safe.left + 16 : (controls.newGame?.maxX ?? safe.left) + 16) : controls.newGame?.minX ?? safe.left + 16
            let right = landscape ? (strip ? bounds.width - safe.right - 16 : (controls.undo?.minX ?? bounds.width - safe.right) - 16)
                                  : controls.undo?.maxX ?? bounds.width - safe.right - 16
            let top   = landscape ? (strip ? safe.top + 16 : controls.undo?.minY ?? barBottom) : barBottom
            self.layOutPatience(left: left, right: right, top: top, tableBottom: tableBottom, landscape: landscape, roomy: isPad)
            self.updateAccessibility()
            return
        }
        
        var cardWidth, cardHeight: CGFloat
        var fubPoint, deckPoint, dealPoint: CGPoint
        var stackXs = [CGFloat]()
        var toprowSpacer, secondSpacer: CGFloat
        // How far right the deal may spread out (see CardStack.spreadOut)
        var spreadRight: CGFloat
        
        if landscape {
            // Two long rows between New Game and Undo, starting level with them: the blind, deck and deal side by side,
            // then a wider gap and the four stacks.  The top row takes 1.5 card heights (its cards, the one under an upper
            // stack's top card peeking out below, and a gap), leaving the lower stacks 1.3 to fan in.  On iPhone Duo the
            // buttons are in the strip, so the rows use the whole table.
            let top   = strip ? safe.top + 16 : controls.undo?.minY ?? barBottom
            let left  = strip ? safe.left + 16 : (controls.newGame?.maxX ?? safe.left) + 16
            let right = strip ? bounds.width - safe.right - 16 : (controls.undo?.minX ?? bounds.width - safe.right) - 16
            cardHeight = (tableBottom - top) / 2.8
            cardWidth  = cardHeight / Card.aspectRatio
            // The roomy table's cards are limited by its width, so they sit closer together to be bigger
            var gap    = cardWidth / (isPad ? 8 : 5)
            let stacksGap = isPad ? 0.4 : 0.6
            let rowWidth = { 7*cardWidth + 5*gap + cardWidth*stacksGap }
            if rowWidth() > right - left {
                let scale = (right - left) / rowWidth()
                cardWidth *= scale; cardHeight *= scale; gap *= scale
            }
            let rowLeft = left + (right - left - rowWidth()) / 2
            toprowSpacer = top
            // Upper stacks show the card under their top one this far below it (see CardStack.resize)
            let peek     = isPad ? 30 : CGFloat(Int(cardHeight/2.5))
            secondSpacer = toprowSpacer + cardHeight + peek + cardHeight*0.1
            fubPoint  = CGPoint(x: rowLeft, y: toprowSpacer)
            deckPoint = CGPoint(x: rowLeft + cardWidth + gap, y: toprowSpacer)
            dealPoint = CGPoint(x: rowLeft + 2*(cardWidth + gap), y: toprowSpacer)
            spreadRight = right
            let stacksLeft = rowLeft + 3*cardWidth + 2*gap + cardWidth*stacksGap
            stackXs = (0..<4).map { stacksLeft + CGFloat($0)*(cardWidth + gap) }
        }
        else {
            // From New Game's left edge to Undo's right: the blind over the deck and deal on the left, and the four stacks
            // on the right.  On iPhone 7 card widths in all, with the stacks close together; on the roomier table 7.6, a
            // fifth of a card apart.  iPhone Duo keeps its navigation buttons in a strip down the side, outside the safe area.
            let left  = controls.newGame?.minX ?? safe.left + 16
            let right = controls.undo?.maxX ?? bounds.width - safe.right - 16
            cardWidth  = (right - left) / (isPad ? 7.6 : 7)
            cardHeight = cardWidth * Card.aspectRatio
            let spacer = isPad ? cardWidth * 0.2 : cardWidth / 15
            
            toprowSpacer = barBottom + cardHeight*0.1  // Space from the top of the screen to the first row of cards.
            // The second row starts just below the blind with all 13 of its cards fanned out
            secondSpacer = toprowSpacer + cardHeight + CGFloat(12*CardStack.fannedSliceHeight) + cardHeight*0.15
            
            fubPoint  = CGPoint(x: left, y: toprowSpacer)
            deckPoint = CGPoint(x: left, y: secondSpacer)
            dealPoint = CGPoint(x: left + cardWidth*1.4, y: secondSpacer)
            spreadRight = right
            stackXs   = (0..<4).map { right - 4*cardWidth - 3*spacer + CGFloat($0)*(cardWidth + spacer) }
        }
        
        // Get integer versions as that's what resize takes (maybe it shouldn't?)
        let cardHeightInt = Int(cardHeight)
        let cardWidthInt  = Int(cardWidth)
        let place = { (stack: CardStack?, point: CGPoint) in
            stack!.resize(point: point, width: cardWidthInt, cardHeight: cardHeightInt, maxHeight: Int(tableBottom - point.y), compact: !isPad)
        }
        
        place(self.fub, fubPoint)
        place(self.deck, deckPoint)
        place(self.deal, dealPoint)
        if self.deal!.expanded {
            self.deal!.spreadOut(within: CGRect(x: 0, y: 0, width: spreadRight, height: tableBottom), width: cardWidthInt, cardHeight: cardHeightInt)
        }
        for i in 0..<4 {
            place(self.suitStacks[i], CGPoint(x: stackXs[i], y: toprowSpacer))
            place(self.cardStacks[i], CGPoint(x: stackXs[i], y: secondSpacer))
        }
        self.updateAccessibility()
    }
    
    func createCards() {
        var tagCounter  = 0;
        
        for suit in [cardSuit.Clubs, .Diamonds, .Hearts, .Spades] {
            for i in 1...13 {
                let aCard = Card(suit: suit, rank: i, tag: tagCounter)
                self.cards.append(aCard)
                tagCounter += 1;
            }
        }
    }
    
    // MARK: Touches Implementations
    override dynamic func touchesBegan(_ touches:Set<UITouch>, with event: UIEvent?) {
        self.lastTouchWasTap = false
        // The touch that put the spread-out deal back
        if let closing = self.dealClosingTouch, touches.contains(closing) {
            return
        }
        // Ignore a second finger while one is moving a card, unless that finger's touch went away without telling us
        if let active = self.activeTouch, active.phase != .ended && active.phase != .cancelled {
            return
        }
        guard let touch = touches.first else {
            return
        }
        self.activeTouch = touch
        let point = touch.location(in: self.view)
        self.beginTouch(at: point, on: self.view.hitTest(point, with: event))
    }
    
    // Picks up the card in viewTapped, if it can be played, or notes a touch on the empty table
    func beginTouch(at point: CGPoint?, on viewTapped: UIView?) {
        self.tableTapStart  = nil
        self.dragStart      = point
        self.touchStartDate = Date()
        self.touchStrayed   = false
        if viewTapped!.isKind(of:UIImageView.self) {
            let card  = self.viewTagToCard[viewTapped!.tag]!
            let stack = self.viewTagToStack[viewTapped!.tag]!
            // Cards under the top of the blind and deal can't be played, and picking one up would drag the blank cards above it;
            // nor can face-down cards, or in the other games cards that couldn't move with the ones on top of them
            if (stack?.stackType == .fub || stack?.stackType == .deal) && card !== stack?.cards.last || !self.canPickUp(card!, in: stack!) {
                self.activeCard            = nil
                self.activeCardSourceStack = nil
            }
            else {
                self.activeCard            = card
                self.activeCardSourceStack = stack
                self.activeCard?.savePos()
                self.liftRun(startingAt: self.activeCard!)
                if stack?.stackType != .deck {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
                }
            }
        }
        else {
            self.activeCard            = nil
            self.activeCardSourceStack = nil
            // The table itself or an empty stack's outline, not a banner
            let stackViews = self.allStacks.map { $0.view }
            if viewTapped === self.view || stackViews.contains(where: { $0 === viewTapped }) {
                self.tableTapStart = point
            }
        }
        
        if (self.activeCard != nil) {
            self.xCap = Int(point!.x - self.activeCard!.view.frame.origin.x)
            self.yCap = Int(point!.y - self.activeCard!.view.frame.origin.y)
        }
    }
    
    // Brings a card being picked up, and the cards on top of it, above everything else so they stay visible while dragged
    func liftRun(startingAt card: Card) {
        card.view.superview?.bringSubviewToFront(card.view)
        if let stackView = card.view.superview {
            self.view.bringSubviewToFront(stackView)
        }
        var cardParent = card.cardParent
        while cardParent != nil {
            cardParent!.view.superview?.bringSubviewToFront(cardParent!.view)
            cardParent = cardParent?.cardParent
        }
    }
    
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = self.activeTouch, touches.contains(touch) else {
            return
        }
        let point: CGPoint? = touch.location(in: self.view)
        if let start = self.dragStart, hypot(point!.x - start.x, point!.y - start.y) >= 10 {
            self.touchStrayed = true
        }
        
        if self.activeCard != nil && self.activeCardSourceStack?.stackType != .deck {
            self.activeCard!.setPos(point: CGPoint(x: point!.x - CGFloat(self.xCap), y: point!.y - CGFloat(self.yCap)))
            // Show what the drag uncovers (only once the card moves, so taps don't flash it)
            self.activeCardSourceStack?.updateFaces(lifting: self.activeCard)
            self.updateDropHighlight()
        }
    }
    
    // TODO: refactor touchesEnded.  It's convoluted, does too much, and just bad all around.
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = self.activeTouch, touches.contains(touch) else {
            return
        }
        self.activeTouch = nil
        self.lastTouchWasTap = self.touchWasTap(endingAt: touch.location(in: self.view))
        if self.justWon {
            return
        }
        self.endTouch(at: touch.location(in: self.view))
    }
    
    // Drops the card being moved at point, or deals if the touch was a tap on the empty table
    func endTouch(at point: CGPoint?) {
        var droppedOnCardStack: CardStack? = nil
        self.removeDropHighlight()
        // A card dragged somewhere it can't go taps as it goes back, as gently as picking it up (a tap that doesn't move it doesn't)
        let draggedCard = self.activeCardSourceStack?.stackType == .deck ? nil : self.activeCard
        let dragged = draggedCard != nil && self.dragStart.map { hypot(point!.x - $0.x, point!.y - $0.y) >= 10 } == true
        defer {
            if dragged, let card = draggedCard, self.viewTagToStack[card.view.tag] ?? nil === self.activeCardSourceStack {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
            }
        }
        
        // A tap anywhere off the cards deals, as if the deck had been tapped
        if let start = self.tableTapStart, hypot(point!.x - start.x, point!.y - start.y) < 10 {
            self.tableTapStart = nil
            self.tapDeck()
            self.finishTurn()
            return
        }
        self.tableTapStart = nil
        if self.activeCard != nil {
            // Where the drop highlight shows, or else wherever the card is, to be turned down there
            droppedOnCardStack = self.dropTarget() ?? self.findStackUnderHover(hover: self.activeCard!.view)
            
        }
        
        // if the deck is empty, we have to be able to detect a click on it with no card
        if droppedOnCardStack == nil {
            droppedOnCardStack = self.findActiveStack(point: point!)
            
        }
        
        if droppedOnCardStack == nil {
            // Not dropped on a stack; put it back where it was (card move to nowhere)
            self.activeCard?.cancelMove()
        }
        else {
            
            // Tapped deck
            
            if droppedOnCardStack!.stackType == .deck && (self.deck!.cards.isEmpty || self.activeCardSourceStack?.stackType == .deck) {
                self.tapDeck()
            }
            else if(droppedOnCardStack?.stackType == .cardstack || droppedOnCardStack?.stackType == .suitstack || droppedOnCardStack?.stackType == .cell) {
                let droppedOnCard = droppedOnCardStack!.cards.last
                // No card picked up (say, a touch on one that couldn't move) has nothing to drop
                if let card = self.activeCard, let source = self.activeCardSourceStack,
                   self.acceptCardMove(sourceStack: source, destinationStack: droppedOnCardStack!, onTopOfCard: droppedOnCard) {
                    self.performMove(card: card, from: source, to: droppedOnCardStack!)
                }
                else {
                    // Card move to cardstack or suitstack cancelled because it wasn't accepted
                    // Cancelling a stack drag; clean up everything.
                    print("move canceled due to lack of acceptance")
                    //var rect = self.activeCard!.view.frame
                    // TODO: investigate that 45, might be a source of problems.
                    //rect.size.height = self.view.bounds.size.height - self.activeCard!.view.frame.origin.y+45
                    self.activeCard?.cancelMove()
                }
            }
            else {
                // Card move to invalid stack type
                if let activeCard = self.activeCard {
                    activeCard.cancelMove()
                }
            }
        }
        // A card that went back covers the one under it again
        self.activeCardSourceStack?.updateFaces()
        
        self.finishTurn()
    }
    // iOS cancels touches it takes over mid-drag, such as for an incoming call or a system gesture; put the cards back
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = self.activeTouch, touches.contains(touch) else {
            return
        }
        self.activeTouch = nil
        self.removeDropHighlight()
        if self.justWon {
            return
        }
        self.activeCard?.cancelMove()
        self.activeCardSourceStack?.updateFaces()
        self.activeCard = nil
    }
    // MARK: End of touches implementations
    
    // Deals up to three cards from the deck, or turns the deal back over when the deck is empty
    func tapDeck() {
        if self.variant != .suze {
            self.dealPatience()
            return
        }
        self.recordTurn()
        let frames = self.cardFrames()
        let before = self.deckBeforeDeal()
        let shown  = self.deal?.cards.last
        defer {
            self.layOutAndSlide(from: frames, duration: ViewController.dealDuration)
            self.turnOverDealtCards(since: before)
            // The card on top of the deal keeps its face while the new cards slide over it, as a card does, going
            // blank where they pass over it, so what peeks out from under them is blank by the time they land
            if let shown = shown, shown !== self.deal?.cards.last, self.viewTagToStack[shown.view.tag] ?? nil === self.deal,
               !UIAccessibility.isReduceMotionEnabled {
                let hold = self.holding(shown.faceImage, on: shown.view, for: ViewController.dealDuration)
                self.coverings.removeValue(forKey: shown.view.tag)?.stop()
                // One still turning over itself, dealt a moment ago, just keeps its face until they land
                if shown.view.layer.animation(forKey: "turn") == nil {
                    let deal   = self.deal!.cards
                    let movers = deal.firstIndex(of: shown).map { Array(deal[($0 + 1)...]) } ?? []
                    let sweep  = CoveringSweep(card: shown, movers: movers, duration: ViewController.dealDuration)
                    sweep.done = { [weak self] in
                        if self?.coverings[shown.view.tag] === sweep {
                            self?.coverings.removeValue(forKey: shown.view.tag)
                        }
                    }
                    self.coverings[shown.view.tag] = sweep
                    hold.delegate = sweep
                }
                shown.view.layer.add(hold, forKey: "covering")
            }
        }
        if self.deck!.cards.isEmpty {
            // tapped empty deck
            self.activeCard?.cancelMove()
            let dealCount = self.deal!.cards.count
            for _ in 0..<dealCount {
                if let aCard = self.deal?.getTopCard() {
                    aCard.cardParent = nil
                    self.deck?.addCard(toadd: aCard)
                    self.deck!.cards.last?.faceUp = false
                    self.viewTagToStack[aCard.view.tag] = self.deck
                }
            }
            // Any non-zero count works here: undoDeckTap moves the whole deck back when the deal is empty
            self.deckTaps = 1
        }
        else {
            // Take up to 3 cards from the deck and move them to the deal
            print("Deck tapped")
            let deckCount  = self.deck!.cards.count
            self.deckTaps  = 0
            let cardsToAdd = 3 > deckCount ? deckCount : 3
            for _ in 0..<cardsToAdd {
                if let aCard = self.deck?.getTopCard() {
                    self.deal?.addCard(toadd: aCard)
                    self.viewTagToStack[aCard.view.tag] = self.deal
                }
                self.deckTaps += 1
            }
        }
        self.canUndo = true
        self.gameBeforeNewGame = nil
        self.lastMove   = nil
        self.activeCard = nil
        self.lastTouchDate  = Date()
        
        // Refresh the appropriate rectangles (if used the moveCardBetweenStacks function above this wouldn't be necessary, but it needs to be smarter about 
        // things like parent relationships first)
        if self.deal!.cards.isEmpty {
            // Reset the size of the rectangle for the deal
            var rec  = self.deal!.view.frame
            rec.size = CGSizeMake(rec.size.width, self.deck!.view.frame.size.height)
            self.deal!.view.frame = rec
        }
    }
    
    // Everything that happens after the player moves: automatic moves, layout, and checking for a win
    func finishTurn() {
        // A card put up once every card is out on the table: the rest follow it up, one by one
        // In the other games any move can leave nothing to do but put them up, such as turning the last face-down card
        if !self.finishingWin, self.lastMove?.to.stackType == .suitstack || self.variant != .suze && self.lastMove != nil, self.winIsCertain() {
            self.finishWin()
            return
        }
        // Re-lay out so stacks that grew squeeze to fit above the toolbar
        self.layOutAndSlide(from: self.cardFrames())
        if self.autoMoves && !self.finishingWin {
            self.startAutoMoves()
        }
        self.checkForWin()
        self.updateNoMovesBanner()
    }
    
    // The stack a card being dragged overlaps
    func findStackUnderHover(hover: UIImageView) -> CardStack? {
        let hoverMainViewRect = self.view.convert(hover.frame, from: hover.superview)
        return self.stacksToFind.first { $0.view.frame.intersects(hoverMainViewRect) }
    }
    
    func findActiveStack(point: CGPoint) -> CardStack? {
        return self.stacksToFind.first { $0.view.frame.contains(point) }
    }

    // The order findStackUnderHover and findActiveStack look through the stacks
    var stacksToFind: [CardStack] {
        return (self.cardStacks + self.suitStacks).compactMap { $0 } + self.cells + [self.deck, self.deal, self.fub].compactMap { $0 }
    }
    
    // Wins once every card is up
    func checkForWin() {
        if self.suitStacks.allSatisfy({ $0!.cards.count == 13 }) {
            self.runVictory()
        }
    }

    func runVictory() {
        if !self.justWon {
            self.announce(self.variant == .suze ? "You won! $250" : "You won!")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            self.activeCard = nil
            self.recordGame(won: true)
            self.score += self.variant == .suze ? 250 : 0
            self.wins += 1
            // A won game is over, so there's nothing to go back to
            self.undoHistory.removeAll()
            self.canUndo = false
            
            self.celebrateWin()
        }
        self.justWon = true
    }
    
    // Whether card and the ones on top of it can move together, as the rules say (see Table.isRun)
    func isRun(from card: Card, in stack: CardStack) -> Bool {
        guard let spot = self.spot(of: stack), let index = stack.cards.firstIndex(of: card) else {
            return false
        }
        return self.table().isRun(spot, index)
    }

    // Whether card can be picked up: face up, and the top card or the start of cards that move together
    func canPickUp(_ card: Card, in stack: CardStack) -> Bool {
        guard self.variant != .suze, let spot = self.spot(of: stack), let index = stack.cards.firstIndex(of: card) else {
            return true
        }
        let table = self.table()
        return spot.pile == .deck || table.isFaceUp(spot, index) && (index == stack.cards.count - 1 || spot.pile == .lower && table.isRun(spot, index))
    }
    
    // Whether activeCard (and any cards on top of it) can move onto destinationStack, adding $5 in Suze if it's going to
    // an upper stack
    func acceptCardMove(sourceStack: CardStack, destinationStack: CardStack, onTopOfCard: Card?) -> Bool {
        guard let card = self.activeCard, self.canMove(card, from: sourceStack, to: destinationStack, onTopOfCard: onTopOfCard) else {
            return false
        }
        if destinationStack.stackType == .suitstack && self.variant == .suze {
            self.score += 5
        }
        return true
    }
    
    // Whether card, with the cards on top of it, can move from sourceStack to destinationStack (see Table.canMove)
    func canMove(_ card: Card, from sourceStack: CardStack, to destinationStack: CardStack, onTopOfCard: Card?) -> Bool {
        guard let from = self.spot(of: sourceStack), let to = self.spot(of: destinationStack),
              let index = sourceStack.cards.firstIndex(of: card) else {
            return false
        }
        return self.table().canMove(from, index, to: to)
    }
    
    // Whether destinationStack takes card from a stack of sourceType on top (see Table.accepts)
    func destinationAccepts(_ card: Card, from sourceType: cardStackType, to destinationStack: CardStack, onTopOfCard: Card?) -> Bool {
        guard let to = self.spot(of: destinationStack) else {
            return false
        }
        return self.table().accepts(self.playingCard(card), from: self.pile(sourceType), to: to)
    }
    
    @discardableResult
    func moveCardBetweenStacks(cardToMove: Card?, sourceStack: CardStack, destinationStack: CardStack) -> Bool {
        // Since this is a recursive function, we stop when the card we're trying to move doesn't exist.
        if (cardToMove != nil && sourceStack !== destinationStack){
            
            sourceStack.removeCard(toRemove: cardToMove!)
            destinationStack.addCard(toadd: cardToMove!)
            
            // Clean parent card reference from sourceStack
            sourceStack.cards.last?.cardParent = nil
            
            self.viewTagToStack[cardToMove!.view.tag] = destinationStack
            // Then the cards on top of it.  Adding each one to the destination links it to the card below, so the run can
            // be moved together again later.
            self.moveCardBetweenStacks(cardToMove: cardToMove!.cardParent, sourceStack: sourceStack, destinationStack: destinationStack)
            
            return true
        }
        return false
    }
}

extension ViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer is UIScreenEdgePanGestureRecognizer {
            return true
        }
        if gestureRecognizer === self.dealTap {
            return self.isOnDeal(touch.view)
        }
        return self.doubleTapCouldPutUp(touch.view)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if let swipe = gestureRecognizer as? UIScreenEdgePanGestureRecognizer {
            return self.edgeSwipeCanBegin(from: swipe.edges, at: swipe.location(in: self.view))
        }
        return true
    }
}

// A repeatable shuffle (SplitMix64), for screenshots
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        self.state &+= 0x9E3779B97F4A7C15
        var z = self.state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
