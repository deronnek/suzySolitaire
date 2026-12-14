//
//  Card.swift
//  Suze Solitaire
//
//  Created by Kevin DeRonne on 2/11/16.
//  Copyright © 2016 Kevin DeRonne. All rights reserved.
//

import Foundation
import CoreGraphics // for CGPoint
import UIKit // for UIImageView

//enum cardSuitError: ErrorType {
//    case InvalidSuitDescription
//}

enum cardSuit {
    case Clubs
    case Diamonds
    case Hearts
    case Spades
    
    func simpleDescription() -> String {
        switch self {
        case .Spades:
            return "spade"
        case .Hearts:
            return "heart"
        case .Diamonds:
            return "diamond"
        case .Clubs:
            return "club"
        }
    }
    
    func color () -> cardColor {
        switch self {
        case .Spades:
            return .Black
        case .Hearts:
            return .Red
        case .Diamonds:
            return .Red
        case .Clubs:
            return .Black
        }
    }
}

enum cardColor {
    case Red
    case Black
}

// The sets of card faces, vector images in Assets.xcassets/Cards (see scripts/import-cards.py): big corner ranks for
// the small cards of a phone-sized table, or the full design for a roomy table's big cards, each with its ranks in
// Abril Fatface, and two of our own artwork laid out like the small ones, in watercolor and in a café racer's Bauhaus
// colors.  The game shows big ranks unless the player picks others in Cards › Artwork.
enum CardFaces: String, CaseIterable {
    case smallAbril = "SmallAbril"
    case largeAbril = "LargeAbril"
    case watercolor = "Watercolor"
    case racer      = "Racer"

    var title: String {
        switch self {
            case .smallAbril: "Classic Large"
            case .largeAbril: "Classic"
            case .watercolor: "Watercolor"
            case .racer:      "Café Racer"
        }
    }

    // The corner radius of the card shape in the images, as a fraction of their width: the small cards' corners, and our
    // own decks', have a radius of 10 of the card's 167 units, and the large ones' 6.86 inside a 0.25 margin, so their
    // curve is centred 7.11 in from each edge
    var cornerRadiusFraction: CGFloat {
        (self == .largeAbril ? 7.11 : 10) / 167.0869141
    }

    // The color of the cards' paper, for the blank faces covered cards show
    var paper: UIColor {
        switch self {
            case .watercolor: UIColor(red: 0xf5 / 255.0, green: 0xee / 255.0, blue: 0xdd / 255.0, alpha: 1)
            case .racer:      UIColor(red: 0xf2 / 255.0, green: 0xed / 255.0, blue: 0xe2 / 255.0, alpha: 1)
            default:          .white
        }
    }

    // For faces with nothing printed along their top margin, how far down it goes, as a fraction of the card's height:
    // the covered cards of the blind and deal sit closer than this, so only their bare paper shows, and they keep their
    // faces rather than showing blank ones.  Café Racer's ink starts 8 of the card's 242.67 units down (its queens).
    var bareTop: CGFloat? {
        self == .racer ? 8 / 242.6669922 : nil
    }

    // The back that comes with the faces, shown unless the player picks a photo, or nil for the game's usual back
    var backImageName: String? {
        switch self {
            case .watercolor: "WatercolorBack"
            case .racer:      "RacerBack"
            default:          nil
        }
    }

    // The faces the game shows unless the player picks others: big ranks in Abril Fatface, the set most our own, on a
    // table of any size
    static let standard = CardFaces.smallAbril

    static let pickedKey = "CardFaces"

    // The faces picked in the Cards menu, or nil for Default, the game's own (see standard)
    static var picked: CardFaces? {
        get {
            // The Arial sets that were, as their Abril Fatface twins
            let renamed = ["SmallArial": "SmallAbril", "LargeArial": "LargeAbril"]
            return UserDefaults.standard.string(forKey: self.pickedKey).flatMap { CardFaces(rawValue: renamed[$0] ?? $0) }
        }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: self.pickedKey) }
    }
}

