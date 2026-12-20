//
//  Suze_SolitaireTests.swift
//  Suze SolitaireTests
//

import CryptoKit
import StoreKitTest
import XCTest
import UIKit.UIGestureRecognizerSubclass
@testable import Suze_Solitaire

@MainActor
final class Suze_SolitaireTests: XCTestCase {

    var vc: ViewController!
    // A view controller only holds its navigation controller weakly, so the test keeps them alive
    var navigationControllers = [UINavigationController]()

    override class func setUp() {
        super.setUp()
        // The first accessibilityActivate() in a fresh process once returned false without running the view's activate
        // block, presumably while UIKit's accessibility support loaded; make that first call here, before any test
        MainActor.assumeIsolated {
            _ = UIView().accessibilityActivate()
        }
    }

    override func setUp() async throws {
        // Keep tests away from the real saved game
        ViewController.savedGameURL = FileManager.default.temporaryDirectory.appendingPathComponent("SavedGame-\(UUID().uuidString).json")
        Card.customBackImageURL     = FileManager.default.temporaryDirectory.appendingPathComponent("CardBack-\(UUID().uuidString).png")
        Card.customBackImage        = nil
        // Most tests exercise the banner, which a fresh install has turned off (see testHintsAreOffOnAFreshInstall)
        UserDefaults.standard.set(true, forKey: ViewController.showsNoMovesKey)
        UserDefaults.standard.removeObject(forKey: ViewController.highlightsDropsKey)
        UserDefaults.standard.removeObject(forKey: ViewController.dealingKey)
        UserDefaults.standard.removeObject(forKey: ViewController.variantKey)
        UserDefaults.standard.removeObject(forKey: ViewController.spiderSuitsKey)
        UserDefaults.standard.removeObject(forKey: ViewController.klondikeDrawKey)
        UserDefaults.standard.removeObject(forKey: ViewController.klondikeDrawKey)
        self.usedStacks.removeAll()
        CardStack.isDark = false
        vc = try self.makeViewController()
        vc.score  = -45
        vc.wins   = 0
        vc.losses = 0
        vc.initTable()
    }

    override func tearDown() async throws {
        for variant in Variant.allCases {
            try? FileManager.default.removeItem(at: ViewController.savedGameURL(for: variant))
        }
        UserDefaults.standard.removeObject(forKey: ViewController.variantKey)
        UserDefaults.standard.removeObject(forKey: ViewController.spiderSuitsKey)
        UserDefaults.standard.removeObject(forKey: ViewController.klondikeDrawKey)
        try? FileManager.default.removeItem(at: Card.customBackImageURL)
        Card.customBackImage = nil
        CardStack.isDark     = false
        Card.faces           = .standard
        UserDefaults.standard.removeObject(forKey: CardFaces.pickedKey)
        UserDefaults.standard.removeObject(forKey: ViewController.showsNoMovesKey)
        UserDefaults.standard.removeObject(forKey: ViewController.highlightsDropsKey)
        UserDefaults.standard.removeObject(forKey: ViewController.dealingKey)
        vc = nil
        navigationControllers = []
    }

    func makeViewController() throws -> ViewController {
        let storyboard = UIStoryboard(name: "MainStoryboard", bundle: Bundle(for: ViewController.self))
        let nav = try XCTUnwrap(storyboard.instantiateInitialViewController() as? UINavigationController)
        self.navigationControllers.append(nav)
        let vc  = try XCTUnwrap(nav.topViewController as? ViewController)
        vc.loadViewIfNeeded()
        return vc
    }

    func tags(_ stack: CardStack?) -> [Int] {
        return stack!.cards.map { $0.view.tag }
    }

    func allStacks(_ vc: ViewController) -> [CardStack?] {
        return [vc.fub, vc.deck, vc.deal] + vc.suitStacks + vc.cardStacks
    }

    func testNewTableUsesEveryCardOnce() {
        XCTAssertEqual(vc.fub!.cards.count, 13)
        XCTAssertEqual(vc.deck!.cards.count, 34)
        XCTAssertEqual(vc.deal!.cards.count, 0)
        XCTAssertEqual(vc.suitStacks.map { $0!.cards.count }, [1, 0, 0, 0])
        XCTAssertEqual(vc.cardStacks.map { $0!.cards.count }, [1, 1, 1, 1])
        XCTAssertEqual(allStacks(vc).flatMap(tags).sorted(), Array(0..<52))
        XCTAssertEqual(vc.suitStackStarter, vc.suitStacks[0]!.cards[0].rank)
    }

    func testTableFitsOnScreen() {
        for width in [320.0, 375.0, 390.0, 430.0] {
            vc.view.frame = CGRect(x: 0, y: 0, width: width, height: 844)
            vc.redrawTable()
            for stack in allStacks(vc) {
                XCTAssertGreaterThanOrEqual(stack!.view.frame.minX, 0)
                // Leave a visible margin so the rightmost column's border isn't cut off by the screen edge
                XCTAssertLessThanOrEqual(stack!.view.frame.maxX, CGFloat(width) - 5, "\(stack!.stackType) runs off a \(width)pt screen")
            }
        }
    }

    func testOnlyTopCardOfBlindAndDealShowsItsFace() {
        for _ in 0..<3 {
            vc.deal!.addCard(toadd: vc.deck!.getTopCard()!)
        }
        for stack in [vc.fub!, vc.deal!] {
            XCTAssertTrue(stack.cards.last!.view.image === stack.cards.last!.faceImage)
            XCTAssertTrue(stack.cards.dropLast().allSatisfy { $0.view.image === Card.blankFaceImage }, "\(stack.stackType)")

            // Taking the top card reveals the one underneath
            let top = stack.getTopCard()!
            XCTAssertTrue(stack.cards.last!.view.image === stack.cards.last!.faceImage)
            XCTAssertTrue(top.view.image === top.faceImage)
        }
    }

    func testTappingTheDealSpreadsItOutUntilTheNextTouch() {
        for _ in 0..<12 {
            vc.deal!.addCard(toadd: vc.deck!.getTopCard()!)
        }
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        vc.redrawTable()
        let deal = vc.deal!
        let frames = { deal.cards.map { self.vc.view.convert($0.view.frame, from: deal.view) } }
        let closed = frames()

        vc.spreadDeal()
        XCTAssertTrue(deal.expanded)
        XCTAssertTrue(deal.cards.allSatisfy { $0.view.image === $0.faceImage })
        // Each card's corner shows below the one before it, and they all stay on the table
        let spread = frames()
        let height = spread[0].height
        for (under, over) in zip(spread, spread.dropFirst()) where under.minX == over.minX {
            XCTAssertGreaterThanOrEqual(over.minY - under.minY, height * 0.25)
        }
        XCTAssertTrue(spread.allSatisfy { vc.view.bounds.contains($0) && $0.maxY < vc.menuButton.frame.minY })

        // The next touch, even on the empty table, only puts it back
        let touch = UITouch()
        vc.closeDeal(for: touch)
        vc.touchesBegan([touch], with: nil)
        vc.touchesEnded([touch], with: nil)
        XCTAssertFalse(deal.expanded)
        XCTAssertEqual(deal.cards.count, 12)
        XCTAssertEqual(frames(), closed)
        XCTAssertTrue(deal.cards.dropLast().allSatisfy { $0.view.image === Card.blankFaceImage })
    }

    func testOnlyATapSpreadsOutTheDeal() {
        for _ in 0..<12 {
            vc.deal!.addCard(toadd: vc.deck!.getTopCard()!)
        }
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        vc.redrawTable()
        let top = vc.deal!.cards.last!.view
        let start = vc.view.convert(CGPoint(x: top.bounds.midX, y: top.bounds.midY), from: top)
        // A quick touch that stays put is a tap
        vc.beginTouch(at: start, on: top)
        XCTAssertTrue(vc.touchWasTap(endingAt: CGPoint(x: start.x + 3, y: start.y)))
        // Pulling the card away, even if it's let go back where it started, isn't
        let touch = UITouch()
        vc.activeTouch = touch
        vc.beginTouch(at: start, on: top)
        vc.touchesMoved([touch], with: nil)
        XCTAssertTrue(vc.touchStrayed)
        XCTAssertFalse(vc.touchWasTap(endingAt: start))
        vc.activeCard?.cancelMove()
        vc.activeTouch = nil
        // Nor is holding it
        vc.beginTouch(at: start, on: top)
        vc.touchStartDate = Date(timeIntervalSinceNow: -0.8)
        XCTAssertFalse(vc.touchWasTap(endingAt: start))
    }

    func testDealtCardsPassOverTheDeckFaceUp() {
        vc.view.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        vc.redrawTable()
        vc.tapDeck()
        vc.finishTurn()
        // The deck settling into its thinner layers stays under the cards just dealt off it
        let subviews = vc.view.subviews
        XCTAssertGreaterThan(subviews.firstIndex(of: vc.deal!.view)!, subviews.firstIndex(of: vc.deck!.view)!)
        // Each just slides there, showing its face from the start, unless Reduce Motion is on
        if !UIAccessibility.isReduceMotionEnabled {
            XCTAssertTrue(vc.deal!.cards.allSatisfy { $0.view.layer.animation(forKey: "position") != nil })
        }
        XCTAssertTrue(vc.deal!.cards.allSatisfy { $0.view.layer.animation(forKey: "turn") == nil })
        XCTAssertTrue(vc.deal!.cards.last!.view.image === vc.deal!.cards.last!.faceImage)
        XCTAssertTrue(vc.deal!.cards.dropLast().allSatisfy { $0.view.image === Card.blankFaceImage })
    }

    func testTheDeckLooksAsThickAsItIs() {
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let deck = vc.deck!
        var depths = [CGFloat]()
        while !deck.cards.isEmpty {
            vc.redrawTable()
            // The top card sits at the top, the bottom one furthest down, and the stack takes them all in
            XCTAssertEqual(deck.cards.last!.view.frame.origin, .zero)
            XCTAssertEqual(deck.view.bounds.height, deck.cards[0].view.frame.maxY, accuracy: 0.001)
            XCTAssertEqual(deck.view.bounds.width, deck.cards[0].view.frame.maxX, accuracy: 0.001)
            depths.append(deck.cards[0].view.frame.minY)
            // Its bottom card sits on its spot's outline
            XCTAssertEqual(deck.view.convert(deck.cards[0].view.frame, to: vc.view), deck.view.convert(deck.outline.frame, to: vc.view))
            // Only the top card's back shows; under it are the cards' bare paper edges, the ones between the top and
            // bottom cards outlined faintly
            XCTAssertTrue(deck.cards.last!.view.image === Card.backImage)
            XCTAssertTrue(deck.cards.dropLast().allSatisfy { $0.view.image === Card.blankFaceImage })
            if deck.cards.count > 2 {
                XCTAssertEqual(deck.cards[1].view.layer.borderWidth, 1 / UIScreen.main.scale)
                XCTAssertEqual(deck.cards[0].view.layer.borderWidth, Card.outlineWidth)
                XCTAssertEqual(deck.cards.last!.view.layer.borderColor, Card.deckTopOutlineColor.cgColor)
                // The cards' edges show every other pixel down from the top card's, the bottom card's anywhere below
                let scale = UIScreen.main.scale
                let edges = Set(deck.cards.dropFirst().map { Int(($0.view.frame.minY * scale).rounded()) }).sorted()
                XCTAssertEqual(edges, Array(stride(from: 0, to: edges.count * 2, by: 2)))
            }
            vc.deal!.addCard(toadd: deck.getTopCard()!)
        }
        XCTAssertEqual(depths.last, 0, "A single card has no layers under it")
        // It gets thinner with every deal of three, to the screen's pixel, and its cards' edges show every other pixel
        let scale = UIScreen.main.scale
        XCTAssertTrue(depths.allSatisfy { abs(($0 * scale).rounded() - $0 * scale) < 0.001 })
        let dealt = stride(from: 0, to: depths.count, by: 3).map { depths[$0] }
        XCTAssertTrue(zip(dealt, dealt.dropFirst()).allSatisfy { $0 > $1 }, "\(dealt)")
        XCTAssertEqual(depths.first! * scale, 18, accuracy: 0.001, "a full deck is 18 pixels deep on a 3x screen")
        XCTAssertGreaterThan(depths.first!, depths[depths.count - 5], "34 cards look thicker than 4")
        XCTAssertGreaterThan(depths.first!, depths[depths.count - 9], "34 cards look thicker than 8")
        XCTAssertEqual(depths, depths.sorted(by: >))
    }

    func testTheFullDeckKeepsClearOfTheStacksBesideIt() {
        // Phones and iPads, upright and on their side
        for size in [CGSize(width: 402, height: 874), CGSize(width: 874, height: 402), CGSize(width: 1032, height: 1376),
                     CGSize(width: 1376, height: 1032)] {
            vc.view.frame = CGRect(origin: .zero, size: size)
            vc.redrawTable()
            let deck = vc.deck!.view.frame
            for stack in [vc.fub, vc.deal] + vc.cardStacks {
                let frame = stack!.cards.isEmpty ? stack!.view.frame : stack!.view.convert(stack!.cards[0].view.frame, to: stack!.view.superview)
                XCTAssertFalse(deck.intersects(frame), "The deck runs into the \(stack!.stackType) at \(size)")
            }
        }
    }

    func testEmptyStacksKeepCardSizedOutlines() {
        // Empty a lower stack and the deal, then lay out the table as happens after every move
        let stack = vc.cardStacks[0]!
        vc.fub!.addCard(toadd: stack.getTopCard()!)
        XCTAssertTrue(stack.cards.isEmpty)
        XCTAssertTrue(vc.deal!.cards.isEmpty)
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        vc.redrawTable()

        let cardSize = vc.cardStacks[1]!.cards[0].view.frame.size
        XCTAssertEqual(stack.view.frame.size, cardSize)
        XCTAssertEqual(vc.deal!.view.frame.size, cardSize)
        XCTAssertEqual(stack.outline.frame.size, cardSize)
    }

    func testOutlineStaysUnderCardsMovedOffIt() throws {
        vc.redrawTable()
        for stack in allStacks(vc) {
            let outline = stack!.outline
            XCTAssertNotNil(stack!.outlineStroke.path, "drawn around the spot")
            XCTAssertTrue(outline.superlayer === stack!.view.layer)
            XCTAssertEqual(stack!.view.layer.sublayers?.first, outline, "under the cards")
            XCTAssertEqual(outline.frame.size, vc.cardStacks[0]!.cards[0].view.frame.size)
            XCTAssertEqual(stack!.view.layer.borderWidth, 0, "the stack itself isn't outlined, or tall stacks would show a long box")
        }
    }

    // iPad Split View, Slide Over and Stage Manager windows can be any size; small ones get the iPhone layout
    func testWindowSizeChoosesLayout() {
        for (width, height) in [(320.0, 900.0), (375.0, 1000.0), (507.0, 800.0)] {
            vc.view.frame = CGRect(x: 0, y: 0, width: width, height: height)
            vc.redrawTable()
            // Between New Game's left edge and Undo's right, 16 points in
            XCTAssertEqual(vc.cardStacks[0]!.cards[0].view.frame.width, CGFloat(Int((width - 32) / 7)), "\(width)x\(height)")
        }
        // The bigger table, 24 points in
        vc.view.frame = CGRect(x: 0, y: 0, width: 820, height: 1180)
        vc.redrawTable()
        XCTAssertEqual(vc.cardStacks[0]!.cards[0].view.frame.width, CGFloat(Int((820 - 48) / 7.6)))
    }

    func testLandscapeTableFitsOnScreen() {
        for (width, height) in [(844.0, 390.0), (932.0, 430.0), (667.0, 375.0)] {
            vc.view.frame = CGRect(x: 0, y: 0, width: width, height: height)
            vc.redrawTable()
            for stack in allStacks(vc) {
                XCTAssertGreaterThanOrEqual(stack!.view.frame.minX, 0)
                XCTAssertLessThanOrEqual(stack!.view.frame.maxX, CGFloat(width), "\(stack!.stackType) runs off a \(width)pt screen")
                XCTAssertLessThanOrEqual(stack!.view.frame.maxY, vc.view.bounds.height, "\(stack!.stackType) runs off a \(height)pt screen")
            }
        }
    }

    func testTheTableFollowsAnySizeChange() throws {
        // Like iPhone Duo unfolding mid-game: the roomy layout and big-card art, with no rotation involved
        vc.view.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        vc.view.layoutIfNeeded()
        let top = try XCTUnwrap(vc.fub!.cards.last)
        let under = vc.fub!.cards[0]
        XCTAssertEqual(Card.faces, .standard)
        let smallFace = try XCTUnwrap(top.view.image)
        XCTAssertTrue(smallFace === top.faceImage)
        let compactWidth = top.view.frame.width

        vc.view.frame = CGRect(x: 0, y: 0, width: 820, height: 760)
        vc.view.layoutIfNeeded()
        XCTAssertTrue(vc.roomyTable)
        XCTAssertEqual(Card.faces, .standard, "the same faces on a table of any size")
        XCTAssertTrue(top.view.image === top.faceImage)
        XCTAssertTrue(under.view.image === Card.blankFaceImage, "covered cards stay blank")
        XCTAssertTrue(vc.deck!.cards.last!.view.image === vc.deck!.cards.last!.backImage, "face-down cards stay face down")
        XCTAssertGreaterThan(top.view.frame.width, compactWidth)
        for stack in allStacks(vc) {
            XCTAssertLessThanOrEqual(stack!.view.frame.maxX, 820)
            XCTAssertLessThanOrEqual(stack!.view.frame.maxY, 760)
        }

        // and back when it folds
        vc.view.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        vc.view.layoutIfNeeded()
        XCTAssertEqual(Card.faces, .standard)
        XCTAssertTrue(top.view.image === smallFace)
        XCTAssertEqual(top.view.frame.width, compactWidth, accuracy: 0.5)
    }

    func testButtonsKeepToTheCorners() throws {
        vc.score  = -725
        vc.wins   = 3
        vc.losses = 17
        for (width, height) in [(402.0, 874.0), (874.0, 402.0), (1032.0, 1376.0), (1376.0, 1032.0), (667.0, 375.0)] {
            vc.view.frame = CGRect(x: 0, y: 0, width: width, height: height)
            vc.redrawTable()
            let newGame = vc.newGameButton.frame, undo = vc.undoButton.frame, menu = vc.menuButton.frame
            let size = vc.roomyTable ? 56.0 : 44.0
            let at = "\(width)x\(height)"
            for button in [newGame, undo, menu] {
                XCTAssertEqual(button.size, CGSize(width: size, height: size), at)
            }
            XCTAssertLessThan(newGame.midX, width / 4, at)
            XCTAssertEqual(newGame.minY, undo.minY, at)
            XCTAssertGreaterThan(undo.midX, width * 3 / 4, at)
            XCTAssertEqual(menu.midX, undo.midX, at)
            XCTAssertGreaterThan(menu.minY, height * 3 / 4, at)
            XCTAssertEqual(vc.newGameButton.accessibilityLabel, "New Game")
            XCTAssertEqual(vc.undoButton.accessibilityLabel, "Undo")
            XCTAssertNotNil(vc.menuButton.menu, "the ... button has the menu")
            XCTAssertTrue(vc.toolbar.isHidden)
            XCTAssertNil(vc.navigationItem.leftBarButtonItem, "the table has its own New Game")

            // The score along the bottom, level with the "..." button and short of it
            vc.view.layoutIfNeeded()
            let chalk = vc.chalkLine.frame
            XCTAssertEqual(chalk.midY, menu.midY, accuracy: 0.5, at)
            XCTAssertLessThan(chalk.maxX, menu.minX, at)
            XCTAssertEqual(vc.chalkLine.text, "$-725   Wins: 3   Losses: 17")

            for stack in allStacks(vc) {
                let frame = stack!.view.frame
                for button in [newGame, undo, menu, chalk] {
                    XCTAssertFalse(frame.intersects(button), "\(stack!.stackType) is under a button or the score at \(at)")
                }
            }
        }
    }

