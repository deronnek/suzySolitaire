//
//  CardStack.swift
//  Suze Solitaire
//
//  Created by Kevin DeRonne on 2/11/16.
//  Copyright © 2016 Kevin DeRonne. All rights reserved.
//

import Foundation
import UIKit

enum cardStackType {
    case fub
    case suitstack
    case cardstack
    case deck
    case deal
    // FreeCell's free cells
    case cell
    
    func simpleDescription() -> String {
        switch self {
            case .fub:
                return "fub"
            case .suitstack:
                return "suitstack"
            case .cardstack:
                return "cardstack"
            case .deck:
                return "deck"
            case .deal:
                return "deal"
            case .cell:
                return "cell"
        }
    }
}

@MainActor
class CardStack: NSObject {
    var cards = [Card]() {
        didSet {
            self.updateShadows()
            self.updateFaces()
        }
    }
    var stackType = cardStackType.cardstack
    // How many cards at the bottom are face down (Klondike and Spider's lower stacks), and whether the cards sit squarely
    // on each other rather than fanning (the other games' upper stacks and deal)
    var hidden = 0
    var squared = false
    // Whether the deal is spread out so every card in it shows (see spreadOut), until the next touch
    var expanded = false {
        didSet {
            self.updateFaces()
        }
    }
    // How much closer face-down cards sit than face-up ones
    static let hiddenSliceFraction = 0.4
    var cardSliceHeight = 30
    // The fan spacing when there's room; resize squeezes cardSliceHeight below this so tall stacks still fit
    var baseSliceHeight = 30
    var stackZ = Int()
    var view   = UIView()
    // The card-sized outline of the stack's spot, drawn on the felt: under its cards, so it shows whenever they're moved
    // off it.  It's the outline color showing through a rounded-rectangle stroke.
    let outline = CALayer()
    let outlineStroke = CAShapeLayer()
    // A letter in the outline, such as the A Klondike and FreeCell's upper stacks show where the Aces go; under the cards
    let placeholder = CATextLayer()
    // How far apart cards in the blind (fub) and deal are fanned
    static let fannedSliceHeight = 5
    // Softer on the dimmer dark-mode felt.  ViewController.applyAppearance sets isDark.
    static var isDark = false
    static var outlineColor: CGColor {
        CardStack.isDark ? CardStack.darkOutline : CardStack.lightOutline
    }
    static let lightOutline = UIColor.white.cgColor
    static let darkOutline  = UIColor.white.withAlphaComponent(0.6).cgColor
    
    init(type: cardStackType) {
//        var point = CGPoint(x: x, y: y)
//        let rect  = CGRect(origin: point, size: CGSize(width: width, height: height))
//        self.view.frame = rect
//        
//        point.x += CGFloat(Float(width)/2.0)
//        point.y += CGFloat(Float(height)/2.0)
//        
//        self.view = UIView(frame: rect)
//        self.view.center = point
        
        
        self.view.isUserInteractionEnabled = true
        
        //self.identifier = NSUUID().UUIDString()
        switch type {
            case .fub, .deal:
                self.cardSliceHeight = CardStack.fannedSliceHeight
                self.baseSliceHeight = CardStack.fannedSliceHeight
            case .deck, .cardstack, .suitstack, .cell:
                break // default value is fine for these
        }
        self.stackType = type
        self.outlineStroke.fillColor   = nil
        self.outlineStroke.strokeColor = UIColor.black.cgColor
        self.outlineStroke.lineWidth   = 2
        self.outline.mask = self.outlineStroke
        self.outline.backgroundColor = CardStack.outlineColor
        self.view.layer.insertSublayer(self.outline, at: 0)
        self.placeholder.alignmentMode = .center
        self.placeholder.contentsScale = UIScreen.main.scale
        self.view.layer.insertSublayer(self.placeholder, above: self.outline)
    }

    // Shows text, or nothing, in the stack's outline
    func setPlaceholder(_ text: String?) {
        self.placeholder.string = text
        self.updatePlaceholderColor()
    }

    func updatePlaceholderColor() {
        self.placeholder.foregroundColor = UIColor(cgColor: CardStack.outlineColor).withAlphaComponent(CardStack.isDark ? 0.4 : 0.6).cgColor
    }
    
    // ViewController.applyAppearance calls this when dark mode changes
    func updateOutlineColor() {
        self.outline.backgroundColor = CardStack.outlineColor
        self.updatePlaceholderColor()
    }
    
