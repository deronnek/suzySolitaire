//
//  HowToPlayViewController.swift
//  Suze Solitaire
//

import UIKit

// Shows each game's name, a little of its history and its rules as a numbered list, which wraps to the screen width
// and scrolls.  It starts on the game being played, and the picker at the top shows any other.
class HowToPlayViewController: UIViewController {

    // Each game's rules, as the Android app has them, with the swipes only the iPhone and iPad have
    static func rules(for variant: Variant) -> [String] {
        switch variant {
            case .suze:     return HowToPlayViewController.suze
            case .klondike: return HowToPlayViewController.klondike + HowToPlayViewController.autoMoves + [HowToPlayViewController.swipes]
            case .freeCell: return HowToPlayViewController.freeCell + HowToPlayViewController.autoMoves + [HowToPlayViewController.swipes]
            case .spider:   return HowToPlayViewController.spider + [HowToPlayViewController.swipes]
        }
    }

    static var rules: [String] {
        HowToPlayViewController.rules(for: ViewController.savedVariant)
    }

    static let autoMoves = [
        "Auto moves any available card to an upper stack.",
        "Auto moves *cannot* be undone, unless you have Unlimited Undo.",
    ]

    static let swipes = "Swipe in from the left edge to the middle to undo, or from the right edge for a hint."

    static let klondike = [
        "Build the four upper stacks up by suit, from Ace to King.",
        "Build the seven lower stacks down in alternating colors.",
        "Move a face-up card, with any cards on top of it, to another lower stack. A face-down card turns over once nothing covers it.",
        "Only a King, with any cards on it, may fill an empty lower stack.",
        "Tap the deck to deal one card at a time, or three with Draw Three in the Game menu. Once it's empty, tap it to turn the deal back over, as often as you like.",
    ]

    static let freeCell = [
        "Every card is dealt face up into eight lower stacks.",
        "Build the four upper stacks up by suit, from Ace to King.",
        "Build the lower stacks down in alternating colors. Any card may fill an empty lower stack.",
        "Each of the four free cells holds one card, which can be played from there.",
        "Cards move one at a time, but you can move a run together if the empty free cells and lower stacks could carry it a card at a time: one card more than the empty free cells, doubled for each empty lower stack.",
    ]

    static let spider = [
        "Two decks are dealt into ten lower stacks, with the top card of each face up. Choose one, two or four suits in the Game menu.",
        "Build the lower stacks down, from King to Ace, in any suit. Only a run of one suit moves together.",
        "A face-down card turns over once nothing covers it. Any card may fill an empty lower stack.",
        "Tap the deck to deal a card onto every lower stack. You can't deal while a lower stack is empty.",
        "A run of one suit from King down to Ace goes up by itself. Make all eight to win.",
    ]

    static let suze = [
        "Cards must alternate colors in the lower four stacks and count down.",
        "Cards must be of the same suit in the upper four stacks and count up.",
        "Tap the deck to get three cards at a time.",
        "There are 13 face-up cards above the deck (the \"blind\").",
        "A King is \"below\" an Ace, and a Two is \"above\" an Ace.",
        "Upper stacks must start with the card dealt.",
        "Empty lower stacks may only be filled with cards from the blind.",
        "If the blind is empty, gaps may be filled with a card that is one below the card dealt to the upper stack.",
        "$5 is awarded for each card placed in an upper stack.",
        "Winning the game gains you $250.",
        "Auto moves any available card to an upper stack.",
        "Auto moves *cannot* be undone, unless you have Unlimited Undo.",
        "Swipe in from the left edge to the middle to undo, or from the right edge for a hint.",
    ]

    // A little about where each game comes from, shown above its rules, as the Android app has it
    static func history(for variant: Variant) -> String {
        switch variant {
            case .suze:
                return "Suze is a version of Canfield, which is said to be named for Richard A. Canfield, who ran a casino in Saratoga Springs, New York, in the 1890s. Players bought a deck for $50 and were paid $5 for every card they put up, which is where this game's money comes from. In Britain the game is known as Demon. This app is named for an aunt who learned it as a child."
            case .klondike:
                return "Klondike is probably the best-known solitaire of all. It's named for the Klondike Gold Rush in Canada's Yukon at the end of the 1890s, and it reached millions of computers as plain \"Solitaire\" with Windows 3.0 in 1990. In Britain it's sometimes called Canfield, the name Americans give to Suze's game."
            case .freeCell:
                return "FreeCell grew out of older games such as Baker's Game, which Martin Gardner wrote about in Scientific American in 1968. Paul Alfille made it into FreeCell on the PLATO computer system in 1978, and Windows brought it to a wide audience in the 1990s. Almost every deal can be won: of the first 32,000 deals in Windows, only number 11982 is thought to be impossible."
            case .spider:
                return "Spider is said to be named for a spider's eight legs, as there are eight runs to make. It's one of the best-loved games played with two decks, and it came with Windows from Windows Me in 2000. With one suit it's gentle; with four it's one of the hardest solitaire games to win."
        }
    }

