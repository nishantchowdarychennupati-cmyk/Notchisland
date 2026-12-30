import Foundation

/// Where the black swells below the pointer, and how far it reaches to either side.
enum Swelling {
    /// To each side, and how much of that is left at the end of the edge.
    static let reach: CGFloat = 42, least: CGFloat = 16

    /// For a pointer `x` from the middle of an edge this long. Never past its ends. Nil if there's no room for it.
    static func place(_ x: CGFloat, on edge: CGFloat) -> (x: CGFloat, left: CGFloat, right: CGFloat)? {
        let half = edge / 2
        guard half >= least else { return nil }
        let middle = min(max(x, least - half), half - least)
        return (middle, min(reach, half + middle), min(reach, half - middle))
    }
}