    func testTheNavigationBarLetsTouchesThroughToTheTable() throws {
        let nav = try XCTUnwrap(vc.navigationController?.navigationBar as? TableNavigationBar)
        nav.frame = CGRect(x: 0, y: 0, width: 874, height: 54)
        let backdrop = UIView(frame: nav.bounds)
        let button   = UIButton(frame: CGRect(x: 20, y: 5, width: 44, height: 44))
        nav.addSubview(backdrop)
        nav.addSubview(button)
        XCTAssertNil(nav.hitTest(CGPoint(x: 437, y: 27), with: nil), "between the buttons is the table's")
        XCTAssertTrue(nav.hitTest(CGPoint(x: 40, y: 27), with: nil) === button)
    }

    func testBannersSitAboveOrBesideTheScore() throws {
        setUpBoard(lower: deadLowerStacks(), deck: [take(4, .Hearts)])
        vc.updateNoMovesBanner()
        let banner = try XCTUnwrap(vc.noMovesBanner)

        // In landscape on the bottom row, beside the "..." button
        vc.view.frame = CGRect(x: 0, y: 0, width: 874, height: 402)
        vc.redrawTable()
        vc.view.layoutIfNeeded()
        XCTAssertEqual(banner.frame.midY, vc.menuButton.frame.midY, accuracy: 0.5)
        XCTAssertEqual(banner.frame.maxX, vc.menuButton.frame.minX - ViewController.bannerSpacing, accuracy: 0.5)
        XCTAssertGreaterThan(banner.frame.minX, vc.chalkLine.frame.maxX)

        // In portrait just above them
        vc.view.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        vc.redrawTable()
        vc.view.layoutIfNeeded()
        XCTAssertEqual(banner.frame.maxY, vc.menuButton.frame.minY - ViewController.bannerSpacing, accuracy: 0.5)
        XCTAssertLessThan(banner.frame.height, 60, "on one line")
        XCTAssertEqual(vc.view.subviews.last, banner, "banners stay above the cards")
    }

    func testScoreIsChalkedOnTheFelt() throws {
        vc.score  = -45
        vc.wins   = 2
        vc.losses = 1
        XCTAssertEqual(vc.chalkLine.text, "$-45   Wins: 2   Losses: 1")
        XCTAssertEqual(vc.chalkLine.accessibilityLabel, "$-45, Wins: 2, Losses: 1")
        XCTAssertEqual(vc.chalkLine.font.fontName, "Futura-Medium")
        let red = try XCTUnwrap(vc.chalkLine.attributedText?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor)
        let white = try XCTUnwrap(vc.chalkLine.attributedText?.attribute(.foregroundColor, at: 8, effectiveRange: nil) as? UIColor)
        XCTAssertNotEqual(red, white, "a score below zero is in red")
        XCTAssertTrue(vc.view.subviews.first === vc.chalkLine, "painted on the table, under the cards")
        XCTAssertEqual([vc.bucksBarButtonItem, vc.winsBarButtonItem, vc.lossesBarButtonItem].map { $0!.isHidden }, [true, true, true])
        // New Game is a plus, still named for VoiceOver, on the table and in iPhone Duo's strip
        let newGame = try XCTUnwrap(vc.newGameBarButtonItem)
        XCTAssertNil(newGame.title)
        XCTAssertEqual(newGame.accessibilityLabel, "New Game")
    }