    // The game whose rules are showing: the one being played, until another is picked
    var variant = ViewController.savedVariant
    let picker   = UISegmentedControl(items: Variant.allCases.map(\.title))
    let textView = UITextView()

    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = "How to Play"
        self.view.backgroundColor = .systemBackground

        self.picker.selectedSegmentIndex = Variant.allCases.firstIndex(of: self.variant) ?? 0
        self.picker.accessibilityLabel   = "Game"
        self.picker.addAction(UIAction { [unowned self] _ in
            self.variant = Variant.allCases[self.picker.selectedSegmentIndex]
            self.showRules()
        }, for: .valueChanged)
        self.picker.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(self.picker)

        self.textView.isEditable   = false
        self.textView.isSelectable = false
        self.textView.backgroundColor    = .clear
        self.textView.textContainerInset = UIEdgeInsets(top: 16, left: 20, bottom: 20, right: 20)
        self.textView.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(self.textView)
        NSLayoutConstraint.activate([
            self.picker.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor, constant: 8),
            self.picker.leadingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            self.picker.trailingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            self.textView.topAnchor.constraint(equalTo: self.picker.bottomAnchor, constant: 4),
            self.textView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            self.textView.leadingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.leadingAnchor),
            self.textView.trailingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.trailingAnchor),
        ])

        self.showRules()
        // Rebuild the text if the user changes their preferred text size
        self.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            self.showRules()
        }
    }

    func showRules() {
        self.textView.attributedText = HowToPlayViewController.pageText(for: self.variant)
        self.textView.setContentOffset(.zero, animated: false)
    }

    // The game's name, its history, then its rules
    static func pageText(for variant: Variant) -> NSAttributedString {
        let titleFont   = UIFont.preferredFont(forTextStyle: .title1)
        let headingFont = UIFont.preferredFont(forTextStyle: .headline)
        let body        = UIFont.preferredFont(forTextStyle: .body)
        let spaced = NSMutableParagraphStyle()
        spaced.lineSpacing      = 2
        spaced.paragraphSpacing = body.lineHeight * 0.8

        let text = NSMutableAttributedString()
        text.append(NSAttributedString(string: variant.title + "\n", attributes: [
            .font: UIFont(descriptor: titleFont.fontDescriptor.withSymbolicTraits(.traitBold)!, size: 0),
            .foregroundColor: UIColor.label, .paragraphStyle: spaced, .accessibilityTextHeadingLevel: 1,
        ]))
        text.append(NSAttributedString(string: history(for: variant) + "\n", attributes: [
            .font: body, .foregroundColor: UIColor.secondaryLabel, .paragraphStyle: spaced,
        ]))
        text.append(NSAttributedString(string: "Rules\n", attributes: [
            .font: headingFont, .foregroundColor: UIColor.label, .paragraphStyle: spaced, .accessibilityTextHeadingLevel: 2,
        ]))
        text.append(rulesText(for: variant))
        return text
    }

    static func rulesText(for variant: Variant = ViewController.savedVariant) -> NSAttributedString {
        let font = UIFont.preferredFont(forTextStyle: .body)

        // Hang wrapped lines under the rule text rather than under its number
        let indent = ceil(("00." as NSString).size(withAttributes: [.font: font]).width) + 10
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops         = [NSTextTab(textAlignment: .left, location: indent)]
        paragraph.headIndent       = indent
        paragraph.lineSpacing      = 2
        paragraph.paragraphSpacing = font.lineHeight * 0.6

        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label, .paragraphStyle: paragraph]
        let boldFont = UIFont(descriptor: font.fontDescriptor.withSymbolicTraits(.traitBold)!, size: 0)
        let text = NSMutableAttributedString()
        for (i, rule) in rules(for: variant).enumerated() {
            text.append(NSAttributedString(string: (i == 0 ? "" : "\n") + "\(i + 1).\t", attributes: attributes))
            // Words between *asterisks* are shown in bold
            for (j, piece) in rule.components(separatedBy: "*").enumerated() {
                let piece = NSMutableAttributedString(string: piece, attributes: attributes)
                if j % 2 == 1 {
                    piece.addAttribute(.font, value: boldFont, range: NSRange(location: 0, length: piece.length))
                }
                text.append(piece)
            }
        }
        return text
    }
}