    // maxHeight, if given, is how tall the stack may get; fanned stacks overlap more tightly to stay within it.  compact
    // is true for the iPhone-style layout, which also fans lower stacks more tightly.
    func resize(point: CGPoint, width: Int, cardHeight: Int, maxHeight: Int? = nil, compact: Bool = true) {
        var rect = CGRect(origin: point, size: CGSize(width: width, height: cardHeight))
        // Size the outline to a card and round it to match, without the implicit animation
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let bounds = CGRect(x: 0, y: 0, width: width, height: cardHeight)
        let radius = CGFloat(width) * Card.cornerRadiusFraction
        let path = UIBezierPath(roundedRect: bounds.insetBy(dx: 1.8, dy: 1.8), cornerRadius: radius).cgPath
        self.outline.frame = bounds
        self.outlineStroke.frame = bounds
        self.outlineStroke.path  = path
        let fontSize = CGFloat(width) * 0.5
        self.placeholder.font     = UIFont(name: "Futura-Medium", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize)
        self.placeholder.fontSize = fontSize
        self.placeholder.frame    = CGRect(x: 0, y: (CGFloat(cardHeight) - fontSize * 1.2) / 2, width: CGFloat(width), height: fontSize * 1.2)
        CATransaction.commit()
        // Make stacking tighter in the iPhone-style layout
        if self.stackType == .suitstack || self.stackType == .cardstack {
            self.baseSliceHeight = compact ? Int(Double(cardHeight)/2.5) : 30
        }
        // The deck's depth and layers (see deckShift)
        let scale = UIScreen.main.scale
        self.fullDeckDepth = (CGFloat(CardStack.fullDeckLayers) * max(1, CGFloat(width) / 100) * scale).rounded() / scale
        self.deckLayerStep = max(2, (CGFloat(width) / 150 * scale).rounded()) / scale
        // Covered cards whose faces' top margins are bare sit close enough to show only that
        if self.stackType == .fub || self.stackType == .deal {
            self.baseSliceHeight = Card.faces.bareTop.map { max(1, min(CardStack.fannedSliceHeight, Int(CGFloat(cardHeight) * $0))) }
                ?? CardStack.fannedSliceHeight
        }
        self.cardSliceHeight = self.baseSliceHeight
        if let maxHeight = maxHeight, self.cards.count > 1, !self.squared, self.stackType == .cardstack || self.stackType == .fub || self.stackType == .deal {
            // Each face-down card takes a fraction of a face-up one's room
            let steps = Double(self.cards.count - 1 - self.hidden) + Double(self.hidden) * CardStack.hiddenSliceFraction
            self.cardSliceHeight = max(2, min(self.baseSliceHeight, Int(Double(maxHeight - cardHeight) / steps)))
        }
        // An empty stack still gets a full card-sized outline.  The deck's bottom card is the one furthest down and right.
        rect.size.height = CGFloat(cardHeight + self.offset(self.stackType == .deck ? 0 : max(self.cards.count - 1, 0)))
        if self.stackType == .deck {
            // The deck sits on its spot, as on a table: its bottom card on the outline, the rest stacked up and to the
            // left of it
            let depth = self.deckShift(0)
            rect.origin.x -= depth.x
            rect.origin.y -= depth.y
            rect.size.width  += depth.x
            rect.size.height = CGFloat(cardHeight) + depth.y
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.outline.frame       = bounds.offsetBy(dx: depth.x, dy: depth.y)
            self.outlineStroke.frame = bounds
            CATransaction.commit()
        }
        self.view.frame = rect
        
        for i in 0..<self.cards.count {
            let point = self.stackType == .deck ? self.deckShift(i) : CGPoint(x: 0, y: self.offset(i))
            self.cards[i].resize(point: point, width: width, height: cardHeight)
            self.cards[i].savedCap = self.cardSliceHeight
        }
        self.updateShadows()
    }

    // How deep a full deck looks, down and right: six points, or more for bigger cards, to the screen's pixel, which keeps
    // the deck clear of the stacks beside it.  fullDeck cards make a full deck.
    var fullDeckDepth: CGFloat = 6
    static let fullDeckLayers = 6
    static let fullDeck = 34
    // How far apart the edges of the deck's cards show: every other pixel, or more for bigger cards
    var deckLayerStep: CGFloat = 1

    // Where card i of the deck sits.  The deck looks as thick as it is: the cards under the top one show below it and as
    // far to its right, a full deck fullDeckDepth deep and fewer cards less, to the screen's pixel, so it gets thinner
    // with every deal.  The cards' edges show a layer apart down from the top card, the bottom card's at the foot.
    func deckShift(_ i: Int) -> CGPoint {
        let count = self.cards.count
        guard count > 1, !self.squared else {
            return .zero
        }
        let scale  = UIScreen.main.scale
        let full   = self.fullDeckDepth
        let share  = CGFloat(min(count, CardStack.fullDeck) - 1) / CGFloat(CardStack.fullDeck - 1)
        let depth  = max(1, (full * share * scale).rounded()) / scale
        let layers = max(1, Int((depth / self.deckLayerStep).rounded(.up)))
        let layer  = (count - 1 - i) * layers / (count - 1)
        let shift  = layer == layers ? depth : CGFloat(layer) * self.deckLayerStep
        return CGPoint(x: shift, y: shift)
    }

