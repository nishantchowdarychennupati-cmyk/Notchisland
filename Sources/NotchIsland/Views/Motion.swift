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
        .modifier(active: PoofModifier(progress: 1), identity: PoofModifier(progress: 0))
    }

    /// Adding something: it drops in from above with a soft bounce.
    static var dropIn: AnyTransition {
        .modifier(active: DropInModifier(progress: 1), identity: DropInModifier(progress: 0))
    }
}

struct PoofModifier: ViewModifier, Animatable {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = min(max(progress, 0), 1)
        content
            .scaleEffect(1 + 0.18 * p)
            .blur(radius: 7 * p)
            .opacity(1 - p)
            .overlay {
                if p > 0.001 && p < 0.999 { PoofParticles(progress: p) }
            }
    }
}

private struct PoofParticles: View {
    let progress: Double
    private static let count = 12

    var body: some View {
        ZStack {
            ForEach(0..<Self.count, id: \.self) { i in
                let angle = Double(i) / Double(Self.count) * 2 * .pi + (i.isMultiple(of: 2) ? 0.2 : -0.15)
                let reach = (i.isMultiple(of: 3) ? 46.0 : 34.0) * progress
                // Quick fade in, long fade out.
                let alpha = min(1, progress * 5) * (1 - progress)
                Circle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 2 + 5 * (1 - progress), height: 2 + 5 * (1 - progress))
                    .offset(x: cos(angle) * reach, y: sin(angle) * reach)
                    .opacity(alpha)
                    .blur(radius: 0.6)
            }
        }
        .allowsHitTesting(false)
    }
}

struct DropInModifier: ViewModifier, Animatable {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = max(progress, 0)
        content
            .scaleEffect(1 - 0.4 * min(p, 1))
            .offset(y: -22 * p)
            .opacity(1 - min(p, 1))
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