    func testScoreFollowsTheTextSize() throws {
        func size(_ category: UIContentSizeCategory) throws -> CGFloat {
            vc.traitOverrides.preferredContentSizeCategory = category
            vc.updateChalk()
            let font = try XCTUnwrap(vc.chalkLine.attributedText?.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
            return font.pointSize
        }
        let standard = try size(.large)
        XCTAssertEqual(standard, vc.roomyTable ? 24 : 17)
        XCTAssertGreaterThan(try size(.extraExtraLarge), standard)
        XCTAssertLessThan(try size(.extraSmall), standard)
        XCTAssertEqual(try size(.accessibilityExtraExtraExtraLarge), standard * 2, "no more than twice as big")
    }

    func testHowToPlayIsInTheMenu() throws {
        let menu = try XCTUnwrap(vc.menuButton.menu)
        let inline = try XCTUnwrap(menu.children.first as? UIMenu)
        XCTAssertEqual(inline.children.map { $0.title }, ["Hint", "How to Play", "Stats"])
    }

    func testDarkModeDimsTheOutlinesButNotTheCards() throws {
        vc.redrawTable()
        let top   = try XCTUnwrap(vc.fub!.cards.last)
        let under = vc.fub!.cards[0]
        vc.overrideUserInterfaceStyle = .dark
        vc.applyAppearance()
        XCTAssertTrue(top.view.image === top.faceImage)
        XCTAssertTrue(under.view.image === Card.blankFaceImage)
        XCTAssertTrue(vc.cardStacks[0]!.outline.backgroundColor === CardStack.darkOutline)

        vc.overrideUserInterfaceStyle = .light
        vc.applyAppearance()
        XCTAssertTrue(vc.cardStacks[0]!.outline.backgroundColor === CardStack.lightOutline)
    }

    func testUpperStacksClearLowerStacks() {
        // An upper stack with two or more cards shows the one under its top card peeking out below it
        for stack in vc.suitStacks {
            stack!.addCard(toadd: vc.deck!.getTopCard()!)
            stack!.addCard(toadd: vc.deck!.getTopCard()!)
        }
        for (width, height) in [(390.0, 844.0), (844.0, 390.0), (932.0, 430.0), (874.0, 402.0), (667.0, 375.0)] {
            vc.view.frame = CGRect(x: 0, y: 0, width: width, height: height)
            vc.redrawTable()
            for i in 0..<4 {
                XCTAssertLessThanOrEqual(vc.suitStacks[i]!.view.frame.maxY, vc.cardStacks[i]!.view.frame.minY,
                                         "upper stack \(i + 1) overlaps the lower one at \(width)x\(height)")
            }
        }
    }

    func testLongStacksSqueezeAboveToolbar() {
        // Pile most of the deck onto one lower stack
        let stack = vc.cardStacks[0]!
        for _ in 0..<20 {
            stack.addCard(toadd: vc.deck!.getTopCard()!)
        }
        for (width, height) in [(390.0, 844.0), (844.0, 390.0)] {
            vc.view.frame = CGRect(x: 0, y: 0, width: width, height: height)
            vc.redrawTable()
            // Above the banners over the score in portrait, or above the score in landscape, where banners go beside it
            let bottom = width > height ? vc.menuButton.frame.minY : vc.menuButton.frame.minY - ViewController.bannerSpacing - ViewController.bannerHeight
            XCTAssertLessThanOrEqual(stack.view.frame.maxY, bottom, "\(width)x\(height)")
            XCTAssertLessThan(stack.cardSliceHeight, stack.baseSliceHeight)
            // Every card should still show a sliver
            XCTAssertGreaterThanOrEqual(stack.cardSliceHeight, 2)
        }
    }

    func testSaveAndRestoreRoundTrip() throws {
        vc.score  = 120
        vc.wins   = 3
        vc.losses = 2
        vc.autoMoves = true
        // Deal three cards so every stack type has something in it
        for _ in 0..<3 {
            vc.deal!.addCard(toadd: vc.deck!.getTopCard()!)
        }
        let expected = allStacks(vc).map(tags)

        vc.saveGame()
        let saved = try XCTUnwrap(vc.loadSavedGame())
        XCTAssertEqual(saved.score, 120)
        XCTAssertEqual(saved.wins, 3)
        XCTAssertEqual(saved.losses, 2)
        XCTAssertTrue(saved.autocomplete)

        let restored = try self.makeViewController()
        XCTAssertTrue(restored.restoreBoard(try XCTUnwrap(saved.board), suitStackStarter: saved.suitStackStarter))
        XCTAssertEqual(allStacks(restored).map(tags), expected)
        XCTAssertEqual(restored.suitStackStarter, vc.suitStackStarter)

        for stack in allStacks(restored) {
            for (i, card) in stack!.cards.enumerated() {
                XCTAssertTrue(restored.viewTagToStack[card.view.tag]! === stack)
                XCTAssertTrue(card.view.superview === stack!.view)
                // Cards in the deck are unlinked; elsewhere each card's parent is the one on top of it
                if stack!.stackType == .deck || i == stack!.cards.count - 1 {
                    XCTAssertNil(card.cardParent)
                }
                else {
                    XCTAssertTrue(card.cardParent === stack!.cards[i + 1])
                }
            }
        }
    }

    func testWonGameSavesStatsButNotBoard() throws {
        vc.wins    = 5
        vc.justWon = true
        vc.saveGame()
        let saved = try XCTUnwrap(vc.loadSavedGame())
        XCTAssertEqual(saved.wins, 5)
        XCTAssertNil(saved.board)
    }

    func testButtonActionsExist() {
        // A storyboard action whose selector doesn't match an @IBAction crashes when the button is tapped
        let items = [vc.newGameBarButtonItem!, vc.undoBarButtonItem!] + (vc.toolbar.items ?? [])
        for item in items {
            guard let action = item.action else { continue }
            let target = (item.target as? NSObject) ?? vc!
            XCTAssertTrue(target.responds(to: action), "\(item.title ?? "untitled") button sends \(action), which \(type(of: target)) doesn't implement")
        }
    }

    func testMenuShowsAutoMovesState() throws {
        func autoState() throws -> UIMenuElement.State {
            let menu = try XCTUnwrap(vc.menuButton.menu)
            return try XCTUnwrap(menu.children.compactMap { $0 as? UIAction }.first { $0.title == "Auto Moves" }).state
        }
        XCTAssertEqual(try autoState(), .off)
        vc.autoMoves = true
        XCTAssertEqual(try autoState(), .on)
    }

    func testDraggingFromTheBlindShowsTheCardUnderneath() throws {
        let fub   = try XCTUnwrap(vc.fub)
        let top   = try XCTUnwrap(fub.cards.last)
        let under = fub.cards[fub.cards.count - 2]
        XCTAssertTrue(under.view.image === Card.blankFaceImage)
        fub.updateFaces(lifting: top)
        XCTAssertTrue(under.view.image === under.faceImage)
        XCTAssertTrue(top.view.image === top.faceImage)
        XCTAssertTrue(fub.cards[0].view.image === Card.blankFaceImage)
        // Dropped back where it was
        fub.updateFaces()
        XCTAssertTrue(under.view.image === Card.blankFaceImage)
        // Dragging a card that isn't on top reveals nothing
        fub.updateFaces(lifting: under)
        XCTAssertTrue(under.view.image === Card.blankFaceImage)
    }

    func testInterruptedDragPutsCardsBack() throws {
        vc.redrawTable()
        let fub   = try XCTUnwrap(vc.fub)
        let top   = try XCTUnwrap(fub.cards.last)
        let under = fub.cards[fub.cards.count - 2]
        let start = top.view.frame.origin
        // Mid-drag, as touchesBegan and touchesMoved leave it
        let touch = UITouch()
        vc.activeTouch           = touch
        vc.activeCard            = top
        vc.activeCardSourceStack = fub
        top.savePos()
        top.setPos(point: CGPoint(x: start.x + 120, y: start.y + 200))
        fub.updateFaces(lifting: top)

        vc.touchesCancelled([touch], with: nil)
        XCTAssertEqual(top.view.frame.origin, start)
        XCTAssertTrue(under.view.image === Card.blankFaceImage)
        XCTAssertNil(vc.activeCard)
        XCTAssertNil(vc.activeTouch)
        XCTAssertEqual(fub.cards.last, top)
    }

    func testCloselyStackedCardsDontPileUpShadows() throws {
        vc.redrawTable()
        func shadowed(_ stack: CardStack?) -> [Int] {
            return stack!.cards.indices.filter { stack!.cards[$0].view.layer.shadowOpacity > 0 }
        }
        // The blind's 13 cards fan less than a card's height, so its bottom and top cards outline it
        XCTAssertEqual(shadowed(vc.fub), [0, 12])
        // The deck's top card, and its bottom one around the layers under it
        XCTAssertEqual(shadowed(vc.deck), [0, vc.deck!.cards.count - 1])
        // Lower stacks fan wide enough that every card keeps its shadow
        for stack in vc.cardStacks {
            XCTAssertEqual(shadowed(stack), Array(stack!.cards.indices))
        }
    }

    func testResetStatsClearsWinsAndLosses() throws {
        let menu  = try XCTUnwrap(vc.menuButton.menu)
        let items = menu.children.flatMap { ($0 as? UIMenu)?.children ?? [$0] }.compactMap { $0 as? UIAction }
        XCTAssertNotNil(items.first { $0.title == "Stats" }, "Stats is in the menu")
        XCTAssertNil(items.first { $0.title.hasPrefix("Reset") }, "resetting moved to the Stats page")

        vc.wins   = 3
        vc.losses = 7
        vc.score  = 120
        vc.startNewGameWithSender(sender: self)
        XCTAssertNotNil(vc.gameBeforeNewGame)
        XCTAssertEqual(vc.stats.games, 1)
        vc.resetStats()
        XCTAssertEqual(vc.wins, 0)
        XCTAssertEqual(vc.losses, 0)
        XCTAssertEqual(vc.stats, GameStats())
        XCTAssertEqual(vc.score, 75, "money is kept")
        // The New Game undo can't bring the old counts back
        XCTAssertNil(vc.gameBeforeNewGame)
        XCTAssertFalse(vc.undoBarButtonItem.isEnabled)
        // and the reset survives a relaunch
        let saved = try XCTUnwrap(vc.loadSavedGame())
        XCTAssertEqual([saved.wins, saved.losses], [0, 0])
    }

    func testBuildDateFromTestFlightBuildNumber() throws {
        let date  = try XCTUnwrap(ViewController.buildDate(buildNumber: "20261019.2212"))
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        XCTAssertEqual([parts.year, parts.month, parts.day, parts.hour, parts.minute], [2026, 10, 19, 22, 12])
        // Builds not numbered by date still get a date
        XCTAssertNotNil(ViewController.buildDate(buildNumber: "1"))
    }

    func testCardBackImageIsCardShaped() throws {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 400)).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1000, height: 400))
        }
        let back = Card.cardBackImage(from: photo)
        XCTAssertEqual(back.size.width, 500)
        XCTAssertEqual(back.size.height, (500 * Card.aspectRatio).rounded(), accuracy: 1)
        func alpha(_ image: UIImage, _ x: Int, _ y: Int) throws -> UInt8 {
            let pixels = try XCTUnwrap(image.cgImage?.dataProvider?.data as Data?)
            let row    = try XCTUnwrap(image.cgImage?.bytesPerRow)
            return pixels[y * row + x * 4 + 3]
        }
        XCTAssertEqual(try alpha(back, 0, 0), 255, "the photo is kept whole")
        // and shown with the faces' corners cut off
        Card.customBackImage = back
        XCTAssertEqual(try alpha(Card.backImage, 0, 0), 0, "corners should be cut off")
        XCTAssertEqual(try alpha(Card.backImage, 250, 360), 255)
    }

    func testCustomCardBackAppliesToDeckAndPersists() {
        let standard = Card.backImage
        let back = Card.cardBackImage(from: UIImage(systemName: "star")!)
        vc.setCardBack(back)
        let shown = Card.backImage
        XCTAssertFalse(shown === standard)
        // On the deck's top card; the rest show only their paper edges
        XCTAssertTrue(vc.deck!.cards.last!.view.image === shown)
        XCTAssertTrue(vc.deck!.cards.dropLast().allSatisfy { $0.view.image === Card.blankFaceImage })
        XCTAssertTrue(FileManager.default.fileExists(atPath: Card.customBackImageURL.path))
        // Face-up cards keep their faces
        XCTAssertFalse(vc.fub!.cards.contains { $0.view.image === shown })

        vc.setCardBack(nil)
        XCTAssertFalse(vc.deck!.cards.contains { $0.view.image === shown })
        XCTAssertFalse(FileManager.default.fileExists(atPath: Card.customBackImageURL.path))
    }

    // MARK: Undoing New Game

    func testNewGameCanBeUndone() {
        vc.score  = 100
        vc.losses = 2
        vc.autoMoves = true
        for _ in 0..<3 {
            vc.deal!.addCard(toadd: vc.deck!.getTopCard()!)
        }
        let board = allStacks(vc).map(tags)

        vc.startNewGameWithSender(sender: vc)
        XCTAssertTrue(vc.undoBarButtonItem.isEnabled, "the Undo button brings the old game back")
        XCTAssertEqual(vc.score, 55)
        XCTAssertEqual(vc.losses, 3)
        XCTAssertTrue(vc.deal!.cards.isEmpty)

        vc.undoMove(vc.undoBarButtonItem)
        XCTAssertNil(vc.gameBeforeNewGame)
        XCTAssertFalse(vc.undoBarButtonItem.isEnabled)
        XCTAssertEqual(allStacks(vc).map(tags), board)
        XCTAssertEqual(vc.score, 100)
        XCTAssertEqual(vc.losses, 2)
        XCTAssertTrue(vc.autoMoves)
        // The restored table is fully wired up for play
        XCTAssertTrue(allStacks(vc).allSatisfy { stack in stack!.cards.allSatisfy { vc.viewTagToStack[$0.view.tag]! === stack } })
        XCTAssertTrue(allStacks(vc).allSatisfy { $0!.view.superview === vc.view })
    }

    func testNewGameFloatsItsCostOffTheScore() throws {
        vc.startNewGameWithSender(sender: vc)
        let float = vc.view.subviews.compactMap { $0 as? UILabel }.first { $0.text == "-$45" }
        XCTAssertNotNil(float)
        XCTAssertEqual(try XCTUnwrap(float).frame.minX, vc.chalkLine.frame.minX, accuracy: 0.01)
    }

    func testNoUndoAfterAWin() {
        vc.justWon = true
        vc.startNewGameWithSender(sender: vc)
        XCTAssertNil(vc.gameBeforeNewGame)
    }

    // Every card up on its suit stack, from the starter rank round to the one below it
    func restoreWonTable(_ vc: ViewController) {
        let suitStacks = (0..<4).map { suit in (6..<19).map { suit * 13 + $0 % 13 } }
        let board = ViewController.SavedGame.Board(fub: [], deck: [], deal: [], suitStacks: suitStacks, cardStacks: [[], [], [], []])
        XCTAssertTrue(vc.restoreBoard(board, suitStackStarter: 7))
    }

    func testWinningCelebratesUntilNewGame() throws {
        restoreWonTable(vc)
        vc.finishTurn()
        XCTAssertTrue(vc.justWon)
        XCTAssertEqual(vc.score, 205)
        XCTAssertEqual(vc.wins, 1)
        let victory = try XCTUnwrap(vc.victoryView)
        XCTAssertTrue(victory.superview === vc.view)
        // All 52 cards take part, in four rows of a suit each from Ace to King
        XCTAssertEqual(victory.cardViews.count, 52)
        XCTAssertTrue(allStacks(vc).allSatisfy { $0!.view.isHidden }, "the table's stacks are out of sight")
        XCTAssertGreaterThan(vc.view.subviews.firstIndex(of: vc.menuButton)!, vc.view.subviews.firstIndex(of: victory)!,
                             "the buttons stay usable over it")

        vc.startNewGameWithSender(sender: vc)
        XCTAssertNil(vc.victoryView)
        XCTAssertNil(victory.superview)
        XCTAssertFalse(vc.view.subviews.contains { $0 is VictoryView })
        XCTAssertEqual(vc.losses, 0, "a won game isn't a loss")
        XCTAssertTrue(allStacks(vc).allSatisfy { !$0!.view.isHidden })
    }

    func testSkippingTheCelebrationShowsNewGame() throws {
        restoreWonTable(vc)
        vc.finishTurn()
        let victory = try XCTUnwrap(vc.victoryView)
        XCTAssertFalse(victory.endingIsShowing)
        victory.skip()
        let shown = expectation(description: "New Game shows")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            XCTAssertTrue(victory.endingIsShowing)
            shown.fulfill()
        }
        wait(for: [shown], timeout: 3)
    }

    func testScoreCountsToItsNewValueOnceShowing() throws {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = vc.navigationController
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        XCTAssertNotNil(vc.view.window)
        vc.doInitTable = false
        vc.score = 0
        vc.scoreCounter.count(to: 0, animated: false)
        vc.score = 250
        XCTAssertEqual(vc.score, 250, "the score itself changes at once")
        XCTAssertEqual(vc.chalkLine.accessibilityLabel, "$250, Wins: 0, Losses: 0", "and VoiceOver reads it")
        XCTAssertTrue(vc.chalkLine.text!.hasPrefix("$0 "), "while the felt counts up to it")
        let counted = expectation(description: "counted")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            XCTAssertTrue(self.vc.chalkLine.text!.hasPrefix("$250 "))
            counted.fulfill()
        }
        wait(for: [counted], timeout: 3)
        window.isHidden = true
    }

    func testDebugUnlockFitsOnlyItsPhone() {
        let realKey = DebugAccess.publicKey
        defer { DebugAccess.publicKey = realKey }
        let key = P256.Signing.PrivateKey()
        DebugAccess.publicKey = key.publicKey
        let code = DebugAccess.deviceCode
        XCTAssertTrue(code.allSatisfy { "0123456789ABCDEFGHJKMNPQRSTVWXYZ".contains($0) })
        XCTAssertEqual(code.count, 8)
        // As scripts/debug-unlock.sh prints it: URL-safe base 64 without padding
        let signature = try! key.signature(for: DebugAccess.message(for: code)).derRepresentation.base64EncodedString()
        let unlock = signature.replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        XCTAssertTrue(DebugAccess.isValid(unlock, for: code))
        XCTAssertTrue(DebugAccess.isValid(" \(unlock)\n", for: code), "pasted with stray space")
        XCTAssertFalse(DebugAccess.isValid(unlock, for: "ABCD1234"), "another phone")
        XCTAssertFalse(DebugAccess.isValid("not an unlock", for: code))
        // The real key's own unlock, from scripts/debug-unlock.sh ABCD-1234
        DebugAccess.publicKey = realKey
        XCTAssertTrue(DebugAccess.isValid("MEQCIFaSCtB2u1mIEYzSOSQ-t87dpgtZa-FoM33DYDB1wB1rAiAXA0SlPH9qv_h1D7RXwc6dvrgH80eidlBvz07LT5lkzw", for: "ABCD1234"))
    }

    func testDebugMenuIsInBuildsFromXcode() throws {
        let menu = try XCTUnwrap(vc.menuButton.menu)
        let debug = try XCTUnwrap(menu.children.last as? UIMenu)
        XCTAssertEqual(debug.title, "Debug")
        XCTAssertEqual(debug.children.map { $0.title }, ["Almost Won", "Win Now"])
    }

    func testEveryCardHasEveryFace() {
        let cards = vc.viewTagToCard.values.compactMap { $0 }.sorted { $0.view.tag < $1.view.tag }
        XCTAssertEqual(cards.count, 52)
        for faces in CardFaces.allCases {
            for card in cards {
                XCTAssertNotNil(UIImage(named: "\(faces.rawValue)/\(card.assetName)"), "\(faces) \(card.assetName)")
            }
        }
        XCTAssertEqual(cards.map { $0.assetName }.prefix(2), ["ace_of_clubs", "2_of_clubs"])
        XCTAssertEqual(cards.last?.assetName, "king_of_spades")
    }

    func testTheCardsMenuHasArtworkAndBack() throws {
        let menu = try XCTUnwrap(vc.menuButton.menu)
        let cards = try XCTUnwrap(menu.children.compactMap { $0 as? UIMenu }.first { $0.title == "Cards" })
        XCTAssertEqual(cards.children.map { $0.title }, ["Artwork", "Back"])
        let artwork = try XCTUnwrap(cards.children.first as? UIMenu)
        let choices = artwork.children.compactMap { $0 as? UIMenu }.flatMap { $0.children }.compactMap { $0 as? UIAction }
        XCTAssertEqual(choices.map { $0.title }, ["Default"] + CardFaces.allCases.map { $0.title })
        XCTAssertEqual(choices.first?.state, .on, "Default is picked to begin with")
        XCTAssertTrue(choices.dropFirst().allSatisfy { $0.image != nil }, "each set shows its king")
    }

    func testTheCardsMenuSwitchesArtwork() throws {
        let top = try XCTUnwrap(vc.fub!.cards.last)
        XCTAssertEqual(Card.faces, .smallAbril)
        UserDefaults.standard.set(CardFaces.largeAbril.rawValue, forKey: CardFaces.pickedKey)
        vc.updateCardFaces()
        XCTAssertEqual(Card.faces, .largeAbril, "the player's pick wins over the table's size")
        XCTAssertTrue(top.view.image === top.faceImage)
        XCTAssertTrue(vc.fub!.cards[0].view.image === Card.blankFaceImage, "covered cards stay blank")
        // The Arial sets that were come back as their Abril Fatface twins
        UserDefaults.standard.set("LargeArial", forKey: CardFaces.pickedKey)
        XCTAssertEqual(CardFaces.picked, .largeAbril)
        UserDefaults.standard.set("SmallArial", forKey: CardFaces.pickedKey)
        XCTAssertEqual(CardFaces.picked, .smallAbril)
        // Default goes back to the game's own
        UserDefaults.standard.removeObject(forKey: CardFaces.pickedKey)
        vc.updateCardFaces()
        XCTAssertEqual(Card.faces, .standard)
    }

    func testEachSetOfFacesHasItsOwnCorners() throws {
        let top = try XCTUnwrap(vc.fub!.cards.last)
        let back = try XCTUnwrap(vc.deck!.cards.last)
        let smallBack = try XCTUnwrap(back.view.image)
        XCTAssertEqual(top.view.layer.cornerRadius, top.view.bounds.width * 10 / 167.0869141, accuracy: 0.01)

        // The large cards' corners are tighter, and the outline, backs and blank faces follow them
        UserDefaults.standard.set(CardFaces.largeAbril.rawValue, forKey: CardFaces.pickedKey)
        vc.redrawTable()
        XCTAssertEqual(top.view.layer.cornerRadius, top.view.bounds.width * 7.11 / 167.0869141, accuracy: 0.01)
        XCTAssertTrue(back.view.image === Card.backImage)
        XCTAssertFalse(back.view.image === smallBack)
        XCTAssertTrue(vc.fub!.cards[0].view.image === Card.blankFaceImage)
    }

    func testCafeRacersCoveredCardsShowBlankFacesLikeAnyOthers() throws {
        for _ in 0..<12 {
            vc.deal!.addCard(toadd: vc.deck!.getTopCard()!)
        }
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        vc.redrawTable()
        let slice = vc.deal!.cards[1].view.frame.minY - vc.deal!.cards[0].view.frame.minY
        UserDefaults.standard.set(CardFaces.racer.rawValue, forKey: CardFaces.pickedKey)
        defer {
            UserDefaults.standard.removeObject(forKey: CardFaces.pickedKey)
        }
        vc.redrawTable()
        for stack in [vc.fub!, vc.deal!] {
            XCTAssertTrue(stack.cards.dropLast().allSatisfy { $0.view.image === Card.blankFaceImage })
            XCTAssertTrue(stack.cards.last!.view.image === stack.cards.last!.faceImage)
        }
        XCTAssertEqual(vc.deal!.cards[1].view.frame.minY - vc.deal!.cards[0].view.frame.minY, slice)
    }

    func testTurningTheDealBackOverSlidesItIntoTheDeckFaceDown() throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled)
        while !vc.deck!.cards.isEmpty {
            vc.tapDeck()
        }
        let deal = vc.deal!.cards
        vc.tapDeck()
        XCTAssertEqual(vc.deck!.cards, deal.reversed())
        for card in vc.deck!.cards {
            XCTAssertNotNil(card.view.layer.animation(forKey: "position"))
            XCTAssertNil(card.view.layer.animation(forKey: "turn"))
        }
        XCTAssertTrue(vc.deck!.cards.last!.view.image === Card.backImage)
    }

    func testOurOwnDecksBringTheirOwnBacksAndPaper() throws {
        let back = try XCTUnwrap(vc.deck!.cards.last)
        let usualBack = Card.backImage
        UserDefaults.standard.set(CardFaces.racer.rawValue, forKey: CardFaces.pickedKey)
        vc.redrawTable()
        let racerBack = Card.backImage
        XCTAssertNotNil(UIImage(named: "RacerBack"))
        XCTAssertFalse(racerBack === usualBack)
        XCTAssertTrue(back.view.image === racerBack)
        XCTAssertEqual(middle(Card.blankFaceImage), [0xe2, 0xed, 0xf2, 0xff], "blank faces in the deck's cream")

        // A photo still wins over the deck's own back, and the deck's comes back without it
        vc.setCardBack(Card.cardBackImage(from: UIImage(systemName: "star")!))
        XCTAssertFalse(back.view.image === racerBack)
        vc.setCardBack(nil)
        XCTAssertTrue(back.view.image === Card.backImage)
        XCTAssertFalse(Card.backImage === usualBack)

        // The watercolor deck has its own back too, and its own paper
        UserDefaults.standard.set(CardFaces.watercolor.rawValue, forKey: CardFaces.pickedKey)
        vc.redrawTable()
        XCTAssertNotNil(UIImage(named: "WatercolorBack"))
        XCTAssertFalse(Card.backImage === usualBack)
        XCTAssertFalse(Card.backImage === racerBack)
        XCTAssertEqual(middle(Card.blankFaceImage), [0xdd, 0xee, 0xf5, 0xff])
        UserDefaults.standard.removeObject(forKey: CardFaces.pickedKey)
        vc.redrawTable()

        // The middle pixel's channels, smallest first, so the renderer's byte order doesn't matter
        func middle(_ image: UIImage) -> [UInt8] {
            guard let cg = image.cgImage, let pixels = cg.dataProvider?.data as Data? else {
                return []
            }
            let at = cg.height / 2 * cg.bytesPerRow + cg.width / 2 * 4
            return Array(pixels[at..<at + 4]).sorted()
        }
    }

    func testAlmostWonIsOneMoveFromWinning() {
        let losses = vc.losses
        vc.dealAlmostWon()
        XCTAssertEqual(vc.losses, losses, "not a loss")
        XCTAssertNotNil(vc.gameBeforeNewGame, "Undo brings back the game it replaced")
        XCTAssertEqual(vc.suitStacks.map { $0!.cards.count }.reduce(0, +), 36)
        vc.autoMoves = true
        vc.finishTurn()
        waitUntil { self.vc.justWon }
    }

    // MARK: Stats

    func testALostGameCountsItsMovesAndMoney() {
        vc.stats = GameStats()
        setUpBoard(lower: deadLowerStacks(), deal: [take(4, .Hearts)])
        vc.startGameStats()
        vc.gameSeconds = 90
        vc.performMove(card: vc.deal!.cards.last!, from: vc.deal!, to: vc.cardStacks[0]!)
        vc.tapDeck()
        XCTAssertEqual(vc.gameMoves, 1, "deals aren't moves")
        vc.startNewGameWithSender(sender: self)
        XCTAssertEqual(vc.stats.games, 1)
        XCTAssertEqual(vc.stats.timedGames, 1)
        XCTAssertEqual(vc.stats.moves, 1)
        XCTAssertEqual(vc.stats.seconds, 90, accuracy: 1)
        XCTAssertEqual(vc.stats.streak, 0)
        XCTAssertEqual(vc.stats.worstGame, -45, "nothing went up")
        XCTAssertEqual(vc.stats.timedWins, 0)
        XCTAssertNil(vc.stats.fastestWin)
        // The new game counts from zero
        XCTAssertEqual(vc.gameMoves, 0)
        XCTAssertLessThan(vc.gameElapsed, 1)
    }

    func testAWinCountsItsStreakMovesAndTime() {
        vc.stats = GameStats(games: 1, streak: 2, bestStreak: 2)
        vc.dealAlmostWon()
        vc.gameMoves   = 0
        vc.gameSeconds = 30
        vc.autoMoves = true
        vc.finishTurn()
        waitUntil { self.vc.justWon }
        XCTAssertEqual(vc.stats.games, 2)
        XCTAssertEqual(vc.stats.streak, 3)
        XCTAssertEqual(vc.stats.bestStreak, 3)
        XCTAssertEqual(vc.stats.winMoves, 16, "the cards Auto Moves put up count")
        XCTAssertEqual(vc.stats.fewestWinMoves, 16)
        XCTAssertEqual(vc.stats.bestGame, 5 * 51 - 45 + 250)
        XCTAssertEqual(try XCTUnwrap(vc.stats.fastestWin), 30, accuracy: 5)
        // The clock stops once the game is won
        XCTAssertNil(vc.gameClockStart)
    }

    func testUndoingANewGameTakesItsLossBackOutOfTheStats() {
        vc.stats = GameStats()
        setUpBoard(lower: deadLowerStacks(), deal: [take(4, .Hearts)])
        vc.startGameStats()
        vc.performMove(card: vc.deal!.cards.last!, from: vc.deal!, to: vc.cardStacks[0]!)
        vc.startNewGameWithSender(sender: self)
        XCTAssertEqual(vc.stats.games, 1)
        vc.undoMove(self)
        XCTAssertEqual(vc.stats, GameStats())
        XCTAssertEqual(vc.gameMoves, 1, "the game comes back with its moves")
    }

    func testStatsAndTheGamesMovesAndTimeAreSaved() throws {
        vc.stats = GameStats(games: 4, streak: 1, bestStreak: 3)
        vc.gameMoves   = 12
        vc.gameSeconds = 200
        vc.gameClockStart = nil
        let saved = try XCTUnwrap(vc.currentGame())
        let decoded = try JSONDecoder().decode(ViewController.SavedGame.self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(decoded.stats, vc.stats)
        XCTAssertEqual(decoded.gameMoves, 12)
        XCTAssertEqual(decoded.gameSeconds, 200)
        // A game saved before stats were kept counts its result, but not its moves and time
        let old = try JSONDecoder().decode(ViewController.SavedGame.self, from: Data(#"{"score":5,"wins":1,"losses":2,"autocomplete":false,"suitStackStarter":1}"#.utf8))
        vc.restoreStats(from: old, game: true)
        XCTAssertNil(vc.gameMoves)
        vc.recordGame(won: false)
        XCTAssertEqual(vc.stats.games, 1)
        XCTAssertEqual(vc.stats.timedGames, 0)
    }

    func testTheGameClockOnlyRunsWhileTheAppIsOpen() {
        vc.startGameStats()
        vc.gameClockStart = Date(timeIntervalSinceNow: -10)
        vc.pauseGameClock()
        XCTAssertEqual(vc.gameElapsed, 10, accuracy: 0.5)
        let paused = XCTestExpectation(description: "time passes while paused")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { paused.fulfill() }
        wait(for: [paused], timeout: 2)
        XCTAssertEqual(vc.gameElapsed, 10, accuracy: 0.1)
        vc.startGameClock()
        XCTAssertNotNil(vc.gameClockStart)
    }

    func testTappingTheScoreOpensTheStatsPage() throws {
        let tap = try XCTUnwrap(vc.chalkLine.gestureRecognizers?.first { $0 is UITapGestureRecognizer })
        XCTAssertTrue(tap.isEnabled)
        XCTAssertTrue(vc.chalkLine.accessibilityTraits.contains(.button))
        vc.wins = 3
        vc.losses = 1
        vc.stats = GameStats(games: 2, streak: 1, bestStreak: 2, cardsUp: 30, bestGame: 460, worstGame: -45,
                             timedGames: 2, timedWins: 1, moves: 150, winMoves: 90, seconds: 400, fewestWinMoves: 90, fastestWin: 185)
        vc.showStats()
        let page = try XCTUnwrap(vc.navigationController?.topViewController as? StatsViewController)
        page.loadViewIfNeeded()
        func value(_ section: Int, _ row: Int) -> String? {
            let cell = page.tableView(page.tableView, cellForRowAt: IndexPath(row: row, section: section))
            return (cell.contentConfiguration as? UIListContentConfiguration)?.secondaryText
        }
        XCTAssertEqual(value(0, 2), "75%")
        XCTAssertEqual(value(1, 1), "$460")
        XCTAssertEqual(value(1, 3), "15.0")
        XCTAssertEqual(value(2, 0), "75")
        XCTAssertEqual(value(3, 0), "3:20")
        XCTAssertEqual(value(3, 1), "3:05")
        XCTAssertEqual(StatsViewController.duration(3725), "1:02:05")
    }

    func waitUntil(_ condition: @escaping () -> Bool) {
        wait(for: [expectation(for: NSPredicate { _, _ in condition() }, evaluatedWith: nil)], timeout: 20)
    }

    func testAutoMovesPutCardsUpOneAtATime() {
        vc.dealAlmostWon()
        let score = vc.score
        vc.autoMoves = true
        vc.finishTurn()
        XCTAssertTrue(vc.autoMoving)
        XCTAssertEqual(vc.suitStacks.map { $0!.cards.count }.reduce(0, +), 36, "none go up straight away")
        // The first goes up after a moment, and the next a moment later
        let first = XCTestExpectation(description: "the first card is up")
        DispatchQueue.main.asyncAfter(deadline: .now() + ViewController.finishInterval * 1.5) { first.fulfill() }
        wait(for: [first], timeout: 2)
        XCTAssertEqual(vc.suitStacks.map { $0!.cards.count }.reduce(0, +), 37)
        waitUntil { self.vc.justWon }
        XCTAssertEqual(vc.score, score + 5 * 16 + 250)
    }

    // In Klondike, a card Auto Moves puts up turns over the face-down card under it, as a move by hand does
    func testAutoMovesTurnOverTheCardTheyUncover() {
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let column = cards("5H AS"), king = cards("KS")
        let rest = PlayingCard.all.filter { !(column + king).contains($0) }
        let table = Table(blind: [], deck: rest, deal: [], upper: Array(repeating: [], count: 4),
                          lower: [column, king] + Array(repeating: [], count: 5), starter: 1, variant: .klondike,
                          hidden: [1, 0, 0, 0, 0, 0, 0])
        XCTAssertTrue(table.isValid)
        vc.clearTable()
        vc.build(table)
        vc.redrawTable()
        vc.autoMoves = true
        vc.finishTurn()
        waitUntil { !self.vc.autoMoving }
        XCTAssertEqual(vc.suitStacks.map { $0!.cards.count }.reduce(0, +), 1)
        let uncovered = try! XCTUnwrap(vc.cardStacks[0]!.cards.last)
        XCTAssertEqual(vc.cardStacks[0]!.hidden, 0)
        XCTAssertTrue(uncovered.faceUp)
        XCTAssertTrue(uncovered.view.image === uncovered.faceImage)
    }

    func testDealingWhileAutoMovesAreGoingAddsToThem() {
        setUpBoard(lower: deadLowerStacks(), deck: [take(1, .Hearts)], fub: [take(1, .Clubs)])
        vc.autoMoves = true
        vc.finishTurn()
        vc.tapDeck()
        vc.finishTurn()
        waitUntil { !self.vc.autoMoving }
        XCTAssertEqual(vc.suitStacks.map { $0!.cards.count }.reduce(0, +), 2)
    }

    func testUndoStopsAutoMoves() {
        setUpBoard(lower: deadLowerStacks(), deck: [take(2, .Hearts)], fub: [take(1, .Clubs)])
        vc.autoMoves = true
        vc.finishTurn()
        vc.undoMove(self)
        XCTAssertFalse(vc.autoMoving)
        let expectation = XCTestExpectation(description: "nothing goes up")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { expectation.fulfill() }
        wait(for: [expectation], timeout: 2)
        XCTAssertTrue(vc.suitStacks.allSatisfy { $0!.cards.isEmpty })
    }

    func testWinNowWins() throws {
        let wins = vc.wins
        vc.winNow()
        XCTAssertTrue(vc.justWon)
        XCTAssertEqual(vc.wins, wins + 1)
        XCTAssertTrue(vc.suitStacks.allSatisfy { $0!.cards.count == 13 })
        XCTAssertEqual(try XCTUnwrap(vc.victoryView).cardViews.count, 52)
        // And from the celebration, Almost Won deals again
        vc.dealAlmostWon()
        XCTAssertFalse(vc.justWon)
        XCTAssertNil(vc.victoryView)
    }

    func testUndoGoesBackOnlyOneNewGame() {
        let losses = vc.losses
        vc.startNewGameWithSender(sender: vc)
        let secondBoard = allStacks(vc).map(tags)
        vc.startNewGameWithSender(sender: vc)
        vc.undoNewGame()
        XCTAssertEqual(allStacks(vc).map(tags), secondBoard)
        XCTAssertEqual(vc.losses, losses + 1)
    }

    func testAMoveOrDealAfterNewGameIsWhatUndoUndoes() {
        vc.startNewGameWithSender(sender: vc)
        let newBoard = allStacks(vc).map(tags)
        vc.tapDeck()
        XCTAssertNil(vc.gameBeforeNewGame, "the deal is what Undo takes back now")
        vc.undoMove(vc.undoBarButtonItem)
        XCTAssertEqual(allStacks(vc).map(tags), newBoard)

        vc.startNewGameWithSender(sender: vc)
        setUpBoard(lower: deadLowerStacks(), deal: [take(4, .Hearts)])
        vc.performMove(card: vc.deal!.cards.last!, from: vc.deal!, to: vc.cardStacks[0]!)
        XCTAssertNil(vc.gameBeforeNewGame)
    }

    // MARK: VoiceOver

    func activate(_ stack: CardStack) {
        // What VoiceOver calls on a double-tap
        XCTAssertTrue(stack.view.accessibilityActivate())
    }

    func testCardAccessibilityNames() {
        let names = Set(allStacks(vc).flatMap { $0!.cards.map { $0.accessibilityName } })
        XCTAssertEqual(names.count, 52)
        XCTAssertTrue(names.contains("Ace of Spades"))
        XCTAssertTrue(names.contains("10 of Hearts"))
        XCTAssertTrue(names.contains("Queen of Diamonds"))
    }

    func testStacksDescribeThemselves() {
        vc.redrawTable()
        XCTAssertEqual(vc.deck!.view.accessibilityLabel, "Deck")
        XCTAssertEqual(vc.deck!.view.accessibilityValue, "34 cards")
        XCTAssertEqual(vc.deal!.view.accessibilityValue, "Empty")
        XCTAssertEqual(vc.fub!.view.accessibilityValue, "\(vc.fub!.cards.last!.accessibilityName) on top, 13 cards")
        XCTAssertEqual(vc.cardStacks[2]!.view.accessibilityLabel, "Lower stack 3")
        XCTAssertEqual(vc.cardStacks[2]!.view.accessibilityValue, vc.cardStacks[2]!.cards[0].accessibilityName)
        XCTAssertEqual(vc.suitStacks[0]!.view.accessibilityLabel, "Upper stack 1")
        // Only New Game, Undo, the stacks, the score and the "..." button are exposed; the individual card images aren't
        XCTAssertEqual(vc.view.accessibilityElements?.count, 15)
    }

    func testActivatingDeckDeals() {
        vc.redrawTable()
        activate(vc.deck!)
        XCTAssertEqual(vc.deal!.cards.count, 3)
        XCTAssertEqual(vc.deck!.cards.count, 31)
    }

    func testSelectThenActivateDestinationMovesCard() {
        // Empty a lower stack; the blind's top card may always fill an empty lower stack
        let target = vc.cardStacks[0]!
        vc.deck!.addCard(toadd: target.getTopCard()!)
        vc.redrawTable()
        let card = vc.fub!.cards.last!

        activate(vc.fub!)
        XCTAssertTrue(vc.accessibilitySelection?.card === card)
        XCTAssertTrue(vc.fub!.view.accessibilityTraits.contains(.selected))
        XCTAssertEqual(target.view.accessibilityHint, "Double-tap to move \(card.accessibilityName) here")

        activate(target)
        XCTAssertTrue(target.cards.last === card)
        XCTAssertNil(vc.accessibilitySelection)
        XCTAssertTrue(vc.undoBarButtonItem.isEnabled)
    }

    // Takes a particular card off the table, to build stacks for a test
    func take(_ rank: Int, _ suit: cardSuit) -> Card {
        let card = vc.viewTagToCard.values.compactMap { $0 }.first { $0.rank == rank && $0.suit == suit }!
        if let stack = vc.viewTagToStack[card.view.tag] ?? nil, stack.cards.contains(card) {
            stack.removeCard(toRemove: card)
            stack.cards.last?.cardParent = nil
        }
        // Unlink it from the card that was on top of it, so moving it later doesn't carry that card along
        card.cardParent = nil
        return card
    }

    // One of the table's stacks of type, not yet used by this test, holding just cards, since the rules read the table
    func stack(_ type: cardStackType, _ cards: [Card]) -> CardStack {
        let ofType: [CardStack?]
        switch type {
            case .cardstack: ofType = vc.cardStacks
            case .suitstack: ofType = vc.suitStacks
            case .cell:      ofType = vc.cells
            case .fub:       ofType = [vc.fub]
            case .deal:      ofType = [vc.deal]
            case .deck:      ofType = [vc.deck]
        }
        let stack = ofType.compactMap { $0 }.first { candidate in !self.usedStacks.contains { $0 === candidate } }!
        self.usedStacks.append(stack)
        for card in stack.cards.reversed() {
            card.cardParent = nil
            stack.removeCard(toRemove: card)
        }
        for card in cards {
            stack.addCard(toadd: card)
            vc.viewTagToStack[card.view.tag] = stack
        }
        return stack
    }
    var usedStacks = [CardStack]()

    func accepts(_ card: Card, from source: CardStack, to destination: CardStack) -> Bool {
        vc.activeCard = card
        return vc.acceptCardMove(sourceStack: source, destinationStack: destination, onTopOfCard: destination.cards.last)
    }

    // Clears the table and sets up just the given cards, with Aces starting the upper stacks
    func setUpBoard(lower: [[Card]], deck: [Card] = [], deal: [Card] = [], fub: [Card] = []) {
        for stack in allStacks(vc) {
            for card in stack!.cards {
                stack!.removeCard(toRemove: card)
            }
        }
        vc.suitStackStarter = 1
        func put(_ cards: [Card], on stack: CardStack?) {
            for card in cards {
                stack!.addCard(toadd: card)
                vc.viewTagToStack[card.view.tag] = stack
            }
        }
        for (i, stack) in lower.enumerated() {
            put(stack, on: vc.cardStacks[i])
        }
        put(deck, on: vc.deck)
        put(deal, on: vc.deal)
        put(fub, on: vc.fub)
        vc.redrawTable()
    }

    // Lower stacks with nothing to play among them
    func deadLowerStacks() -> [[Card]] {
        return [[take(5, .Spades)], [take(5, .Hearts)], [take(9, .Clubs)], [take(9, .Diamonds)]]
    }

    func testStuckWhenNothingCanMove() {
        setUpBoard(lower: deadLowerStacks())
        XCTAssertEqual(vc.playState(), .stuck)
    }

    func testPlayableCardOnTheTable() {
        setUpBoard(lower: deadLowerStacks(), deal: [take(4, .Hearts)])
        XCTAssertEqual(vc.playState(), .canPlay, "the 4 of Hearts goes on the 5 of Spades")
        setUpBoard(lower: deadLowerStacks(), fub: [take(1, .Clubs)])
        XCTAssertEqual(vc.playState(), .canPlay, "the Ace goes up")
    }

    func testNeedsDealWhenTheDeckHasAPlayableCard() {
        // Dealing turns up the last card of the three, the 4 of Hearts
        setUpBoard(lower: deadLowerStacks(), deck: [take(4, .Hearts), take(2, .Clubs), take(3, .Clubs)])
        XCTAssertEqual(vc.playState(), .needsDeal)
    }

    func testStuckWhenTheDeckNeverTurnsUpThePlayableCard() {
        // Dealt three at a time, the 4 of Hearts is always under the 2 of Clubs
        setUpBoard(lower: deadLowerStacks(), deck: [take(2, .Clubs), take(3, .Clubs), take(4, .Hearts)])
        XCTAssertEqual(vc.playState(), .stuck)
    }

    func testSwappingARunBetweenMatchingCardsIsntAMove() {
        // The 5 of Spades could go from the 6 of Diamonds to the 6 of Hearts, but that only swaps the red sixes
        setUpBoard(lower: [[take(6, .Diamonds), take(5, .Spades)], [take(6, .Hearts)], [take(9, .Clubs)], [take(9, .Diamonds)]])
        XCTAssertNil(vc.table().findMove())
        XCTAssertEqual(vc.playState(), .stuck)
        // Off the Jack, it uncovers a new card, though nothing ever goes up after it, so there are still no moves left
        setUpBoard(lower: [[take(11, .Clubs), take(5, .Spades)], [take(6, .Hearts)], [take(9, .Clubs)], [take(9, .Diamonds)]])
        XCTAssertNotNil(vc.table().findMove())
        XCTAssertEqual(vc.playState(), .stuck)
    }

    func testNoMovesBannerFollowsTheGameAndTheMenu() throws {
        setUpBoard(lower: deadLowerStacks(), deck: [take(4, .Hearts)])
        vc.updateNoMovesBanner()
        XCTAssertEqual(vc.noMovesBanner?.accessibilityIdentifier, "Nothing to play")

        // Dealing the 4 of Hearts gives something to play
        vc.tapDeck()
        vc.finishTurn()
        XCTAssertNil(vc.noMovesBanner)

        // Playing it leaves nothing, once the deal is a few seconds old
        let four = vc.deal!.cards.last!
        vc.performMove(card: four, from: vc.deal!, to: vc.cardStacks[0]!)
        vc.lastTouchDate = nil
        vc.finishTurn()
        XCTAssertEqual(vc.noMovesBanner?.accessibilityIdentifier, "No moves left")

        let menu   = try XCTUnwrap(vc.menuButton.menu)
        let toggle = try XCTUnwrap(menu.children.compactMap { $0 as? UIAction }.first { $0.title == "Show When Stuck" })
        XCTAssertEqual(toggle.state, .on)
        vc.showsNoMoves = false
        XCTAssertNil(vc.noMovesBanner)
        XCTAssertEqual(try XCTUnwrap(vc.menuButton.menu?.children.compactMap { $0 as? UIAction }.first { $0.title == "Show When Stuck" }).state, .off)
    }

    func testHintsAreOffOnAFreshInstall() {
        UserDefaults.standard.removeObject(forKey: ViewController.showsNoMovesKey)
        XCTAssertFalse(vc.showsNoMoves)
        XCTAssertFalse(vc.highlightsDrops)
        setUpBoard(lower: deadLowerStacks(), deck: [take(4, .Hearts)])
        vc.updateNoMovesBanner()
        XCTAssertNil(vc.noMovesBanner)
    }

    func testSeededShuffleRepeats() {
        var a = SeededGenerator(seed: 7), b = SeededGenerator(seed: 7)
        XCTAssertEqual(Array(0..<52).shuffled(using: &a), Array(0..<52).shuffled(using: &b))
    }

    func testNoMovesLeftWaitsAfterTheDeal() {
        setUpBoard(lower: deadLowerStacks())
        vc.lastTouchDate = Date()
        vc.updateNoMovesBanner()
        XCTAssertNil(vc.noMovesBanner, "a game that was just dealt gets a few seconds before it's called")
        XCTAssertNotNil(vc.noMovesBannerTimer)
        vc.lastTouchDate = Date(timeIntervalSinceNow: -ViewController.noMovesBannerDelay)
        vc.updateNoMovesBanner()
        XCTAssertEqual(vc.noMovesBanner?.accessibilityIdentifier, "No moves left")
        XCTAssertNil(vc.noMovesBannerTimer)

        // "Nothing to play" goes away when the deck is tapped, and waits again before coming back
        setUpBoard(lower: deadLowerStacks(), deck: [take(4, .Hearts), take(2, .Clubs), take(10, .Hearts), take(8, .Clubs)])
        vc.lastTouchDate = nil
        vc.updateNoMovesBanner()
        XCTAssertEqual(vc.noMovesBanner?.accessibilityIdentifier, "Nothing to play")
        vc.tapDeck()
        vc.finishTurn()
        XCTAssertNil(vc.noMovesBanner, "dealing hides the banner")
        XCTAssertNotNil(vc.noMovesBannerTimer)
        vc.lastTouchDate = Date(timeIntervalSinceNow: -ViewController.noMovesBannerDelay)
        vc.updateNoMovesBanner()
        XCTAssertEqual(vc.noMovesBanner?.accessibilityIdentifier, "Nothing to play")
    }

    func testTouchingTheScreenPutsOffTheNoMovesBanner() throws {
        setUpBoard(lower: deadLowerStacks())
        vc.lastTouchDate = Date(timeIntervalSinceNow: -ViewController.noMovesBannerDelay + 1)
        vc.updateNoMovesBanner()
        XCTAssertNil(vc.noMovesBanner)

        // Picking up a card and letting go without moving it counts, as any touch does
        let watcher = try XCTUnwrap(vc.view.gestureRecognizers?.first { $0 is TouchWatcher })
        watcher.touchesBegan([], with: UIEvent())
        watcher.touchesCancelled([], with: UIEvent())
        let touched = try XCTUnwrap(vc.lastTouchDate)
        XCTAssertLessThan(-touched.timeIntervalSinceNow, 1)

        // The timer set before the touch finds it, and waits out the rest instead of showing the banner
        vc.noMovesBannerTimer?.perform()
        XCTAssertNil(vc.noMovesBanner)
        XCTAssertNotNil(vc.noMovesBannerTimer)
    }

    func testHintWigglesTheCardToMove() throws {
        setUpBoard(lower: deadLowerStacks(), deal: [take(4, .Hearts)])
        let move = try XCTUnwrap(vc.findMove())
        XCTAssertEqual(move.card.rank, 4)
        XCTAssertTrue(move.to === vc.cardStacks[0], "the 4 of Hearts goes on the 5 of Spades")
        vc.showHint()
        XCTAssertNotNil(move.card.view.layer.animation(forKey: "hint"))
        XCTAssertNil(vc.cardStacks[0]!.cards.last!.view.layer.animation(forKey: "hint"))
    }

    func testHintPointsAtTheDeckOrSaysThereAreNoMoves() throws {
        setUpBoard(lower: deadLowerStacks(), deck: [take(4, .Hearts), take(2, .Clubs), take(3, .Clubs)])
        vc.showHint()
        XCTAssertNotNil(vc.deck!.cards.last!.view.layer.animation(forKey: "hint"))

        // Asking for a hint shows "No moves left" even with the banner turned off and the game just dealt
        vc.showsNoMoves = false
        setUpBoard(lower: deadLowerStacks())
        vc.lastTouchDate = Date()
        vc.showHint()
        XCTAssertEqual(vc.noMovesBanner?.accessibilityIdentifier, "No moves left")
    }

    func testDropHighlightIsOffByDefaultAndOnlyMarksValidSpots() throws {
        setUpBoard(lower: deadLowerStacks(), deal: [take(4, .Hearts)])
        let four = try XCTUnwrap(vc.deal!.cards.last)
        vc.activeCard            = four
        vc.activeCardSourceStack = vc.deal
        func hover(over stack: CardStack) {
            four.view.frame = four.view.superview!.convert(stack.view.frame, from: vc.view)
            vc.updateDropHighlight()
        }
        hover(over: vc.cardStacks[0]!)
        XCTAssertNil(vc.dropHighlight, "off unless turned on in the menu")

        let toggle = try XCTUnwrap(vc.menuButton.menu?.children.compactMap { $0 as? UIAction }.first { $0.title == "Highlight Drop Spot" })
        XCTAssertEqual(toggle.state, .off)
        vc.highlightsDrops = true
        hover(over: vc.cardStacks[0]!)
        let highlight = try XCTUnwrap(vc.dropHighlight, "the 4 of Hearts can go on the 5 of Spades")
        XCTAssertNotNil(highlight.superview)
        hover(over: vc.cardStacks[1]!)
        XCTAssertNil(vc.dropHighlight, "but not on the 5 of Hearts")
        XCTAssertNil(highlight.superview)

        hover(over: vc.cardStacks[0]!)
        vc.endTouch(at: four.view.center)
        XCTAssertNil(vc.dropHighlight, "dropping the card clears it")
    }

    func testMiddleOfTheBlindDoesntShadowTheCardAboveIt() throws {
        vc.redrawTable()
        let fub = try XCTUnwrap(vc.fub)
        for (i, card) in fub.cards.enumerated() {
            let top = try XCTUnwrap(card.view.layer.shadowPath).boundingBox.minY
            if i == 0 || i == fub.cards.count - 1 {
                XCTAssertEqual(top, 0, "the first and top cards shadow all the way round")
            }
            else {
                XCTAssertGreaterThan(top, CGFloat(fub.cardSliceHeight), "card \(i)'s shadow would show on the card above it")
            }
        }
    }

    func testCardsGoUpSoTheColorsAlternate() {
        setUpBoard(lower: deadLowerStacks(), fub: [take(1, .Clubs), take(1, .Spades), take(1, .Diamonds), take(1, .Hearts)])
        let score = vc.score
        while let card = vc.fub!.cards.last {
            XCTAssertTrue(vc.putUp(card: card, from: vc.fub!))
        }
        XCTAssertEqual(vc.score, score + 20, "$5 a card")
        XCTAssertEqual(vc.suitStacks.map { $0!.cards.first!.suit }, [.Hearts, .Spades, .Diamonds, .Clubs])

        // A red dragged up second leaves no way to alternate, so the next red goes where it clashes least
        setUpBoard(lower: deadLowerStacks(), fub: [take(1, .Diamonds)])
        vc.suitStacks[1]!.addCard(toadd: take(1, .Hearts))
        XCTAssertTrue(vc.putUp(card: vc.fub!.cards.last!, from: vc.fub!))
        XCTAssertEqual(vc.suitStacks[3]!.cards.first?.suit, .Diamonds)
    }

    func testPuttingACardUpFinishesACertainWin() throws {
        vc.dealAlmostWon()
        let score = vc.score
        let left = vc.cardStacks.reduce(0) { $0 + $1!.cards.count }
        let source = try XCTUnwrap(vc.cardStacks.compactMap { $0 }.first { vc.upperStack(for: $0.cards.last!, from: $0) != nil })
        XCTAssertTrue(vc.putUp(card: source.cards.last!, from: source))
        vc.finishTurn()
        XCTAssertTrue(vc.finishingWin)
        XCTAssertFalse(vc.justWon, "the rest go up one at a time")
        XCTAssertFalse(vc.view.isUserInteractionEnabled)
        waitUntil { self.vc.justWon }
        XCTAssertEqual(vc.suitStacks.map { $0!.cards.count }, [13, 13, 13, 13])
        XCTAssertEqual(vc.score, score + 5 * left + 250)
        XCTAssertTrue(vc.view.isUserInteractionEnabled)
    }

    func testAWinThatIsntCertainWaitsForThePlayer() {
        // A card still in the deck
        setUpBoard(lower: deadLowerStacks(), deck: [take(2, .Clubs)], fub: [take(1, .Clubs)])
        XCTAssertTrue(vc.putUp(card: vc.fub!.cards.last!, from: vc.fub!))
        XCTAssertFalse(vc.winIsCertain())
        vc.finishTurn()
        XCTAssertFalse(vc.finishingWin)
    }

    func testDoubleTapPutsUpTheTopCardWithoutDelayingTouches() throws {
        let doubleTap = try XCTUnwrap(vc.view.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer }.first { $0.numberOfTapsRequired == 2 })
        XCTAssertFalse(doubleTap.delaysTouchesEnded, "taps and drops would wait for the double tap to fail")

        setUpBoard(lower: deadLowerStacks(), fub: [take(1, .Clubs)])
        let ace = try XCTUnwrap(vc.fub!.cards.last)
        vc.tryToPutUpCardAtPoint(point: vc.view.convert(ace.view.center, from: ace.view.superview))
        XCTAssertTrue(vc.suitStacks.contains { $0!.cards.last === ace })
        XCTAssertNil(vc.activeCard)

        // Double-tapping the deck doesn't put up the face-down card on top
        setUpBoard(lower: deadLowerStacks(), deck: [take(1, .Hearts)])
        let deckAce = try XCTUnwrap(vc.deck!.cards.last)
        vc.tryToPutUpCardAtPoint(point: vc.view.convert(deckAce.view.center, from: deckAce.view.superview))
        XCTAssertTrue(vc.deck!.cards.last === deckAce)

        // Taps on the deck or the table don't wait to be a double tap, so tapping quickly deals each time
        XCTAssertTrue(doubleTap.delegate === vc)
        XCTAssertFalse(vc.doubleTapCouldPutUp(deckAce.view))
        XCTAssertFalse(vc.doubleTapCouldPutUp(vc.deck!.view))
        XCTAssertFalse(vc.doubleTapCouldPutUp(vc.view))
        XCTAssertTrue(vc.doubleTapCouldPutUp(vc.cardStacks[0]!.cards.last!.view))
    }

    func testTheEndOfTheTurnLetsTheDealSlide() throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled)
        setUpBoard(lower: deadLowerStacks(), deck: (2...7).map { take($0, .Clubs) })
        vc.tapDeck()
        let dealt = try XCTUnwrap(vc.deal!.cards.last)
        XCTAssertNotNil(dealt.view.layer.animation(forKey: "position"))
        vc.finishTurn()
        XCTAssertNotNil(dealt.view.layer.animation(forKey: "position"), "laying out again without moving anything doesn't cut it short")

        // The card the new ones land on keeps its face, and the shadow it cast, until they're down, then goes blank,
        // blending into its new shadow over the end of their slide
        let landedOn = try XCTUnwrap(vc.deal!.cards.last)
        let cast = (opacity: landedOn.view.layer.shadowOpacity, path: landedOn.view.layer.shadowPath)
        XCTAssertEqual(cast.opacity, Card.shadowOpacity)
        vc.tapDeck()
        XCTAssertTrue(landedOn.view.image === Card.blankFaceImage)
        let covering = try XCTUnwrap(landedOn.view.layer.animation(forKey: "covering"))
        XCTAssertEqual(covering.duration, ViewController.dealDuration, accuracy: 0.01)
        // Its face drawn sharp at its size, not its art's small bitmap stretched over it
        let held = try XCTUnwrap((covering as? CABasicAnimation)?.fromValue as! CGImage?)
        XCTAssertEqual(CGFloat(held.width), (landedOn.view.bounds.width * landedOn.view.traitCollection.displayScale).rounded(), accuracy: 1)
        XCTAssertGreaterThan(held.width, try XCTUnwrap(landedOn.faceImage.cgImage).width)
        // Over its face, it goes blank only where they've passed, which, before they've shown anywhere, is nowhere
        let sweep = try XCTUnwrap(vc.coverings[landedOn.view.tag])
        XCTAssertTrue(sweep.overlay.superlayer === landedOn.view.layer)
        XCTAssertTrue(sweep.overlay.contents as! CGImage === Card.blankFaceImage.cgImage)
        XCTAssertTrue(try XCTUnwrap(sweep.mask.path).isEmpty)
        // A card passing down over its top blanks all it's passed over, even once it's gone by
        let card = CGRect(x: 0, y: 0, width: 10, height: 14)
        let swept = CoveringSweep.hull([card.offsetBy(dx: 0, dy: -20), card.offsetBy(dx: 0, dy: 3)].flatMap {
            [CGPoint(x: $0.minX, y: $0.minY), CGPoint(x: $0.maxX, y: $0.minY), CGPoint(x: $0.maxX, y: $0.maxY), CGPoint(x: $0.minX, y: $0.maxY)]
        })
        let path = CGMutablePath()
        path.addLines(between: swept)
        path.closeSubpath()
        XCTAssertTrue(path.contains(CGPoint(x: 5, y: 1)))
        XCTAssertFalse(path.contains(CGPoint(x: 5, y: 18)))
        let shadow = try XCTUnwrap(landedOn.view.layer.animation(forKey: "shadow") as? CAAnimationGroup)
        XCTAssertEqual(shadow.duration, ViewController.dealDuration, accuracy: 0.01)
        let parts = try XCTUnwrap(shadow.animations as? [CAKeyframeAnimation])
        let opacity = try XCTUnwrap(parts.first { $0.keyPath == "shadowOpacity" })
        XCTAssertEqual(opacity.values as? [Float], [cast.opacity, cast.opacity, landedOn.view.layer.shadowOpacity])
        XCTAssertEqual(opacity.keyTimes?.last, 1)
        if let path = parts.first(where: { $0.keyPath == "shadowPath" }) {
            XCTAssertTrue((path.values![0] as! CGPath) == cast.path)
            XCTAssertTrue((path.values![2] as! CGPath) == landedOn.view.layer.shadowPath)
        }
        // The new top card's shadow, cast as it comes, needs no waiting
        XCTAssertNil(vc.deal!.cards.last!.view.layer.animation(forKey: "shadow"))
        // Uncovered again before they land, it shows its whole shadow at once
        vc.undoMove(vc.undoBarButtonItem)
        XCTAssertTrue(vc.deal!.cards.last === landedOn)
        XCTAssertNil(landedOn.view.layer.animation(forKey: "shadow"))
        XCTAssertTrue(landedOn.view.image === landedOn.faceImage)
        XCTAssertNil(sweep.overlay.superlayer, "nothing blank over the face it shows again")
        XCTAssertNil(vc.coverings[landedOn.view.tag])
    }

    // Deals, recycles and undoes at random, often faster than the cards can get where they're going, then checks that
    // once they've all settled every card is where the table puts it, looks as it should, and sits flat in order
    func testDealingQuicklyLeavesEveryCardRight() throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled)
        self.executionTimeAllowance = 180
        // In a window, so the slides and turns play out and finish
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = vc.navigationController
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        for variant in [Variant.suze, .klondike, .spider] {
            if variant != .suze {
                switchTo(variant, suits: 2)
            }
            vc.view.frame = window.bounds
            vc.redrawTable()
            try self.dealQuickly(variant)
        }
    }

    func dealQuickly(_ variant: Variant) throws {
        var random = SeededGenerator(seed: 7)
        for step in 0..<60 {
            if Int.random(in: 0..<8, using: &random) == 0 && vc.canUndo {
                vc.undoMove(self)
            }
            else {
                vc.tapDeck()
                vc.finishTurn()
            }
            // Sometimes long enough for a turn to finish, mostly not; the cards show what they should all along, and only
            // their animations show them turning over
            RunLoop.main.run(until: Date(timeIntervalSinceNow: Double.random(in: 0.01...0.35, using: &random)))
            try self.checkTable(after: "\(variant) step \(step)")
            if step % 30 == 29 {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: ViewController.dealDuration + 0.3))
                try self.checkSettledTable(after: "\(variant) step \(step)")
            }
        }
    }

    // Once the cards have settled: nothing's still moving, and every card is where laying out the table again puts it
    func checkSettledTable(after: String) throws {
        for card in vc.viewTagToCard.values.compactMap({ $0 }) {
            XCTAssertNil(card.view.layer.animationKeys(), "\(after): \(card) is still moving")
        }
        let frames = vc.cardFrames()
        vc.redrawTable()
        XCTAssertEqual(vc.cardFrames(), frames, "\(after): cards out of place")
        try self.checkTable(after: after)
    }

    // At any moment: every card flat on the table, each stack's cards its views, in order, and each card showing what
    // it should
    func checkTable(after: String) throws {
        for card in vc.viewTagToCard.values.compactMap({ $0 }) {
            XCTAssertEqual(card.view.layer.zPosition, 0, "\(after): \(card) is held up")
            XCTAssertTrue(CATransform3DIsIdentity(card.view.layer.transform), "\(after): \(card) is turned")
        }
        for stack in allStacks(vc).compactMap({ $0 }) {
            let views = stack.view.subviews.compactMap { $0 as? UIImageView }.filter { vc.viewTagToCard[$0.tag] != nil }
            XCTAssertEqual(views.map(\.tag), stack.cards.map { $0.view.tag }, "\(after): \(stack.stackType) out of order")
        }
        for stack in vc.cardStacks.compactMap({ $0 }) {
            for (i, card) in stack.cards.enumerated() {
                XCTAssertTrue(card.view.image === (i < stack.hidden ? Card.backImage : card.faceImage), "\(after): a column's card")
            }
        }
        for stack in [vc.deal, vc.fub].compactMap({ $0 }) where !stack.cards.isEmpty {
            XCTAssertTrue(stack.cards.last!.view.image === stack.cards.last!.faceImage, "\(after): \(stack.stackType)'s top card")
            XCTAssertTrue(stack.cards.dropLast().allSatisfy { $0.view.image === (stack.squared ? $0.faceImage : Card.blankFaceImage) }, "\(after): \(stack.stackType)'s covered cards")
        }
        if let top = vc.deck?.cards.last {
            XCTAssertTrue(top.view.image === Card.backImage, "\(after): the deck's top card")
            XCTAssertTrue(vc.deck!.cards.dropLast().allSatisfy { $0.view.image === Card.blankFaceImage }, "\(after): the deck's layers")
        }
    }

    func testDealingAgainFinishesTheLastDealsSlide() throws {
        setUpBoard(lower: deadLowerStacks(), deck: (2...7).map { take($0, .Clubs) })
        let first = try XCTUnwrap(vc.deck!.cards.last)
        let slide = CABasicAnimation(keyPath: "position")
        slide.duration = 10
        first.view.layer.add(slide, forKey: "position")
        vc.tapDeck()
        XCTAssertTrue(vc.deal!.cards.contains { $0 === first })
        let restarted = first.view.layer.animation(forKey: "position")
        XCTAssertTrue(restarted == nil || restarted!.duration < 1, "the old slide is replaced by a quick one or none")
    }

    func testDropGoesToTheValidStackTheCardOverlaps() throws {
        setUpBoard(lower: deadLowerStacks(), deal: [take(4, .Hearts)])
        vc.highlightsDrops = true
        let four = try XCTUnwrap(vc.deal!.cards.last)
        vc.activeCard            = four
        vc.activeCardSourceStack = vc.deal
        four.savePos()
        func hover(_ rect: CGRect) {
            four.view.frame = four.view.superview!.convert(rect, from: vc.view)
            vc.updateDropHighlight()
        }
        // Mostly over the 5 of Hearts, which won't take it, but partly over the 5 of Spades, which will
        let spades = vc.cardStacks[0]!.view.frame, hearts = vc.cardStacks[1]!.view.frame
        hover(hearts.offsetBy(dx: -(hearts.minX - spades.maxX) - spades.width * 0.3, dy: 0))
        XCTAssertTrue(vc.dropHighlightTarget === vc.cardStacks[0])

        // Just short of the 5 of Spades still counts
        hover(spades.offsetBy(dx: 0, dy: spades.height + spades.width * 0.1))
        XCTAssertTrue(vc.dropHighlightTarget === vc.cardStacks[0])
        vc.endTouch(at: four.view.center)
        XCTAssertTrue(vc.cardStacks[0]!.cards.last === four, "dropped where the highlight was")
    }

    func testCoveredBlindCardCantBePickedUp() {
        let fub = vc.fub!
        vc.beginTouch(at: .zero, on: fub.cards[5].view)
        XCTAssertNil(vc.activeCard)
        XCTAssertNil(vc.tableTapStart, "a touch on the blind isn't a tap on the table")
        vc.beginTouch(at: .zero, on: fub.cards.last!.view)
        XCTAssertTrue(vc.activeCard === fub.cards.last)
    }

    // Klondike's deal is squared, so nothing of the cards under its top one shows, and they keep their faces rather than
    // going blank as cards are dealt over them
    func testKlondikesSquaredDealKeepsItsCardsFaces() {
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        vc.switchGame(to: .klondike)
        vc.redrawTable()
        for _ in 0..<3 {
            vc.tapDeck()
        }
        let deal = vc.deal!.cards
        XCTAssertGreaterThan(deal.count, 1)
        XCTAssertTrue(vc.deal!.squared)
        XCTAssertTrue(deal.allSatisfy { $0.view.image === $0.faceImage })
    }

    // A card that can't be picked up, dragged onto a column, leaves the table as it was, even as the first touch since
    // the app opened, when no card has been picked up yet
    func testDraggingACardThatCantBePickedUpChangesNothing() {
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        vc.switchGame(to: .klondike)
        vc.redrawTable()
        let before = vc.table()
        let faceDown = vc.cardStacks.last!!.cards.first!
        let column = vc.cardStacks[1]!.view
        let over = CGPoint(x: column.frame.midX, y: column.frame.minY + 10)
        vc.beginTouch(at: vc.view.convert(faceDown.view.center, from: faceDown.view.superview), on: faceDown.view)
        XCTAssertNil(vc.activeCard)
        vc.endTouch(at: over)
        XCTAssertEqual(vc.table(), before)

        // Nor does it after another card has been picked up and put back
        let top = vc.cardStacks[0]!.cards.last!
        vc.beginTouch(at: vc.view.convert(top.view.center, from: top.view.superview), on: top.view)
        vc.endTouch(at: vc.view.convert(top.view.center, from: top.view.superview))
        vc.beginTouch(at: .zero, on: faceDown.view)
        XCTAssertNil(vc.activeCardSourceStack)
        vc.endTouch(at: over)
        XCTAssertEqual(vc.table(), before)
    }

    func testTappingTheTableDeals() {
        vc.redrawTable()
        let deckCount = vc.deck!.cards.count
        let spot = CGPoint(x: 5, y: vc.menuButton.frame.minY - 20)
        vc.beginTouch(at: spot, on: vc.view)
        vc.endTouch(at: CGPoint(x: spot.x + 3, y: spot.y + 2))
        XCTAssertEqual(vc.deck!.cards.count, deckCount - 3)
        XCTAssertEqual(vc.deal!.cards.count, 3)

        // A drag across the table isn't a tap
        vc.beginTouch(at: spot, on: vc.view)
        vc.endTouch(at: CGPoint(x: spot.x + 100, y: spot.y))
        XCTAssertEqual(vc.deck!.cards.count, deckCount - 3)

        // Nor is a tap on a banner
        let banner = vc.addBanner(message: "Test", buttonTitle: "OK", symbol: "checkmark", hint: "") {}
        vc.beginTouch(at: spot, on: banner)
        XCTAssertNil(vc.tableTapStart)
    }

    func testOnlyTheBlindsTopCardCanMove() {
        let fub   = vc.fub!
        let empty = stack(.cardstack, [])
        XCTAssertFalse(accepts(fub.cards[5], from: fub, to: empty), "a card under the top one would bring the rest of the blind")
        XCTAssertTrue(accepts(fub.cards.last!, from: fub, to: empty))
    }

    func testOnlyTheDealsTopCardCanMove() {
        let deal  = stack(.deal, [take(9, .Hearts), take(5, .Clubs)])
        let lower = stack(.cardstack, [take(10, .Spades)])
        XCTAssertFalse(accepts(deal.cards[0], from: deal, to: lower))
    }

    func testRunsCantGoToUpperStacks() {
        let upper = stack(.suitstack, [take(4, .Hearts)])
        let lower = stack(.cardstack, [take(5, .Hearts), take(4, .Clubs)])
        XCTAssertFalse(accepts(lower.cards[0], from: lower, to: upper), "the 4 of Clubs would land on the Hearts")
        lower.removeCard(toRemove: lower.cards[1])
        XCTAssertTrue(accepts(lower.cards[0], from: lower, to: upper))
    }

    func testOnlyRealRunsMoveBetweenLowerStacks() {
        let target = stack(.cardstack, [take(10, .Hearts)])
        let run    = stack(.cardstack, [take(9, .Spades), take(8, .Diamonds), take(7, .Clubs)])
        XCTAssertTrue(accepts(run.cards[0], from: run, to: target))
        let notRun = stack(.cardstack, [take(9, .Clubs), take(3, .Diamonds)])
        XCTAssertFalse(accepts(notRun.cards[0], from: notRun, to: target))
        // Suze has only four lower stacks
        self.usedStacks.removeAll()
        let sameColor = stack(.cardstack, [take(9, .Diamonds), take(8, .Hearts)])
        XCTAssertFalse(accepts(sameColor.cards[0], from: sameColor, to: stack(.cardstack, [take(10, .Clubs)])))
    }

    func testSecondFingerIsIgnoredWhileDragging() {
        let first = UITouch(), second = UITouch()
        vc.activeTouch = first
        let card = vc.fub!.cards.last!
        vc.activeCard = card
        vc.touchesBegan([second], with: nil)
        XCTAssertTrue(vc.activeTouch === first)
        XCTAssertTrue(vc.activeCard === card)
        vc.touchesEnded([second], with: nil)
        XCTAssertTrue(vc.activeTouch === first, "lifting the other finger doesn't end the drag")
    }

    func testIllegalMoveLeavesBoardAlone() {
        vc.redrawTable()
        // An upper stack only takes the starting rank or the next card of its suit; a lower stack's single card that
        // isn't one of those can't go onto the empty second upper stack
        guard let source = vc.cardStacks.first(where: { $0!.cards.last!.rank != vc.suitStackStarter })! else { return }
        let card = source.cards.last!
        activate(source)
        activate(vc.suitStacks[1]!)
        XCTAssertTrue(source.cards.last === card)
        XCTAssertTrue(vc.suitStacks[1]!.cards.isEmpty)
        XCTAssertNil(vc.accessibilitySelection)
    }

    func testLowerStacksOfferSelectActionForEveryCard() {
        let stack = vc.cardStacks[0]!
        stack.addCard(toadd: vc.deck!.getTopCard()!)
        vc.redrawTable()
        let names = stack.view.accessibilityCustomActions?.map { $0.name } ?? []
        for card in stack.cards {
            XCTAssertTrue(names.contains("Select \(card.accessibilityName)"), "\(names)")
        }
        XCTAssertTrue(names.contains("Move \(stack.cards.last!.accessibilityName) to an upper stack"))
    }

    // MARK: Kevin's open to-dos

    // Each card in a fanned stack is linked to the card on top of it; the top card and every deck card are unlinked
    func assertLinksConsistent(_ file: StaticString = #filePath, line: UInt = #line) {
        for stack in [vc.fub!, vc.deal!] + vc.cardStacks.map({ $0! }) {
            for (i, card) in stack.cards.enumerated() {
                let expected = i + 1 < stack.cards.count ? stack.cards[i + 1] : nil
                XCTAssertTrue(card.cardParent === expected, "\(vc.accessibilityName(of: stack)) card \(i)", file: file, line: line)
            }
        }
        XCTAssertTrue(vc.deck!.cards.allSatisfy { $0.cardParent == nil }, "deck", file: file, line: line)
    }

    // "Fix dragging stack of cards makes top card dissappear": picking up a run has to lift the whole run in order
    func testPickingUpARunKeepsItsCardsInOrder() {
        let first = vc.cardStacks[0]!, second = vc.cardStacks[1]!
        for _ in 0..<2 {
            first.addCard(toadd: vc.deck!.getTopCard()!)
        }
        let run = first.cards
        vc.performMove(card: run[0], from: first, to: second)

        vc.liftRun(startingAt: run[0])
        XCTAssertEqual(second.view.subviews.suffix(3), run.map { $0.view }, "the touched card mustn't cover the cards on it")
        XCTAssertTrue(vc.view.subviews.last === second.view)
    }

    // "Fix card parents not being cleaned properly after auto move"
    func testCardLinksStayConsistentThroughPlay() {
        assertLinksConsistent()

        // Deal, then put a card that can go up on top of a lower stack and let auto moves take it
        vc.tapDeck()
        vc.finishTurn()
        assertLinksConsistent()
        // Another card of the starting rank is somewhere outside the upper stacks; lift it out, keeping its old stack's
        // links intact, and put it on a lower stack
        let starter = ([vc.fub!, vc.deck!, vc.deal!] + vc.cardStacks.map { $0! }).flatMap { $0.cards }.first { $0.rank == vc.suitStackStarter }!
        let from  = vc.viewTagToStack[starter.view.tag]!!
        let index = from.cards.firstIndex(of: starter)!
        from.removeCard(toRemove: starter)
        if index > 0 && from.stackType != .deck {
            from.cards[index - 1].cardParent = index < from.cards.count ? from.cards[index] : nil
        }
        starter.cardParent = nil
        vc.cardStacks[1]!.addCard(toadd: starter)
        vc.viewTagToStack[starter.view.tag] = vc.cardStacks[1]
        vc.autoMoves = true
        vc.finishTurn()
        waitUntil { self.vc.suitStacks.contains { $0!.cards.contains { $0 === starter } } }
        assertLinksConsistent()

        // Move a run, undo it, and recycle the deck
        let first = vc.cardStacks[0]!
        first.addCard(toadd: vc.deck!.getTopCard()!)
        vc.performMove(card: first.cards[0], from: first, to: vc.cardStacks[2]!)
        assertLinksConsistent()
        vc.undoMove(vc.undoBarButtonItem)
        assertLinksConsistent()
        while !vc.deck!.cards.isEmpty {
            vc.tapDeck()
        }
        vc.tapDeck()
        assertLinksConsistent()
    }

    // "Fix cards on suitstacks after rotating device"
    func testSuitStackCardsAfterRotating() {
        let suit = vc.suitStacks[0]!
        for _ in 0..<3 {
            suit.addCard(toadd: vc.deck!.getTopCard()!)
        }
        for (width, height) in [(390.0, 844.0), (844.0, 390.0), (390.0, 844.0)] {
            vc.view.frame = CGRect(x: 0, y: 0, width: width, height: height)
            vc.redrawTable()
            let cardSize = vc.cardStacks[0]!.cards[0].view.frame.size
            for (i, card) in suit.cards.enumerated() {
                XCTAssertEqual(card.view.frame.size, cardSize, "\(width)x\(height)")
                XCTAssertEqual(card.view.frame.minY, i == 0 ? 0 : CGFloat(suit.cardSliceHeight), "\(width)x\(height)")
            }
            XCTAssertTrue(suit.view.subviews.last === suit.cards.last!.view, "the top card should be drawn on top")
            XCTAssertEqual(suit.view.frame.height, cardSize.height + CGFloat(suit.cardSliceHeight), accuracy: 1)
        }
    }

    func testMovedRunStaysTogether() {
        // Build a three-card run on a lower stack, move it, then move it again by its bottom card
        let first = vc.cardStacks[0]!, second = vc.cardStacks[1]!, third = vc.cardStacks[2]!
        for _ in 0..<2 {
            first.addCard(toadd: vc.deck!.getTopCard()!)
        }
        let run = first.cards
        vc.performMove(card: run[0], from: first, to: second)
        XCTAssertTrue(run[0].cardParent === run[1])
        XCTAssertTrue(run[1].cardParent === run[2])
        XCTAssertNil(run[2].cardParent)

        let beforeThird = third.cards
        vc.performMove(card: run[0], from: second, to: third)
        XCTAssertEqual(third.cards, beforeThird + run)
        XCTAssertEqual(second.cards.count, 1, "only the stack's original card should be left behind")
    }

    func testUndoAfterTouchingAnotherCard() {
        // Move the top blind card onto a lower stack (skipping the rules check; only undo is under test)
        let fubCard = vc.fub!.cards.last!
        let target  = vc.cardStacks[0]!
        vc.performMove(card: fubCard, from: vc.fub!, to: target)
        XCTAssertTrue(target.cards.last === fubCard)

        // Touching a different card used to make undo act on that card instead, which crashed
        vc.activeCard            = vc.cardStacks[1]!.cards.last
        vc.activeCardSourceStack = vc.cardStacks[1]
        vc.undoMove(vc.undoBarButtonItem)

        XCTAssertTrue(vc.fub!.cards.last === fubCard)
        XCTAssertEqual(target.cards.count, 1)
        XCTAssertTrue(vc.viewTagToStack[fubCard.view.tag]! === vc.fub)
        XCTAssertFalse(vc.undoBarButtonItem.isEnabled)
    }

    func testUndoMovesWholeStackBack() {
        let from = vc.cardStacks[0]!
        let to   = vc.cardStacks[1]!
        from.addCard(toadd: vc.fub!.getTopCard()!)
        let moved  = from.cards
        let before = to.cards

        vc.performMove(card: moved[0], from: from, to: to)
        XCTAssertEqual(to.cards, before + moved)
        XCTAssertTrue(from.cards.isEmpty)

        vc.undoMove(vc.undoBarButtonItem)
        XCTAssertEqual(from.cards, moved)
        XCTAssertEqual(to.cards, before)
        XCTAssertTrue(moved[0].cardParent === moved[1])
        XCTAssertNil(moved[1].cardParent)
        XCTAssertNil(before.last!.cardParent)
    }

    func testSwipingFromTheLeftEdgeToTheMiddleUndoes() throws {
        let board = allStacks(vc).map(tags)
        vc.tapDeck()
        XCTAssertTrue(vc.canUndo)
        let width = vc.view.bounds.width, y = vc.view.bounds.midY
        vc.edgeSwipe(from: .left, state: .began, at: CGPoint(x: 10, y: y))
        let pill = try XCTUnwrap(vc.swipePill)
        XCTAssertEqual(pill.title, "Undo")
        XCTAssertFalse(vc.swipeArmed)
        // The pill stays one size above the cards, and fills as the finger comes in
        let size = pill.bounds.size
        XCTAssertLessThan(pill.frame.maxY, vc.cardStacks.compactMap { $0?.view.frame.minY }.min()!)
        vc.edgeSwipe(from: .left, state: .changed, at: CGPoint(x: width / 4, y: y))
        XCTAssertEqual(pill.progress, 0.5, accuracy: 0.1)
        XCTAssertEqual(pill.bounds.size, size)
        vc.edgeSwipe(from: .left, state: .changed, at: CGPoint(x: width / 2, y: y))
        XCTAssertTrue(vc.swipeArmed)
        XCTAssertEqual(pill.progress, 1)
        vc.edgeSwipe(from: .left, state: .ended, at: CGPoint(x: width / 2, y: y))
        XCTAssertNil(vc.swipePill)
        XCTAssertEqual(allStacks(vc).map(tags), board)
    }

    func testAnEdgeSwipeThatStopsShortDoesNothing() {
        let board = allStacks(vc).map(tags)
        vc.tapDeck()
        let dealt = allStacks(vc).map(tags)
        let width = vc.view.bounds.width, y = vc.view.bounds.midY
        vc.edgeSwipe(from: .left, state: .began, at: CGPoint(x: 10, y: y))
        vc.edgeSwipe(from: .left, state: .changed, at: CGPoint(x: width / 2, y: y))
        // Back toward the edge before letting go
        vc.edgeSwipe(from: .left, state: .changed, at: CGPoint(x: width / 4, y: y))
        XCTAssertFalse(vc.swipeArmed)
        vc.edgeSwipe(from: .left, state: .ended, at: CGPoint(x: width / 4, y: y))
        XCTAssertEqual(allStacks(vc).map(tags), dealt)
        XCTAssertNotEqual(allStacks(vc).map(tags), board)
        // And with nothing to undo, reaching the middle doesn't count
        vc.canUndo = false
        vc.edgeSwipe(from: .left, state: .began, at: CGPoint(x: 10, y: y))
        vc.edgeSwipe(from: .left, state: .changed, at: CGPoint(x: width / 2, y: y))
        XCTAssertEqual(vc.swipePill?.title, "Nothing to Undo")
        XCTAssertFalse(vc.swipeArmed)
        vc.edgeSwipe(from: .left, state: .ended, at: CGPoint(x: width / 2, y: y))
        XCTAssertEqual(allStacks(vc).map(tags), dealt)
    }

    func testSwipingFromTheRightEdgeToTheMiddleShowsAHint() throws {
        setUpBoard(lower: deadLowerStacks(), deal: [take(4, .Hearts)])
        let card = try XCTUnwrap(vc.findMove()).card
        let width = vc.view.bounds.width, y = vc.view.bounds.midY
        vc.edgeSwipe(from: .right, state: .began, at: CGPoint(x: width - 10, y: y))
        XCTAssertEqual(vc.swipePill?.title, "Hint")
        vc.edgeSwipe(from: .right, state: .changed, at: CGPoint(x: width / 2, y: y))
        vc.edgeSwipe(from: .right, state: .ended, at: CGPoint(x: width / 2, y: y))
        XCTAssertNotNil(card.view.layer.animation(forKey: "hint"))
    }

    func testEdgeSwipesStartOnlyBelowTheCardsAtThatEdge() {
        // An iPad in landscape, where there's little room below the cards
        vc.view.frame = CGRect(x: 0, y: 0, width: 1180, height: 820)
        vc.redrawTable()
        for edge in [UIRectEdge.left, .right] {
            let x = edge == .left ? 4 : vc.view.bounds.width - 4
            let nearest = vc.cardsNearest(edge)
            XCTAssertFalse(nearest.isEmpty)
            let bottom = nearest.map(\.maxY).max()!
            XCTAssertTrue(vc.edgeSwipeCanBegin(from: edge, at: CGPoint(x: x, y: bottom + 40)))
            for frame in nearest {
                XCTAssertFalse(vc.edgeSwipeCanBegin(from: edge, at: CGPoint(x: x, y: frame.midY)))
            }
        }
    }

    func testEdgeSwipesDontStartBesideAFannedColumn() {
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        vc.switchGame(to: .klondike)
        vc.redrawTable()
        for (edge, column) in [(UIRectEdge.left, vc.cardStacks.first!!), (.right, vc.cardStacks.last!!)] {
            // The last card of the column nearest the edge, fanned down below the rest
            let card = try! XCTUnwrap(column.cards.last)
            let frame = vc.view.convert(card.view.frame, from: card.view.superview!)
            let x = edge == .left ? 4 : vc.view.bounds.width - 4
            XCTAssertFalse(vc.edgeSwipeCanBegin(from: edge, at: CGPoint(x: x, y: frame.maxY - 4)))
            XCTAssertTrue(vc.edgeSwipeCanBegin(from: edge, at: CGPoint(x: x, y: frame.maxY + 40)))
        }
    }

    func testEdgeSwipesWaitOutTheCelebration() {
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        vc.redrawTable()
        let below = CGPoint(x: 4, y: (vc.cardsNearest(.left) + vc.cardsNearest(.right)).map(\.maxY).max()! + 40)
        XCTAssertTrue(vc.edgeSwipeCanBegin(from: .left, at: below))
        restoreWonTable(vc)
        vc.finishTurn()
        XCTAssertFalse(vc.edgeSwipeCanBegin(from: .left, at: below))
        XCTAssertFalse(vc.edgeSwipeCanBegin(from: .right, at: below))
    }

    // MARK: Winnable Deals Only

    // Each list New Game deals from, with the name of the Android app's copy
    let winnableLists: [(Dealing, Variant, Int, String)] = [
        (.theory, .suze, 1, "theory"), (.cunning, .suze, 1, "cunning"),
        (.theory, .klondike, 1, "klondike1_theory"), (.cunning, .klondike, 1, "klondike1_cunning"),
        (.theory, .klondike, 3, "klondike3_theory"), (.cunning, .klondike, 3, "klondike3_cunning"),
    ]

    func testWinnableDealsAreTheAndroidAppsAndWholeDecks() throws {
        for (dealing, variant, draw, kind) in self.winnableLists {
            let lines = try XCTUnwrap(dealing.deals(for: variant, draw: draw)).lines
            XCTAssertGreaterThan(lines.count, 500, kind)
            for line in lines {
                XCTAssertEqual(Set(WinnableDeals.decode(line)).count, 52, line)
            }
            // The Android app plays them through with the solver's moves (WinnableDealsTest), so both apps need the same lists
            let android = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("android/app/src/main/res/raw/deals_\(kind).txt")
            XCTAssertEqual(WinnableDeals(text: try String(contentsOf: android, encoding: .utf8)).lines, lines)
        }
        XCTAssertNil(Dealing.random.deals())
        XCTAssertNil(Dealing.theory.deals(for: .spider))
        XCTAssertNil(Dealing.cunning.deals(for: .freeCell))
    }

    // The moves scripts/winnable-deals.py won the first Klondike deals of each list with win them under the app's rules,
    // with their suits swapped as New Game may deal them (the Android app does the same with Suze's, WinnableDealsTest)
    func testKlondikesWinnableDealsWinWithTheFoundMoves() throws {
        for (dealing, variant, draw, kind) in self.winnableLists where variant == .klondike {
            let lines = try XCTUnwrap(dealing.deals(for: variant, draw: draw)).lines
            let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("android/app/src/test/resources/solutions_\(kind).txt")
            let solutions = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init)
            XCTAssertEqual(solutions.count, 100, kind)
            for (i, solution) in solutions.enumerated() {
                let parts = solution.components(separatedBy: " | ")
                let ids = parts[0].split(separator: " ").compactMap { Int($0) }
                XCTAssertEqual(String(ids.map { WinnableDeals.letters[$0] }), lines[i])
                for swap in [0, i % 8] {
                    let relabel = { (id: Int) in PlayingCard(id: WinnableDeals.relabel(id, shift: 0, swap: swap)) }
                    var table = Table.klondike(ids.map(relabel), draw: draw)
                    for move in parts[1].split(separator: " ").map(String.init) {
                        if move == "D" {
                            table = table.dealt()
                            continue
                        }
                        let halves = move.components(separatedBy: ">")
                        let card = relabel(Int(halves[0])!)
                        let from = try XCTUnwrap(table.spot(of: card), "\(kind) deal \(i), \(move)")
                        let index = try XCTUnwrap(table.cards(from).firstIndex(of: card))
                        let to = halves[1] == "U" ? table.upperSpots.first { table.canMove(from, index, to: $0) } : Spot.lower(Int(halves[1].dropFirst())!)
                        guard let to, table.canMove(from, index, to: to) else {
                            XCTFail("\(kind) deal \(i), swap \(swap): \(move) isn't allowed")
                            break
                        }
                        table = table.move(from, index, to: to)
                    }
                    XCTAssertTrue(table.isWon, "\(kind) deal \(i), swap \(swap)")
                }
            }
        }
    }

    func testRelabellingMatchesTheAndroidApp() {
        // The Ace of Clubs, a rank higher and swapped to red, is the Two of Diamonds
        XCTAssertEqual(WinnableDeals.relabel(0, shift: 1, swap: 4), 14)
        // The King of Hearts, round to an Ace and swapped with Diamonds
        XCTAssertEqual(WinnableDeals.relabel(38, shift: 1, swap: 2), 13)
        for swap in 0..<8 {
            for shift in 0..<13 {
                XCTAssertEqual(Set((0..<52).map { WinnableDeals.relabel($0, shift: shift, swap: swap) }).count, 52)
            }
        }
    }

    func testNewGameDealsAWinnableDealWhenAsked() {
        XCTAssertEqual(vc.dealing, .random, "deals are random on a fresh install")
        for dealing in [Dealing.theory, .cunning] {
            vc.dealing = dealing
            vc.startNewGameWithSender(sender: vc)
            let dealt = tags(vc.fub) + tags(vc.suitStacks[0]) + tags(vc.deck) + vc.cardStacks.flatMap(tags)
            // Undoing each way a line could have been turned and swapped should give one of the lines
            let lines = Set(dealing.deals()!.lines)
            let found = (0..<13).contains { shift in
                (0..<8).contains { swap in
                    var undo = [Int: Int]()
                    for tag in 0..<52 {
                        undo[WinnableDeals.relabel(tag, shift: shift, swap: swap)] = tag
                    }
                    return lines.contains(String(dealt.map { WinnableDeals.letters[undo[$0]!] }))
                }
            }
            XCTAssertTrue(found, dealing.title)
        }
    }

    func testKlondikeDealsAWinnableDealWhenAsked() throws {
        vc.switchGame(to: .klondike)
        for draw in [1, 3] {
            vc.klondikeDraw = draw
            for dealing in [Dealing.theory, .cunning] {
                vc.dealing = dealing
                vc.startNewGameWithSender(sender: vc)
                let table = vc.table()
                XCTAssertEqual(table.draw, draw)
                let lines = Set(try XCTUnwrap(dealing.deals(for: .klondike, draw: draw)).lines)
                // Its suits may be swapped about, but not its ranks turned
                let found = (0..<8).contains { swap in
                    var undo = [Int: Int]()
                    for tag in 0..<52 {
                        undo[WinnableDeals.relabel(tag, shift: 0, swap: swap)] = tag
                    }
                    return lines.contains(String((table.lower.joined() + table.deck).map { WinnableDeals.letters[undo[$0.id]!] }))
                }
                XCTAssertTrue(found, "\(dealing.title), draw \(draw)")
            }
        }
        // The menu offers it in Klondike, as in Suze, but not the other games
        XCTAssertTrue(Dealing.offered(in: .klondike))
        XCTAssertFalse(Dealing.offered(in: .spider))
        XCTAssertFalse(Dealing.offered(in: .freeCell))
    }

    func testRulesTextIsNumberedWithoutAsterisks() {
        let text = HowToPlayViewController.rulesText().string
        XCTAssertFalse(text.contains("*"))
        XCTAssertEqual(text.components(separatedBy: "\n").count, HowToPlayViewController.rules.count)
        XCTAssertTrue(text.hasPrefix("1.\t"))
    }

    func testHowToPlayShowsEachGamesNameAndHistoryAboveItsRules() {
        for variant in Variant.allCases {
            let text = HowToPlayViewController.pageText(for: variant).string
            XCTAssertTrue(text.hasPrefix(variant.title + "\n" + HowToPlayViewController.history(for: variant) + "\nRules\n1.\t"), variant.title)
            XCTAssertTrue(text.hasSuffix(HowToPlayViewController.rulesText(for: variant).string), variant.title)
        }
        // It starts on the game being played, and the picker switches it
        UserDefaults.standard.set(Variant.spider.rawValue, forKey: ViewController.variantKey)
        let page = HowToPlayViewController()
        page.loadViewIfNeeded()
        XCTAssertEqual(page.picker.selectedSegmentIndex, Variant.allCases.firstIndex(of: .spider))
        XCTAssertTrue(page.textView.text.hasPrefix("Spider\n"))
        page.picker.selectedSegmentIndex = 1
        page.picker.sendActions(for: .valueChanged)
        XCTAssertTrue(page.textView.text.hasPrefix("Klondike\n"))
    }

    func testRestoreRejectsInvalidBoard() throws {
        var board = ViewController.SavedGame.Board(fub: tags(vc.fub), deck: tags(vc.deck), deal: tags(vc.deal),
                                                   suitStacks: vc.suitStacks.map(tags), cardStacks: vc.cardStacks.map(tags))
        board.deck[0] = board.deck[1]  // duplicate card

        let restored = try self.makeViewController()
        XCTAssertFalse(restored.restoreBoard(board, suitStackStarter: 1))
        XCTAssertNil(restored.fub)
        XCTAssertTrue(restored.suitStacks.isEmpty)
    }

    // MARK: Unlimited Undo

    func testWithoutUnlimitedUndoOnlyTheLastTurnCanBeUndone() {
        let start = allStacks(vc).map(tags)
        vc.tapDeck()
        let afterOne = allStacks(vc).map(tags)
        vc.tapDeck()
        vc.undoMove(self)
        XCTAssertEqual(allStacks(vc).map(tags), afterOne)
        XCTAssertFalse(vc.canUndo, "only one undo")
        XCTAssertNotEqual(allStacks(vc).map(tags), start)
    }

    func testUnlimitedUndoStepsBackEveryTurn() {
        vc.hasUnlimitedUndo = true
        XCTAssertFalse(vc.canUndo, "nothing to undo yet")
        var tables = [allStacks(vc).map(tags)]
        for _ in 0..<4 {
            vc.tapDeck()
            vc.finishTurn()
            tables.append(allStacks(vc).map(tags))
        }
        for table in tables.dropLast().reversed() {
            XCTAssertTrue(vc.canUndo)
            vc.undoMove(self)
            XCTAssertEqual(allStacks(vc).map(tags), table)
        }
        XCTAssertFalse(vc.canUndo, "back to the start")
    }

    // The app can be closed while it's in the background, and the game is put back from its save
    func testUnlimitedUndoReachesTheStartOfTheGameAfterTheAppIsClosed() {
        vc.hasUnlimitedUndo = true
        var tables = [allStacks(vc).map(tags)]
        for _ in 0..<4 {
            vc.tapDeck()
            vc.finishTurn()
            tables.append(allStacks(vc).map(tags))
        }
        vc.saveGame()
        vc.clearTable()
        vc.undoHistory.removeAll()
        vc.loadGame()
        vc.redrawTable()
        XCTAssertEqual(allStacks(vc).map(tags), tables.last)
        for table in tables.dropLast().reversed() {
            XCTAssertTrue(vc.canUndo)
            vc.undoMove(self)
            XCTAssertEqual(allStacks(vc).map(tags), table)
        }
        XCTAssertFalse(vc.canUndo, "back to the start")

        // Nor does playing another game and coming back lose the turns
        vc.tapDeck()
        vc.finishTurn()
        vc.switchGame(to: .klondike)
        vc.switchGame(to: .suze)
        XCTAssertTrue(vc.canUndo)
        vc.undoMove(self)
        XCTAssertEqual(allStacks(vc).map(tags), tables.first)
    }

    func testUnlimitedUndoTakesBackAutoMovesWithTheTurn() throws {
        setUpBoard(lower: deadLowerStacks(), deal: [take(4, .Hearts)], fub: [take(1, .Clubs)])
        // Snapshots are of whole games, so the rest of the cards go in the deck
        let placed = Set(allStacks(vc).flatMap(tags))
        for card in vc.viewTagToCard.values.compactMap({ $0 }).filter({ !placed.contains($0.view.tag) }).sorted(by: { $0.view.tag < $1.view.tag }) {
            card.cardParent = nil
            vc.deck!.addCard(toadd: card)
            vc.viewTagToStack[card.view.tag] = vc.deck
        }
        vc.score = 10
        vc.autoMoves = true
        vc.hasUnlimitedUndo = true
        let before = allStacks(vc).map(tags)
        vc.performMove(card: try XCTUnwrap(vc.deal!.cards.last), from: vc.deal!, to: vc.cardStacks[0]!)
        vc.finishTurn()
        waitUntil { self.vc.suitStacks.map { $0!.cards.count }.reduce(0, +) == 1 }
        XCTAssertTrue(vc.canUndo, "auto moves don't use up the undo")
        vc.undoMove(self)
        XCTAssertEqual(allStacks(vc).map(tags), before)
        XCTAssertEqual(vc.score, 10, "the ace's money is taken back too")
    }

    func testUnlimitedUndoBringsBackTheLastGameOnlyRightAfterNewGame() {
        vc.hasUnlimitedUndo = true
        vc.tapDeck()
        let beforeNewGame = allStacks(vc).map(tags)
        vc.startNewGameWithSender(sender: self)
        vc.undoMove(self)
        XCTAssertEqual(allStacks(vc).map(tags), beforeNewGame)
        XCTAssertEqual(vc.losses, 0, "the loss New Game cost is taken back")
        XCTAssertEqual(vc.score, -45)
        XCTAssertTrue(vc.canUndo, "and the turns before it")

        // Once the new game is under way, undo stops at its start
        vc.startNewGameWithSender(sender: self)
        let newGame = allStacks(vc).map(tags)
        vc.tapDeck()
        vc.undoMove(self)
        XCTAssertEqual(allStacks(vc).map(tags), newGame)
        XCTAssertFalse(vc.canUndo)
        XCTAssertEqual(vc.losses, 1)
    }

    func testWinningEndsUnlimitedUndo() {
        vc.hasUnlimitedUndo = true
        vc.tapDeck()
        XCTAssertTrue(vc.canUndo)
        vc.runVictory()
        XCTAssertFalse(vc.canUndo)
        vc.startNewGameWithSender(sender: self)
        XCTAssertFalse(vc.canUndo, "a won game can't be brought back")
    }

    func testBuyingUnlimitedUndoTurnsItOn() async throws {
        let session = try SKTestSession(configurationFileNamed: "Products")
        session.disableDialogs = true
        session.clearTransactions()
        let store = UndoStore()
        // The test session can take a moment to start serving its products
        var loaded = await store.loadProduct()
        for _ in 0..<20 where loaded == nil {
            try await Task.sleep(for: .milliseconds(100))
            loaded = await store.loadProduct()
        }
        let product = try XCTUnwrap(loaded)
        XCTAssertEqual(product.displayName, "Unlimited Undo")
        XCTAssertFalse(store.isPurchased)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first)
        let outcome = await store.purchase(confirmIn: scene)
        XCTAssertEqual(outcome, .purchased)
        XCTAssertTrue(store.isPurchased)

        // A refund turns it off again
        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: UInt(transaction.identifier))
        // The refund can take a moment to reach the entitlements
        for _ in 0..<50 where store.isPurchased {
            await store.refresh()
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertFalse(store.isPurchased)
    }

    func testTheMenuOffersUnlimitedUndoUntilItsBought() throws {
        func titles() throws -> [String] {
            let menu = try XCTUnwrap(vc.menuButton.menu)
            let section = try XCTUnwrap(menu.children.compactMap { $0 as? UIMenu }.first { $0.children.contains { $0.title == "Unlimited Undo" } })
            return section.children.map { $0.title }
        }
        XCTAssertEqual(try titles(), ["Unlimited Undo", "Restore Purchase"])
        vc.hasUnlimitedUndo = true
        XCTAssertEqual(try titles(), ["Unlimited Undo"])
    }

    // On iPad too, where it once seemed not to take
    func testALongPressOnTheScoreShowsTheDebugMenusAlert() throws {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = vc.navigationController
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        let chalk = vc.chalkLine
        XCTAssertTrue(window.hitTest(chalk.convert(CGPoint(x: chalk.bounds.midX, y: chalk.bounds.midY), to: window), with: nil) === chalk,
                      "nothing covers the score")
        let press = try XCTUnwrap(chalk.gestureRecognizers?.compactMap { $0 as? UILongPressGestureRecognizer }.first)
        XCTAssertTrue(press.isEnabled)
        press.state = .began
        vc.scorePressed(press)
        let alert = try XCTUnwrap(vc.presentedViewController as? UIAlertController)
        XCTAssertEqual(alert.title, "Debug Menu")
        alert.dismiss(animated: false)
        window.isHidden = true
    }
}

