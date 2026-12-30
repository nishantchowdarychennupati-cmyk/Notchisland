import Foundation

/// A little bubble on its way out of the island's side, like a drop of liquid that splits in two: how large it is, where it is, and the neck
/// that still holds it. The side it comes out of is at x = 0, and y is 0 halfway down the bubble.
struct Droplet {
    let diameter: CGFloat
    /// From that side to the bubble's place.
    let wall: CGFloat
    /// How round the side is at the top and at the bottom.
    let corners: (top: CGFloat, bottom: CGFloat)

    /// Progress is 0 inside what it leaves, and 1 in its place.
    func scale(_ progress: CGFloat) -> CGFloat { 0.6 + 0.4 * min(max(progress, 0), 1) }
    func middle(_ progress: CGFloat) -> CGFloat { (diameter + wall) * progress - diameter / 2 }

    /// Where the neck begins at the side, where it joins the drop, and what it bends towards in between.
    struct Neck { let top, topJoin, topBend, bottom, bottomJoin, bottomBend: CGPoint }

    /// It thins and then lets go, always before the bubble is at rest.
    func neck(_ progress: CGFloat) -> Neck? {
        let full = diameter / 2, radius = full * scale(progress), middle = middle(progress)
        let separation = middle - radius, reach = min(full * 0.62, wall - 1.6)
        guard separation > -radius * 1.2, separation < reach else { return nil }
        let hold = 1 - max(separation, 0) / reach
        let atSide = radius * (0.35 + 0.6 * hold), waist = radius * 0.72 * pow(hold, 1.3), angle = 0.35 + 0.75 * hold
        let x = middle - radius * cos(angle), y = radius * sin(angle), bend = max(separation, 0) * 0.5
        // It grows out of the outline, wherever that is at this height: no little horns at a round side.
        func side(_ corner: CGFloat) -> CGFloat {
            let corner = min(max(corner, 0), full), past = atSide - (full - corner)
            return past > 0 ? max(corner * corner - past * past, 0).squareRoot() - corner - 1 : -1
        }
        return Neck(top: CGPoint(x: side(corners.top), y: -atSide), topJoin: CGPoint(x: x, y: -y), topBend: CGPoint(x: bend, y: -waist),
                    bottom: CGPoint(x: side(corners.bottom), y: atSide), bottomJoin: CGPoint(x: x, y: y), bottomBend: CGPoint(x: bend, y: waist))
    }
}