    // How far down the stack card i sits: fanned, face-down cards closer, in an upper stack with the card under the top
    // one peeking out, or in the deck a layer of the cards under the top one, unless the stack is squared
    func offset(_ i: Int) -> Int {
        if self.squared {
            return 0
        }
        switch self.stackType {
            case .cardstack, .fub, .deal:
                let down = Int(Double(self.cardSliceHeight) * CardStack.hiddenSliceFraction)
                return min(i, self.hidden) * down + max(0, i - self.hidden) * self.cardSliceHeight
            case .suitstack:
                return i > 0 ? self.cardSliceHeight : 0
            case .deck:
                return Int(ceil(self.deckShift(i).y))
            case .cell:
                return 0
        }
    }

    // Only the top card of the blind and deal can be played, so the ones under it show blank faces, unless the deal is
    // spread out to see them, or the faces have a bare top margin, all that shows of them (see CardFaces.bareTop).  While the top card is being dragged away, the card it uncovers shows its face, as it will
    // once the move is made.  Under the deck's top card, only the edges of the others show, which are bare paper
    // whatever's printed on their backs.
    func updateFaces(lifting lifted: Card? = nil) {
        if self.stackType == .deck, let top = self.cards.last {
            for card in self.cards {
                let image = card === top ? card.backImage : Card.blankFaceImage
                if card.view.image !== image {
                    card.view.image = image
                }
            }
            return
        }
        guard self.stackType == .fub || self.stackType == .deal, let top = self.cards.last else {
            return
        }
        let uncovered = lifted === top && self.cards.count > 1 ? self.cards[self.cards.count - 2] : nil
        for card in self.cards {
            // Called on every move of a drag, so leave images that are already right alone
            let image = self.expanded || card === top || card === uncovered || Card.faces.bareTop != nil ? card.faceImage : Card.blankFaceImage
            if card.view.image !== image {
                card.view.image = image
            }
        }
        if let uncovered = uncovered {
            uncovered.view.layer.shadowOpacity = Card.shadowOpacity
            uncovered.setShadowPath(trimmingTop: 0)
        }
        else {
            self.updateShadows()
        }
    }

    // Overlapping shadows add up, so stacks whose cards sit close together only give shadows to the cards needed to
    // outline the whole stack
    func updateShadows() {
        let shadowed: (Int) -> Bool
        switch self.squared ? .deck : self.expanded ? .cardstack : self.stackType {
            case .deck, .cell:
                // The cards sit exactly on top of each other, but for the deck's layers, which the bottom card's shadow
                // goes around
                shadowed = { $0 == self.cards.count - 1 || $0 == 0 && self.offset(0) > 0 }
            case .fub, .deal:
                // A card's shadow reaches down a card's height, so every few cards are enough to cover the edges
                let cardHeight = self.cards.first.map { Int($0.view.bounds.height) } ?? 0
                let step = max(1, cardHeight / max(1, self.cardSliceHeight))
                shadowed = { $0 % step == 0 || $0 == self.cards.count - 1 }
            case .cardstack, .suitstack:
                shadowed = { _ in true }
        }
        // The shadow along the top of a card in the middle of the fan would fall on the card above it as a dark line, so
        // those cards only shadow their sides; the cards above them already cover the top of the sides
        let middleTrim = !self.expanded && (self.stackType == .fub || self.stackType == .deal) ? CGFloat(self.cardSliceHeight) + 4 : 0
        // The deck's layers are drawn more lightly than the cards above and below them
        let layered = self.stackType == .deck && self.offset(0) > 0
        for (i, card) in self.cards.enumerated() {
            let layer = layered && i > 0 && i < self.cards.count - 1
            let top   = layered && i == self.cards.count - 1
            card.view.layer.borderWidth = layer ? Card.layerOutlineWidth : Card.outlineWidth
            card.view.layer.borderColor = (layer ? Card.layerOutlineColor : top ? Card.deckTopOutlineColor : Card.outlineColor).cgColor
            card.view.layer.shadowOpacity = shadowed(i) ? Card.shadowOpacity : 0
            card.setShadowPath(trimmingTop: i == 0 || i == self.cards.count - 1 ? 0 : middleTrim)
        }
    }
    