// MARK: - The other games

extension Suze_SolitaireTests {

    // A Klondike, FreeCell or Spider game on the view controller's table
    func switchTo(_ variant: Variant, suits: Int = 4) {
        vc.spiderSuits = suits
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        vc.switchGame(to: variant)
    }

    func testEachGameDealsItsOwnTable() {
        for variant in [Variant.klondike, .freeCell, .spider] {
            switchTo(variant, suits: 2)
            let table = vc.table()
            XCTAssertEqual(table.variant, variant)
            XCTAssertTrue(table.isValid, variant.title)
            XCTAssertEqual(vc.cardStacks.count, variant == .klondike ? 7 : variant == .freeCell ? 8 : 10)
            XCTAssertEqual(vc.cells.count, variant == .freeCell ? 4 : 0)
            XCTAssertNil(vc.fub)
            XCTAssertEqual(vc.deck == nil, variant == .freeCell)
            // Face-down cards show their backs, and only the top of each column is face up to start with
            for case let stack? in vc.cardStacks {
                for (i, card) in stack.cards.enumerated() {
                    XCTAssertEqual(card.view.image === card.backImage, i < stack.hidden)
                }
            }
            vc.redrawTable()
            // Every stack is on the screen, in its row
            for stack in vc.allStacks {
                XCTAssertGreaterThanOrEqual(stack.view.frame.minX, 0, variant.title)
                XCTAssertLessThanOrEqual(stack.view.frame.maxX, 390, variant.title)
            }
            XCTAssertLessThan(vc.suitStacks[0]!.view.frame.maxY, vc.cardStacks[0]!.view.frame.minY)
        }
    }

