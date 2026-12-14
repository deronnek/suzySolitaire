//
//  CoveringSweep.swift
//  Suze Solitaire
//
//  A card covered by cards dealt over it keeps its face while they slide over it, as a card does, but goes blank where
//  they've passed over it, as they pass, so by the time they land, what peeks out from under them is already blank, and
//  nothing changes as they land.  Each frame, it adds the ground the dealt cards covered since the last one, as they show
//  on screen, narrowing as they turn over, to a blank face laid over the card, masked to all they've covered so far.
//

import UIKit

@MainActor
final class CoveringSweep: NSObject, CAAnimationDelegate {
    let card: Card
    let movers: [Card]
    let overlay = CALayer()
    let mask = CAShapeLayer()
    let swept = CGMutablePath()
    var last = [ObjectIdentifier: [CGPoint]]()
    var link: CADisplayLink? = nil
    let end: CFTimeInterval
    // Called once the card is blank, or uncovered again
    var done: (() -> Void)? = nil

    init(card: Card, movers: [Card], duration: TimeInterval) {
        self.card   = card
        self.movers = movers
        self.end    = CACurrentMediaTime() + duration
        super.init()
        let noActions: [String: CAAction] = ["path": NSNull(), "bounds": NSNull(), "position": NSNull(), "contents": NSNull()]
        self.overlay.actions  = noActions
        self.mask.actions     = noActions
        // At the screen's own scale, or the card, drawn with them, shows blurred while they're there
        let scale = card.view.window?.screen.scale ?? card.view.traitCollection.displayScale
        self.overlay.contentsScale = scale
        self.mask.contentsScale    = scale
        self.overlay.frame    = card.view.layer.bounds
        self.overlay.contents = Card.blankFaceImage.cgImage
        self.overlay.contentsGravity = .resize
        self.mask.frame = self.overlay.bounds
        self.mask.path  = self.swept
        self.overlay.mask = self.mask
        card.view.layer.addSublayer(self.overlay)
        let link = CADisplayLink(target: self, selector: #selector(self.tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc func tick() {
        self.sweep()
        if CACurrentMediaTime() >= self.end {
            // The cards are down; the overlay stays until the card's face is let go (see animationDidStop)
            self.link?.invalidate()
            self.link = nil
        }
    }

    // Adds what each dealt card covers now, and covered on its way from where it was last, to the blank part
    func sweep() {
        guard let into = self.card.view.superview?.layer else {
            return
        }
        let shown  = self.card.view.layer.presentation() ?? self.card.view.layer
        let origin = CGPoint(x: shown.position.x - shown.anchorPoint.x * shown.bounds.width,
                             y: shown.position.y - shown.anchorPoint.y * shown.bounds.height)
        for mover in self.movers {
            // Only where it shows on screen, not yet where it's going
            guard let from = mover.view.superview?.layer, let showing = mover.view.layer.presentation() else {
                continue
            }
            let quad = CoveringSweep.footprint(of: showing).map { corner in
                let p = from.convert(corner, to: into)
                return CGPoint(x: p.x - origin.x, y: p.y - origin.y)
            }
            let key = ObjectIdentifier(mover)
            let hull = CoveringSweep.hull(quad + (self.last[key] ?? []))
            self.last[key] = quad
            if hull.count > 2 {
                self.swept.addLines(between: hull)
                self.swept.closeSubpath()
            }
        }
        self.mask.path = self.swept.copy()
    }

    // The corners of a card as it shows in its superlayer, turned and in perspective
    nonisolated static func footprint(of layer: CALayer) -> [CGPoint] {
        let b = layer.bounds
        let t = layer.transform
        return [(b.minX, b.minY), (b.maxX, b.minY), (b.maxX, b.maxY), (b.minX, b.maxY)].map { (x, y) in
            let dx = x - b.width * layer.anchorPoint.x - b.minX
            let dy = y - b.height * layer.anchorPoint.y - b.minY
            let w  = dx * t.m14 + dy * t.m24 + t.m44
            return CGPoint(x: layer.position.x + (dx * t.m11 + dy * t.m21 + t.m41) / w,
                           y: layer.position.y + (dx * t.m12 + dy * t.m22 + t.m42) / w)
        }
    }

    // The convex hull of points, all turning the same way, so overlapping hulls fill as one
    nonisolated static func hull(_ points: [CGPoint]) -> [CGPoint] {
        let sorted = points.sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
        guard sorted.count > 2 else {
            return sorted
        }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower = [CGPoint](), upper = [CGPoint]()
        for p in sorted {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
            lower.append(p)
        }
        for p in sorted.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    // Takes the overlay away, once the card shows its blank face underneath, or is uncovered again
    func stop() {
        self.link?.invalidate()
        self.link = nil
        self.overlay.removeFromSuperlayer()
        self.done?()
        self.done = nil
    }

    nonisolated func animationDidStop(_ anim: CAAnimation, finished: Bool) {
        MainActor.assumeIsolated {
            self.stop()
        }
    }
}
