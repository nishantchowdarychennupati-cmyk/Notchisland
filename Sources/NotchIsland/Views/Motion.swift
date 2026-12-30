import SwiftUI

/// The springs everything in the island moves with. One small set, so that one thing answers like the next, and none of them
/// wobbles: what people switch off first in apps like this one is the jiggle.
enum Motion {
    /// A press: down at once, and back without a bounce.
    static let press = Animation.spring(response: 0.22, dampingFraction: 0.82)
    /// Something small that changes: a highlight, an icon, a line in a list.
    static let quick = Animation.spring(response: 0.28, dampingFraction: 0.88)
    /// Something that goes from one place to another.
    static let move = Animation.spring(response: 0.36, dampingFraction: 0.88)
    /// Something large: a card, a page.
    static let page = Animation.spring(response: 0.44, dampingFraction: 0.9)
    /// The few things that are meant to be lively: a tick, a lock that opens.
    static let pop = Animation.spring(response: 0.36, dampingFraction: 0.68)
}

// Item-level motion shared by the shelf, the baskets and the clipboard.

extension AnyTransition {
    /// Removing something: it swells, blurs away and bursts into a little puff of particles.
    static var poof: AnyTransition {
        .modifier(active: PoofModifier(isGone: true), identity: PoofModifier(isGone: false))
    }

    /// Adding something: it drops in from above with a soft bounce.
    static var dropIn: AnyTransition {
        .modifier(active: DropInModifier(isIn: false), identity: DropInModifier(isIn: true))
    }
}

extension View {
    /// What comes, goes or changes places without a click of yours moves as well, instead of just being there: something you copy,
    /// a finished download. (What a click has already set in motion keeps its own way.)
    func movesAlong<Value: Equatable>(with value: Value) -> some View {
        transaction(value: value) { if $0.animation == nil, !$0.disablesAnimations { $0.animation = Motion.page } }
    }
}

struct PoofModifier: ViewModifier {
    let isGone: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(isGone ? 1.18 : 1)
            .blur(radius: isGone ? 7 : 0)
            .opacity(isGone ? 0 : 1)
            .overlay { PoofParticles(progress: isGone ? 1 : 0).fill(.white.opacity(0.85)).allowsHitTesting(false) }
    }
}

/// A dozen dots that fly apart, quickly there and slowly gone.
private struct PoofParticles: Shape {
    var progress: Double
    var animatableData: Double { get { progress } set { progress = newValue } }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard progress > 0.001, progress < 0.999 else { return path }
        for i in 0..<12 {
            let angle = Double(i) / 12 * 2 * .pi + (i.isMultiple(of: 2) ? 0.2 : -0.15), reach = (i.isMultiple(of: 3) ? 46.0 : 34.0) * progress
            let size = 6.5 * min(progress * 5, 1) * (1 - progress)
            path.addEllipse(in: CGRect(x: rect.midX + cos(angle) * reach - size / 2, y: rect.midY + sin(angle) * reach - size / 2, width: size, height: size))
        }
        return path
    }
}

struct DropInModifier: ViewModifier {
    let isIn: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(isIn ? 1 : 0.6)
            .offset(y: isIn ? 0 : -22)
            .opacity(isIn ? 1 : 0)
    }
}

/// A gentle 3D tilt that follows the pointer, like a card catching the light.
struct ParallaxTilt: ViewModifier {
    var maxAngle: Double = 7
    @State private var tilt: CGSize = .zero
    @State private var size: CGSize = .zero

    func body(content: Content) -> some View {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !Preferences.shared.parallax {
            content
        } else {
            content
                .background(GeometryReader { g in
                    Color.clear
                        .onAppear { size = g.size }
                        .onChange(of: g.size) { _, s in size = s }
                })
                .rotation3DEffect(.degrees(-Double(tilt.height) * maxAngle), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                .rotation3DEffect(.degrees(Double(tilt.width) * maxAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p):
                        guard size.width > 0, size.height > 0 else { return }
                        withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.82)) {
                            tilt = CGSize(width: (p.x / size.width - 0.5) * 2, height: (p.y / size.height - 0.5) * 2)
                        }
                    case .ended:
                        withAnimation(Motion.pop) { tilt = .zero }
                    }
                }
        }
    }
}

extension View {
    func parallaxTilt(_ maxAngle: Double = 7) -> some View { modifier(ParallaxTilt(maxAngle: maxAngle)) }
}