    func testSwitchingGamesPicksUpWhereEachWasLeft() {
        let suze = vc.table()
        vc.score = 120
        switchTo(.klondike)
        let klondike = vc.table()
        XCTAssertEqual(vc.score, 0, "only Suze plays for money")
        vc.tapDeck()
        let dealt = vc.table()
        XCTAssertNotEqual(dealt, klondike)
        vc.switchGame(to: .suze)
        XCTAssertEqual(vc.table(), suze)
        XCTAssertEqual(vc.score, 120)
        vc.switchGame(to: .klondike)
        XCTAssertEqual(vc.table(), dealt)
        XCTAssertEqual(ViewController.savedVariant, .klondike)
    }

    func testAFaceDownCardTurnsOverOnceUncovered() {
        switchTo(.klondike)
        // A table where the Ace of Spades sits on six face-down cards, ready to go up
        var table = vc.table()
        let ace = PlayingCard.of(1, 3)
        let from = table.spot(of: ace)!
        table = table.with(from, table.cards(from).filter { $0 != ace }).settled()
        let column = Spot.lower(6)
        let under = Array(table.cards(column).prefix(6))
        let rest = Array(table.cards(column).dropFirst(6))
        table = table.with(column, under + [ace]).with(.deck, table.deck + rest)
        table.hidden[6] = 6
        XCTAssertTrue(table.isValid)
        vc.clearTable()
        vc.build(table)
        vc.redrawTable()
        let stack = vc.cardStacks[6]!
        XCTAssertTrue(vc.putUp(card: stack.cards.last!, from: stack))
        XCTAssertEqual(stack.hidden, 5)
        XCTAssertTrue(stack.cards.last!.faceUp)
        XCTAssertTrue(stack.cards.last!.view.image === stack.cards.last!.faceImage)
        XCTAssertTrue(vc.table().isValid)
    }