@MainActor
class Card: NSObject {
    // Height / width of the card images
    static let aspectRatio: CGFloat = 242.6669922 / 167.0869141
    // Corner radius as a fraction of card width; matches the corners of the faces showing, which the card backs, blank
    // faces, outlines and shadows all follow
    static var cornerRadiusFraction: CGFloat {
        Card.faces.cornerRadiusFraction
    }
    static let shadowOpacity: Float = 0.35
    
    static let outlineColor = UIColor.black.withAlphaComponent(0.8)
    static let outlineWidth: CGFloat = 0.5
    // The outline of a card in the middle of the deck, whose edge shows as a layer between the top and bottom cards':
    // fainter, and as thin as the screen can show
    static let layerOutlineColor = UIColor.black.withAlphaComponent(0.3)
    static var layerOutlineWidth: CGFloat { 1 / UIScreen.main.scale }
    // The outline of the deck's top card, over its layers, lighter than the other cards'
    static let deckTopOutlineColor = UIColor.black.withAlphaComponent(0.35)

    // A plain face, shown on covered cards in the blind and deal so their fanned edges don't give away rank or suit, one
    // for each set of faces' corners
    static var blankFaceImage: UIImage {
        if let image = Card.blankFaces[Card.faces] {
            return image
        }
        let image = Card.blankFace(Card.faces.paper)
        Card.blankFaces[Card.faces] = image
        return image
    }
    private static var blankFaces = [CardFaces: UIImage]()