    // Spreads the deal's cards out from its spot so each one's corner shows: down to the foot of area (in the stack's
    // superview's coordinates), in as few columns going right as it takes, closer together if they don't all fit side by
    // side
    func spreadOut(within area: CGRect, width: Int, cardHeight: Int) {
        let count = self.cards.count
        guard count > 1 else {
            return
        }
        let height = CGFloat(cardHeight)
        let origin = self.view.frame.origin
        let room   = max(0, area.maxY - origin.y - height)
        let fitDown   = max(1, Int(room / (height * 0.3)) + 1)
        let columns   = (count + fitDown - 1) / fitDown
        let step      = columns > 1 ? min(CGFloat(width) * 1.1, (area.maxX - origin.x - CGFloat(width)) / CGFloat(columns - 1)) : 0
        let perColumn = (count + columns - 1) / columns
        let spacing   = perColumn > 1 ? min(height * 0.34, room / CGFloat(perColumn - 1)) : 0
        for (i, card) in self.cards.enumerated() {
            card.resize(point: CGPoint(x: CGFloat(i / perColumn) * step, y: CGFloat(i % perColumn) * spacing), width: width, height: cardHeight)
        }
        self.updateShadows()
    }

    func setPos(point: CGPoint) {
        self.view.frame.origin = point
    }
    
    func addCard(toadd: Card) {
        // Set card new position.  Remember: the position of a subview is relative to its super view
        var pos = CGPoint()
        pos.x   = 0
        
        if self.stackType == .deck || self.cards.count < self.hidden {
            toadd.view.image = toadd.backImage
        }
        else {
            toadd.view.image = toadd.faceImage
        }
        
        // Handle visual stacking here by adjusting y value
        if (self.stackType == .cardstack || self.stackType == .fub || self.stackType == .deal) && self.cards.count > 0 {
            pos.y = CGFloat(self.cardSliceHeight*self.cards.count-1)
        }
        else {
            pos.y = 0
        }
        
        if self.stackType == .suitstack && self.cards.count > 0 {
            pos.y = pos.y + CGFloat(self.cardSliceHeight)
        }
        
        toadd.savedCap = self.cardSliceHeight
        toadd.setPos(point: pos)
        
        // If the stack is to be shown, make rect larger
        if ((self.stackType == .cardstack || self.stackType == .fub || self.stackType == .deal) && self.cards.count > 0) || (self.stackType == .suitstack && self.cards.count == 1) {
            var rec = self.view.frame
            rec.size = CGSizeMake(rec.size.width, rec.size.height + CGFloat(self.cardSliceHeight))
            self.view.frame = rec
        }
        
        // Keep track of internal z order so we know how high the card should be
        self.stackZ = self.stackZ+1
        toadd.zLocation = self.stackZ

        // Parent card
        // We actually need to set parents for deal and fub so you can't grab cards willy-nilly.  l
        // deck cards are perfectly aligned so there's no risk for that stack.
        if self.stackType == .deck {
            toadd.cardParent = nil
        }
        else {
            let childCard = self.cards.last
            childCard?.cardParent = toadd
        }
        
        // Card ownership is transfered to array
        self.cards.append(toadd)
        
        
        // We always add a card at the end of the array.  Parent will be set properly above if more cards get added.
        //toadd.cardParent = nil
        // Doing this causes some very strange bugs--cards get stacked with incorrect slice heights
        
        toadd.view.isExclusiveTouch = true
        self.view.addSubview(toadd.view)
    }
    
    func removeCard(toRemove: Card) {
        // make rect smaller (the rectangles get long and ugly otherwise)
        if (self.stackType == .cardstack) && self.cards.count > 1 {
            var rec = self.view.frame
            rec.size = CGSizeMake(rec.size.width, rec.size.height - CGFloat(self.cardSliceHeight))
            self.view.frame = rec
        }
        let index = self.cards.firstIndex(of:toRemove)
        self.cards.remove(at:index!)
        // KDR a little awkward that I send a message to the card to remove itself from us, effectively
        toRemove.view.removeFromSuperview();

    }
    
//    func makeSubViewsOfCards() {
//        var failNow = Card?()
//        failNow = nil
//        let _ = failNow!
//    }
    
    func getCardAtPosition(point: CGPoint) -> Card? {
        var activeCard: Card? = nil
        if self.stackType == .deck || self.stackType == .deal || self.stackType == .fub {
            let card = self.cards.last
            if CGRectContainsPoint(card!.view.frame, point) {
                activeCard = card
            }
        }
        else {
            for card in self.cards {
                if CGRectContainsPoint(card.view.frame, point) {
                    if activeCard == nil {
                        activeCard = card
                    }
                    else {
                        if card.zLocation > activeCard?.zLocation ?? 0 {
                            activeCard = card
                        }
                    }
                }
            }
        }
        return activeCard
    }
    
    func getTopCard() -> Card? {
        if let top = self.cards.last {
            self.cards.removeLast()
            return top
        }
        return nil
    }
    
}