    func testSpiderDealsARowAndPutsUpAFinishedRun() {
        switchTo(.spider, suits: 1)
        let before = vc.table()
        vc.tapDeck()
        XCTAssertEqual(vc.table().lower.map { $0.count }, before.lower.map { $0.count + 1 })
        XCTAssertEqual(vc.deck!.cards.count, 40)
        // Undo takes the deal back
        vc.undoMove(vc)
        XCTAssertEqual(vc.table(), before)
        // A King to Two of Spades with the Ace beside it: moving the Ace on finishes the run, which goes up
        let run = (2...13).reversed().map { PlayingCard.of($0, 3, copy: 0) }
        let ace = PlayingCard.of(1, 3, copy: 0)
        var pool = Table.spiderDeck(suits: 1).filter { !run.contains($0) && $0 != ace }
        var lower = [run, Array(pool.prefix(4)) + [ace]]
        pool.removeFirst(4)
        for _ in 2..<10 {
            lower.append(Array(pool.prefix(5)))
            pool.removeFirst(5)
        }
        let table = Table(blind: [], deck: pool, deal: [], upper: Array(repeating: [], count: 8), lower: lower, starter: 1,
                          variant: .spider, hidden: [0] + lower.dropFirst().map { $0.count - 1 }, suits: 1)
        XCTAssertTrue(table.isValid)
        vc.clearTable()
        vc.build(table)
        let lower1 = vc.cardStacks[1]!
        vc.activeCard = lower1.cards.last!
        XCTAssertTrue(vc.acceptCardMove(sourceStack: lower1, destinationStack: vc.cardStacks[0]!, onTopOfCard: nil))
        vc.performMove(card: lower1.cards.last!, from: lower1, to: vc.cardStacks[0]!)
        XCTAssertTrue(vc.cardStacks[0]!.cards.isEmpty)
        XCTAssertEqual(vc.suitStacks[0]!.cards.count, 13)
        XCTAssertTrue(vc.table().isValid)
    }