    static func blankFace(_ color: UIColor) -> UIImage {
        let size   = CGSize(width: 500, height: 500 * Card.aspectRatio)
        let format = UIGraphicsImageRendererFormat()
        format.scale  = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            color.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.width * Card.cornerRadiusFraction).fill()
        }
    }
    
    // A card back chosen by the player, or nil for the default
    static var customBackImageURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("CardBack.png")
    static var customBackImage = UIImage(contentsOfFile: Card.customBackImageURL.path) {
        didSet {
            Card.backImages = [:]
        }
    }

    // The back every card shows, the player's, the faces' own or the default, with the corners of the faces showing.
    // Photo and default backs may come with corners already cut, at up to the small cards' radius, so they're drawn 2%
    // bigger than the card to reach past them into the large cards' tighter corners.  A deck's own back is drawn to fit,
    // since it has its corners already.
    static var backImage: UIImage {
        if let image = Card.backImages[Card.faces] {
            return image
        }
        let ownBack = Card.customBackImage == nil ? Card.faces.backImageName.flatMap { UIImage(named: $0) } : nil
        let source = Card.customBackImage ?? ownBack ?? UIImage(imageLiteralResourceName: "cardback.png")
        let size   = CGSize(width: 500, height: 500 * Card.aspectRatio)
        let format = UIGraphicsImageRendererFormat()
        format.scale  = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let card = CGRect(origin: .zero, size: size)
            UIBezierPath(roundedRect: card, cornerRadius: size.width * Card.cornerRadiusFraction).addClip()
            source.draw(in: ownBack != nil ? card : card.insetBy(dx: -size.width * 0.01, dy: -size.height * 0.01))
        }
        Card.backImages[Card.faces] = image
        return image
    }
    private static var backImages = [CardFaces: UIImage]()

    // Crops a photo to card proportions; the corners are rounded as it's shown (see backImage)
    static func cardBackImage(from photo: UIImage) -> UIImage {
        let size   = CGSize(width: 500, height: 500 * Card.aspectRatio)
        let format = UIGraphicsImageRendererFormat()
        format.scale  = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let scale = max(size.width / photo.size.width, size.height / photo.size.height)
            let drawn = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
            photo.draw(in: CGRect(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2, width: drawn.width, height: drawn.height))
        }
    }
    
    // MARK: Properties
    var color  = cardColor.Black
    var rank   = Int()
    var suit   = cardSuit.Clubs
    var faceUp = false
    var zLocation  = Int()
    var savedPos   = CGPoint()
    var savedCap   = Int()
    var cardParent: Card? = nil
    var view       = UIImageView()
    var backImage: UIImage {
        Card.backImage
    }
    // The faces every card shows, which change when the player picks others (see ViewController.updateCardFaces)
    static var faces = CardFaces.standard
    // Each set's image, loaded when first shown, so a card's face stays the same image while it's showing
    private var faceImages = [CardFaces: UIImage]()
    var faceImage: UIImage {
        if let image = self.faceImages[Card.faces] {
            return image
        }
        let image = UIImage(imageLiteralResourceName: "\(Card.faces.rawValue)/\(self.assetName)")
        self.faceImages[Card.faces] = image
        return image
    }
    // Its name in each set of faces, such as queen_of_hearts
    var assetName: String {
        let ranks = [1: "ace", 11: "jack", 12: "queen", 13: "king"]
        let suits: [cardSuit: String] = [.Clubs: "clubs", .Diamonds: "diamonds", .Hearts: "hearts", .Spades: "spades"]
        return "\(ranks[self.rank] ?? String(self.rank))_of_\(suits[self.suit]!)"
    }
    //var identifier =
    
    init(suit: cardSuit, rank: Int, tag: Int) {
        self.suit              = suit
        self.rank              = rank
        //self.zLocation         = zLocation
        
        self.view      = UIImageView()
        super.init()
        self.view.image = self.faceImage
        self.view.tag  = tag
      
        self.color = suit.color()
//        
//        let point = CGPoint(x: x, y: y)
//        let rect  = CGRect(origin: point, size: CGSize(width:width, height:height))
//        self.view.frame  = rect
//        self.view.center = point
        
        
        self.view.isUserInteractionEnabled = true
        
        // The outline and shadow are drawn here rather than in the images so they stay crisp at any card size
        self.view.layer.borderWidth   = Card.outlineWidth
        self.view.layer.borderColor   = Card.outlineColor.cgColor
        self.view.layer.shadowColor   = UIColor.black.cgColor
        self.view.layer.shadowOpacity = Card.shadowOpacity
        self.view.layer.shadowRadius  = 1.5
        self.view.layer.shadowOffset  = .zero
        
        self.cardParent = nil
        // create a unique identifier for this object, used in state restoration
        //self.restorationIdentifier
        
        
    }
    // MARK: Drawing
    func drawSelfAndParent() {
        if self.faceUp {
            self.view.isHidden = false;
        }
        self.cardParent?.drawSelfAndParent()
    }
    
    func resize(point: CGPoint, width:Int, height:Int) {
        self.view.frame = CGRect(origin: point, size: CGSize(width: width, height: height))
        self.view.layer.cornerRadius = CGFloat(width) * Card.cornerRadiusFraction
        self.setShadowPath(trimmingTop: 0)
    }

    // Casts the shadow from the card's outline, less `trim` points off the top
    func setShadowPath(trimmingTop trim: CGFloat) {
        var rect = self.view.bounds
        rect.origin.y    += trim
        rect.size.height -= trim
        self.view.layer.shadowPath = UIBezierPath(roundedRect: rect, cornerRadius: self.view.layer.cornerRadius).cgPath
    }
    
    func cancelMove() {
        self.setPos(point: self.savedPos)
        self.cardParent?.cancelMove()
    }
    
    func setPos(point: CGPoint) {
        var rect        = self.view.frame
        rect.origin     = point
        self.view.frame = rect
        
        self.cardParent?.setPos(point: CGPoint(x: point.x, y: point.y+CGFloat(self.savedCap)))
    }
    
    func savePos() {
        self.savedPos = self.view.frame.origin
        self.cardParent?.savePos()
    }
}