    func testKlondikeDealsOneOrThreeAsPicked() throws {
        switchTo(.klondike)
        vc.tapDeck()
        XCTAssertEqual(vc.deal!.cards.count, 1)
        // Draw Three from the next new game
        vc.klondikeDraw = 3
        XCTAssertEqual(vc.deal!.cards.count, 1)
        vc.startNewGameWithSender(sender: vc)
        let top3 = Array(vc.table().deck.suffix(3))
        vc.tapDeck()
        XCTAssertEqual(vc.table().deal, top3.reversed())
        // It's saved with the game
        vc.saveGame()
        let restored = try self.makeViewController()
        restored.view.frame = vc.view.frame
        restored.loadGame()
        XCTAssertEqual(restored.table().draw, 3)
        XCTAssertEqual(restored.table(), vc.table())
    }

    func testFreeCellMovesRunsOnlyAsFarAsItsCellsCarry() {
        switchTo(.freeCell)
        let table = vc.table()
        for spot in table.lowerSpots {
            for i in table.cards(spot).indices.dropLast() where table.isRun(spot, i) {
                // A run longer than the free cells could carry can't move
                let length = table.cards(spot).count - i
                for to in table.lowerSpots where table.accepts(table.cards(spot)[i], from: .lower, to: to) {
                    XCTAssertEqual(table.canMove(spot, i, to: to), length <= table.freeCellCapacity(to: to))
                }
            }
        }
        // Any top card to a free cell
        let cell = vc.cells[0]
        let lower = vc.cardStacks[0]!
        vc.activeCard = lower.cards.last!
        XCTAssertTrue(vc.acceptCardMove(sourceStack: lower, destinationStack: cell, onTopOfCard: nil))
        vc.performMove(card: lower.cards.last!, from: lower, to: cell)
        XCTAssertEqual(cell.cards.count, 1)
        XCTAssertTrue(vc.table().isValid)
    }

    // A FreeCell table with the five from the Jack of Hearts down in the first column and the Queen of Clubs alone in the
    // second, every other card in the third to eighth, and the free cells empty
    private func freeCellWithARun() -> Table {
        let run = cards("JH 10S 9H 8S 7H"), queen = cards("QC")
        let rest = PlayingCard.all.filter { !(run + queen).contains($0) }
        let columns = stride(from: 0, to: rest.count, by: 8).map { Array(rest[$0..<min($0 + 8, rest.count)]) }
        return Table(blind: [], deck: [], deal: [], upper: Array(repeating: [], count: 4),
                     lower: [run, queen] + columns + Array(repeating: [], count: 6 - columns.count), starter: 1, variant: .freeCell,
                     cells: Array(repeating: [], count: 4), hidden: Array(repeating: 0, count: 8))
    }

    // The same as the Android app's PatienceTest
    func testFreeCellCarriesARunACardAtATimeThroughTheCellsAndEmptyColumns() {
        // The five from the Jack down: four to the cells, the Jack across, then the four back onto it, last in first out
        let open = freeCellWithARun()
        XCTAssertTrue(open.isValid)
        XCTAssertEqual(open.freeCellSteps(Move(from: .lower(0), index: 0, to: .lower(1))),
                       (0..<4).map { Move(from: .lower(0), index: 4 - $0, to: .cell($0)) } + [Move(from: .lower(0), index: 0, to: .lower(1))] +
                       (0..<4).reversed().map { Move(from: .cell($0), index: 0, to: .lower(1)) })

        // In dealt games played a while, every run that moves together goes the same way a card at a time, each move one
        // the rules allow, and through empty columns as well as cells
        var throughColumns = 0
        var generator = SeededGenerator(seed: 1)
        for _ in 0..<150 {
            var table = Table.deal(.freeCell, using: &generator)
            for _ in 0..<Int.random(in: 10..<120, using: &generator) {
                let moves = table.candidateMoves()
                guard !moves.isEmpty else {
                    break
                }
                for move in moves where table.cards(move.from).count - move.index > 1 {
                    var stepped = table
                    for step in table.freeCellSteps(move) {
                        XCTAssertEqual(step.index, stepped.cards(step.from).count - 1)
                        XCTAssertTrue(stepped.canMove(step.from, step.index, to: step.to), "\(step) in \(move)")
                        if step.to.pile == .lower && step.to != move.to {
                            throughColumns += 1
                        }
                        stepped = stepped.move(step)
                    }
                    XCTAssertEqual(stepped, table.move(move))
                }
                table = table.move(moves[Int.random(in: 0..<moves.count, using: &generator)])
            }
        }
        XCTAssertGreaterThan(throughColumns, 0)
        // Anything else is just itself
        let klondike = Table.deal(.klondike)
        let move = Move(from: .lower(0), index: 0, to: .lower(1))
        XCTAssertEqual(klondike.freeCellSteps(move), [move])
    }

    // A FreeCell run dragged onto a column goes there at once by the rules, while each card is seen going back to its
    // column, then through the free cells to its new place, and Auto Moves waits for it
    func testTheFreeCellSolverWinsDealtGamesWithMovesTheRulesAllow() {
        var generator = SeededGenerator(seed: 2)
        var won = 0
        for _ in 0..<40 {
            var table = Table.deal(.freeCell, using: &generator)
            guard case .win(let moves) = FreeCellSolver(table).solve() else {
                continue
            }
            won += 1
            for move in moves {
                XCTAssertTrue(table.canMove(move.from, move.index, to: move.to), "\(move)")
                table = table.move(move)
            }
            XCTAssertTrue(table.isWon)
        }
        XCTAssertGreaterThanOrEqual(won, 39)

        // A game that's lost: the Kings fill the free cells, and Queens and Tens top the columns, so nothing can move
        let kings = (0..<4).map { PlayingCard.of(13, $0) }
        let tops = (0..<4).map { PlayingCard.of(12, $0) } + (0..<4).map { PlayingCard.of(10, $0) }
        let rest = PlayingCard.all.filter { !kings.contains($0) && !tops.contains($0) }
        let lost = Table(blind: [], deck: [], deal: [], upper: Array(repeating: [], count: 4),
                         lower: (0..<8).map { Array(rest[$0 * 5..<$0 * 5 + 5]) + [tops[$0]] }, starter: 1, variant: .freeCell,
                         cells: kings.map { [$0] }, hidden: Array(repeating: 0, count: 8))
        XCTAssertTrue(lost.isValid)
        XCTAssertEqual(FreeCellSolver(lost).solve(limit: 2000), .lost)
    }

    // Putting the Six of Clubs up too soon leaves the Five of Diamonds nowhere to go, and the game lost
    private func freeCellOneMoveFromLost() -> (table: Table, losing: Move) {
        let table = Table(blind: [], deck: [], deal: [],
                          upper: [cards("AH 2H 3H 4H 5H 6H"), cards("AS 2S 3S 4S 5S 6S 7S 8S"), cards("AC 2C 3C 4C 5C"), []],
                          lower: [cards("5D"), cards("JC 10D"), cards("JD 10S 9H"), cards("AD 10C 7H QS"), cards("8C 7D 6C"),
                                  cards("KD QC JH"), cards("9C QD 8H KH KS QH JS 10H 9S 8D 7C 6D"), cards("9D")],
                          starter: 1, variant: .freeCell, cells: [cards("3D"), cards("2D"), cards("4D"), cards("KC")],
                          hidden: Array(repeating: 0, count: 8))
        return (table, Move(from: .lower(4), index: 2, to: .upper(2)))
    }

    func testHintSaysWhenFreeCellCantBeWonAndUndoGoesBackToWhereItCould() throws {
        let (table, losing) = freeCellOneMoveFromLost()
        XCTAssertTrue(table.isValid)
        guard case .moves = table.hint() else {
            return XCTFail("no winning hint")
        }
        let lost = table.move(losing)
        XCTAssertEqual(FreeCellSolver(lost).solve(), .lost)
        XCTAssertEqual(lost.hint(), .cantWin)

        switchTo(.freeCell)
        vc.hasUnlimitedUndo = true
        vc.clearTable()
        vc.build(table)
        vc.redrawTable()
        vc.undoHistory.removeAll()
        let (card, from, to) = try XCTUnwrap(vc.stackMove(losing))
        vc.performMove(card: card, from: from, to: to)
        XCTAssertEqual(vc.table(), lost)
        vc.showHint()
        XCTAssertEqual(vc.noMovesBanner?.accessibilityIdentifier, "Can't be won from here")
        // Undo goes back to where it could still be won, and the banner goes
        XCTAssertEqual(vc.turnsBackToAWin(), 1)
        vc.undoTurns(1)
        XCTAssertEqual(vc.table(), table)
        XCTAssertNil(vc.noMovesBanner)

        // With nothing to take back, there's only a new game
        vc.clearTable()
        vc.build(lost)
        vc.redrawTable()
        vc.undoHistory.removeAll()
        XCTAssertNil(vc.turnsBackToAWin())
    }

    func testFreeCellHintsLeadToAWin() throws {
        var generator = SeededGenerator(seed: 3)
        var table = Table.deal(.freeCell, using: &generator)
        guard case .moves(let moves)? = table.hint() else {
            return XCTFail("no hint")
        }
        XCTAssertEqual(table.hint(), .moves(try XCTUnwrap({ if case .win(let m) = FreeCellSolver(table).solve() { return m }; return nil }())))
        for move in moves {
            table = table.move(move)
        }
        XCTAssertTrue(table.isWon)
    }

    func testAFreeCellRunIsSeenGoingThroughTheFreeCells() throws {
        switchTo(.freeCell)
        let table = freeCellWithARun()
        vc.clearTable()
        vc.build(table)
        vc.redrawTable()
        let from = vc.cardStacks[0]!, to = vc.cardStacks[1]!
        let run = from.cards
        let cellCenter = vc.view.convert(vc.cells[0].view.bounds, from: vc.cells[0].view)
        let homes = run.map { vc.view.convert($0.view.center, from: $0.view.superview) }
        // Dragged there and let go
        let start = vc.view.convert(CGPoint(x: run[0].view.bounds.midX, y: 10), from: run[0].view)
        let queen = to.cards[0].view
        let end = vc.view.convert(CGPoint(x: queen.bounds.midX, y: queen.bounds.height * 0.6), from: queen)
        vc.beginTouch(at: start, on: run[0].view)
        vc.activeCard?.setPos(point: CGPoint(x: end.x - CGFloat(vc.xCap), y: end.y - CGFloat(vc.yCap)))
        vc.endTouch(at: end)
        XCTAssertEqual(vc.table(), table.move(Move(from: .lower(0), index: 0, to: .lower(1))))
        XCTAssertGreaterThan(vc.passageTimeLeft, 1)
        for (card, home) in zip(run, homes) {
            let animation = try XCTUnwrap(card.view.layer.animation(forKey: "position") as? CAKeyframeAnimation)
            // Back in its column at once, not from where it was let go, then each of the nine steps
            XCTAssertEqual(animation.values?.count, 10)
            let first = vc.view.convert(try XCTUnwrap(animation.values?.first as? NSValue).cgPointValue, from: card.view.superview)
            XCTAssertEqual(first.x, home.x, accuracy: 1)
            XCTAssertEqual(first.y, home.y, accuracy: 1)
            XCTAssertEqual((animation.values?.last as? NSValue)?.cgPointValue, card.view.layer.position)
        }
        // The Seven of Hearts, on top, goes first, to the first free cell
        let seven = try XCTUnwrap(run.last).view
        let stop = try XCTUnwrap((seven.layer.animation(forKey: "position") as? CAKeyframeAnimation)?.values?[1] as? NSValue).cgPointValue
        let center = vc.view.convert(stop, from: seven.superview)
        XCTAssertEqual(center.x, cellCenter.midX, accuracy: 1)
        XCTAssertEqual(center.y, cellCenter.midY, accuracy: 1)

        // Other moves slide as before
        let single = vc.cardStacks[2]!
        vc.performMove(card: single.cards.last!, from: single, to: vc.cells[0])
        XCTAssertFalse(vc.cells[0].cards.last!.view.layer.animation(forKey: "position") is CAKeyframeAnimation)
    }

    func testEachGameSavesAndComesBack() throws {
        for variant in [Variant.klondike, .freeCell, .spider] {
            switchTo(variant, suits: 2)
            if vc.table().canDeal {
                vc.tapDeck()
            }
            let table = vc.table()
            vc.saveGame()
            let restored = try self.makeViewController()
            restored.view.frame = vc.view.frame
            restored.loadGame()
            XCTAssertEqual(restored.variant, variant)
            XCTAssertEqual(restored.table(), table, variant.title)
        }
        // Suze's save is as it always was, with no game named
        vc.switchGame(to: .suze)
        vc.saveGame()
        let json = try String(contentsOf: ViewController.savedGameURL, encoding: .utf8)
        XCTAssertFalse(json.contains("\"variant\""))
    }

    func testAWonGameOfAnotherKindPaysNothing() {
        switchTo(.freeCell)
        vc.winNow()
        XCTAssertTrue(vc.justWon)
        XCTAssertEqual(vc.wins, 1)
        XCTAssertEqual(vc.score, 0)
        vc.startNewGameWithSender(sender: vc)
        XCTAssertEqual(vc.score, 0)
        XCTAssertEqual(vc.table().variant, .freeCell)
    }

    // Plays thousands of moves picked at random by the Swift rules, checking every card stays in play, as the Android
    // app's PatienceTest does with its rules
    func testRandomPlayKeepsEveryTableValid() {
        var generator = SeededGenerator(seed: 11)
        for variant in [Variant.klondike, .freeCell, .spider] {
            for game in 0..<10 {
                var table = Table.deal(variant, suits: [1, 2, 4][game % 3], draw: [1, 3][game % 2], using: &generator)
                for _ in 0..<200 {
                    let moves = table.spots.flatMap { from in
                        table.cards(from).indices.flatMap { i in table.spots.filter { table.canMove(from, i, to: $0) }.map { Move(from: from, index: i, to: $0) } }
                    }
                    if let hint = table.findMove() {
                        XCTAssertTrue(table.canMove(hint.from, hint.index, to: hint.to), "\(variant) hint \(hint)")
                    }
                    if let move = moves.randomElement(using: &generator), Int.random(in: 0..<4, using: &generator) != 0 {
                        table = table.move(move)
                    }
                    else {
                        table = table.dealt()
                    }
                    XCTAssertTrue(table.isValid, "\(variant)")
                    _ = table.playState()
                }
            }
        }
    }

    // Cards written as "10C 8D AS", suits counted as the views' tags are (Clubs, Diamonds, Hearts, then Spades)
    private func cards(_ text: String) -> [PlayingCard] {
        text.split(separator: " ").map { word in
            let rank = ["A": 1, "J": 11, "Q": 12, "K": 13][String(word.dropLast())] ?? Int(word.dropLast())!
            return PlayingCard.of(rank, Array("CDHS").firstIndex(of: word.last!)!)
        }
    }

    // A lost Klondike game, from a player's screenshot: the deck gone through, only the 9 of Diamonds in the deal, and the
    // cards that could get anywhere face down under runs with no red Queen or empty column to go to.  Its runs can be
    // shuffled about, but Hint doesn't, and it's No moves left at once (the Android app's tests have the same table).
    func testHintDoesntShuffleCardsAboutWhenNothingGetsFurther() {
        let table = Table(blind: [], deck: [], deal: cards("9D"), upper: [cards("AS 2S 3S 4S"), cards("AD"), cards("AH 2H 3H 4H 5H 6H"), cards("AC")],
                          lower: [cards("KD QS"), cards("KS"), cards("7H 6S 5D 4C 3D"), cards("5S 8S JS 10D 9S 8D 7S"), cards("KC"),
                                  cards("KH QC JD 10C 9H 8C 7D 6C"), cards("10S JH QH 2D QD 2C JC 10H 9C 8H 7C 6D 5C 4D 3C")],
                          starter: 1, variant: .klondike, hidden: [0, 0, 0, 2, 0, 0, 6])
        XCTAssertTrue(table.isValid)
        XCTAssertFalse(table.candidateMoves().isEmpty)
        XCTAssertFalse(table.canGetFurther())
        XCTAssertNil(table.hint())
        XCTAssertEqual(table.playState(), .stuck)
    }

    // A game where no single move got anywhere, though moving the 9 of Hearts to the free cell lets the 5 of Clubs onto the
    // 6 of Diamonds and the 3 of Clubs go up (the Android app's tests have the same table)
    func testHintLooksAFewMovesAheadWhenNoOneMoveGetsAnywhere() {
        let table = Table(blind: [], deck: [], deal: [], upper: [cards("AH"), cards("AD 2D"), cards("AC 2C"), []],
                          lower: [cards("AS 7D 7S 8C 10S 2S"), cards("JH 10H 5S 6S 8S 4D KS QD JC 10D"), cards("JS QH 4S 7H"),
                                  cards("JD 6H 8H 3H 3D 6C 7C 6D"), cards("4H 3S"), cards("2H QS KC 3C 5C 9H"), cards("9S 5H 9C 5D 9D"),
                                  cards("KD KH QC")],
                          starter: 1, variant: .freeCell, cells: [cards("10C"), cards("8D"), cards("4C"), []], hidden: Array(repeating: 0, count: 8))
        XCTAssertTrue(table.isValid)
        XCTAssertNil(table.findMove())
        // As Hint does when the solver gives up
        guard let moves = table.plan() else {
            return XCTFail("no plan")
        }
        XCTAssertEqual(moves.first, Move(from: .lower(5), index: 5, to: .cell(3)))
        let after = moves.reduce(table) { table, move in
            XCTAssertTrue(table.canMove(move.from, move.index, to: move.to))
            return table.move(move)
        }
        XCTAssertEqual(after.upper.joined().count, table.upper.joined().count + 1)
        XCTAssertEqual(table.playState(), .canPlay)
        // Hint itself, in FreeCell, gives the moves that win
        guard case .moves(let winning) = table.hint() else {
            return XCTFail("no hint")
        }
        XCTAssertTrue(winning.reduce(table) { $0.move($1) }.isWon)
    }

    // Following hint after hint from a deal never comes back to a table without getting further first, nor wanders on
    // without getting lastingly further, and ends with the game won or no hint left
    func testFollowingHintsNeverGoesRoundInCircles() {
        var generator = SeededGenerator(seed: 3)
        for variant in Variant.allCases {
            for game in 0..<4 {
                var table = Table.deal(variant, suits: [1, 2, 4][game % 3], draw: [1, 3][game % 2], using: &generator)
                var visited = Visited()
                var steps = 0
                while !table.isWon {
                    visited.add(table)
                    guard let hint = table.hint(seen: visited.seen), hint != .cantWin else {
                        break
                    }
                    let before = table
                    switch hint {
                        case .moves(let moves):
                            for move in moves {
                                visited.add(table)
                                table = table.move(move)
                            }
                        case .deal:
                            table = table.dealt()
                        case .cantWin:
                            break
                    }
                    let dealtToAPlay = hint == .deal && before.dealHelps(seen: visited.seen)
                    XCTAssertTrue(dealtToAPlay || !visited.seen.contains(table) || table.gotFurther(than: before), "\(variant) game \(game) step \(steps) went back")
                    XCTAssertLessThanOrEqual(visited.seen.count, Table.wanderLimit + 3, "\(variant) game \(game) wandered")
                    steps += 1
                    guard steps < 3000 else {
                        return XCTFail("\(variant) game \(game) never ended")
                    }
                }
                if !table.isWon {
                    XCTAssertEqual(table.playState(seen: visited.seen), .stuck, "\(variant) game \(game)")
                }
            }
        }
    }

    // The Android app's tests found these moves win Suze deals under its rules (see scripts/winnable-deals.py); the Swift
    // rules must agree, move for move
    func testTheSwiftRulesWinWhatTheAndroidRulesWin() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for kind in ["theory", "cunning"] {
            let text = try String(contentsOf: root.appendingPathComponent("android/app/src/test/resources/solutions_\(kind).txt"), encoding: .utf8)
            for line in text.split(separator: "\n").prefix(30) {
                let parts = line.components(separatedBy: " | ")
                var table = Table.deal(parts[0].split(separator: " ").map { PlayingCard(id: Int($0)!) })
                for move in parts[1].split(separator: " ") {
                    if move == "D" {
                        table = table.dealt()
                        continue
                    }
                    let card = PlayingCard(id: Int(move.split(separator: ">")[0])!)
                    let dest = move.split(separator: ">")[1]
                    let from = try XCTUnwrap(table.spot(of: card))
                    let index = table.cards(from).firstIndex(of: card)!
                    let to = dest == "U" ? table.upperSpots.first { table.canMove(from, index, to: $0) } : Spot.lower(Int(dest.dropFirst())!)
                    let target = try XCTUnwrap(to, "\(move)")
                    XCTAssertTrue(table.canMove(from, index, to: target), "\(move)")
                    table = table.move(from, index, to: target)
                }
                XCTAssertTrue(table.isWon)
            }
        }
    }
}

