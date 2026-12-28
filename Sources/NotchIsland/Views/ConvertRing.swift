import AppKit
import SwiftUI

extension FileKind {
    var tint: Color {
        switch self {
        case .photo: return Color(red: 1, green: 0.32, blue: 0.55)
        case .pdf: return Color(red: 1, green: 0.35, blue: 0.3)
        case .document: return Color(red: 0.28, green: 0.56, blue: 1)
        case .slides: return Color(red: 1, green: 0.55, blue: 0.2)
        case .data: return Color(red: 0.24, green: 0.78, blue: 0.45)
        case .video: return Color(red: 0.62, green: 0.4, blue: 1)
        case .audio: return Color(red: 1, green: 0.42, blue: 0.4)
        case .subtitles: return Color(red: 0.2, green: 0.74, blue: 0.8)
        case .archive: return Color(red: 0.86, green: 0.62, blue: 0.28)
        case .font: return Color(red: 0.45, green: 0.47, blue: 1)
        case .other: return Color(red: 0.36, green: 0.62, blue: 1)
        }
    }
}

/// What the slice you point at lights up in.
enum RingTint: String, CaseIterable, Identifiable {
    case kind, accent, graphite
    var id: Self { self }
    var title: String { ["kind": "By kind of file", "accent": "The accent colour", "graphite": "Graphite"][rawValue]! }
    static func colour(_ kind: FileKind) -> Color {
        switch Preferences.shared.ringTint {
        case .kind: return kind.tint
        case .accent: return Preferences.shared.accentMode == .custom ? Color(hex: Preferences.shared.customAccentHex) ?? .accentColor : .accentColor
        case .graphite: return Color(white: 0.5)
        }
    }
}

/// A slice with round corners, hanging from the middle of its top edge. Angles in degrees: 0 is right, 90 straight down.
struct RingSlice: Shape {
    var from: Double
    var to: Double
    var inner: CGFloat
    var outer: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(from, to), AnimatablePair(inner, outer)) }
        set { (from, to, inner, outer) = (newValue.first.first, newValue.first.second, newValue.second.first, newValue.second.second) }
    }

    func path(in rect: CGRect) -> Path {
        let centre = CGPoint(x: rect.midX, y: rect.minY), a = from * .pi / 180, b = to * .pi / 180
        guard b > a, outer > inner else { return Path() }
        func at(_ angle: Double, _ radius: CGFloat) -> CGPoint { CGPoint(x: centre.x + radius * CGFloat(cos(angle)), y: centre.y + radius * CGFloat(sin(angle))) }
        let round = min(11, (outer - inner) / 3, inner * CGFloat(b - a) / 2.6), o = Double(round / outer), i = Double(round / inner)
        return Path { p in
            p.move(to: at(a + o, outer))
            p.addArc(center: centre, radius: outer, startAngle: .radians(a + o), endAngle: .radians(b - o), clockwise: false)
            p.addQuadCurve(to: at(b, outer - round), control: at(b, outer))
            p.addLine(to: at(b, inner + round))
            p.addQuadCurve(to: at(b - i, inner), control: at(b, inner))
            p.addArc(center: centre, radius: inner, startAngle: .radians(b - i), endAngle: .radians(a + i), clockwise: true)
            p.addQuadCurve(to: at(a, inner + round), control: at(a, inner))
            p.addLine(to: at(a, outer - round))
            p.addQuadCurve(to: at(a + o, outer), control: at(a, outer))
            p.closeSubpath()
        }
    }
}

/// Where things are in the ring.
enum RingSpace {
    /// Bigger, for those who like more room to aim. (Settings → Files & Convert.)
    static var scale: CGFloat { Preferences.shared.bigRing ? 1.16 : 1 }
    static var inner: CGFloat { (86 * scale).rounded() }
    static var outer: CGFloat { (232 * scale).rounded() }
    static var height: CGFloat { outer + 12 }
    static let edge = 3.0

    /// From the left (180°) to the right (0°).
    static func angles(_ index: Int, of count: Int) -> (Double, Double) {
        let whole = 180 - 2 * edge, step = whole / Double(max(count, 1)), right = 180 - edge - step * Double(index + 1)
        return (right + 0.7, right + step - 0.7)
    }

    /// How far along the ring a point is, from 0 to 1. Nil in the middle and far outside.
    static func place(_ point: CGPoint, width: CGFloat) -> Double? {
        let dx = Double(point.x - width / 2), dy = Double(point.y), radius = hypot(dx, dy)
        guard radius > Double(inner) - 5, radius < Double(outer) + 34 else { return nil }
        let angle = atan2(max(dy, 0), dx) * 180 / .pi
        return min(max((180 - edge - angle) / (180 - 2 * edge), 0), 0.9999)
    }
}

/// The ring itself: your files in the middle, what can be made of them all around.
struct ConvertRing: View {
    @ObservedObject var ring: RingModel
    /// While you drag, slices are dropped on, not clicked.
    var isDrag = false
    var onChoose: (Recipe) -> Void = { _ in }

    var body: some View {
        ZStack(alignment: .top) {
            RingFan(ring: ring, onChoose: onChoose)
                .id("\(ring.kind.rawValue)-\(ring.ring.id)-\(ring.ring.slices.map(\.raw).joined(separator: " "))")
                .transition(.asymmetric(insertion: .identity, removal: .opacity.combined(with: .scale(scale: 0.94, anchor: .top))))
            RingHub(ring: ring, isDrag: isDrag)
        }
        .animation(.easeOut(duration: 0.16), value: ring.ring.id)
        .frame(width: RingSpace.outer * 2 + 24, height: RingSpace.height)
    }
}

private struct RingFan: View {
    @ObservedObject var ring: RingModel
    let onChoose: (Recipe) -> Void
    @State private var isOpen = false
    @State private var shown: Ring?
    @State private var entry = 0.5

    var body: some View {
        // (It keeps its own slices while it fades out for the next ring.)
        let now = shown ?? ring.ring, isCurrent = now == ring.ring
        ZStack {
            ForEach(Array(now.slices.enumerated()), id: \.offset) { index, slice in
                RingPiece(slice: slice, index: index, count: now.slices.count, isPointed: isCurrent && ring.pointed == slice, isOpen: isOpen, entry: entry, tint: RingTint.colour(ring.kind), bytes: bytes(slice)) {
                    let (a, b) = RingSpace.angles(index, of: now.slices.count)
                    if case .make(let id) = slice { if let recipe = Recipe.named(id) { onChoose(recipe) } } else { ring.go(slice, at: (180 - (a + b) / 2) / 180) }
                }
            }
        }
        .onAppear {
            shown = ring.ring
            entry = ring.entry
            // (One turn later, so that it starts folded.)
            DispatchQueue.main.async { isOpen = true }
        }
        .allowsHitTesting(isCurrent)
    }

    private func bytes(_ slice: Ring.Slice) -> Int? { if case .make(let id) = slice { return ring.estimates[id] } else { return nil } }
}

private struct RingPiece: View {
    let slice: Ring.Slice
    let index: Int
    let count: Int
    let isPointed: Bool
    let isOpen: Bool
    let entry: Double
    let tint: Color
    let bytes: Int?
    let action: () -> Void
    @Environment(\.onGlass) private var onGlass
    @Environment(\.accessibilityReduceMotion) private var isCalm

    private var label: (title: String, sub: String, symbol: String?, help: String) {
        switch slice {
        case .make(let id):
            guard let recipe = Recipe.named(id) else { return (id, "", nil, "") }
            // Formats are read faster as letters; what's done to a file, as a picture.
            let isFormat = recipe.label.count <= 5 && recipe.label == recipe.label.uppercased() || ["WebP", "WebM", "Word", "Excel", "Slides", "Opus", "WOFF2", "TTF / OTF", "TAR.GZ", "TAR.XZ", "TAR.ZST", "TAR.BZ2", "Markdown"].contains(recipe.label)
            return (recipe.label, bytes.map { formatBytes(Double($0)) } ?? recipe.sub, isFormat || bytes != nil ? nil : recipe.symbol, recipe.help)
        case .open(let id): return (Ring.named(id)?.title ?? "", "", Ring.named(id)?.symbol, "More")
        case .back: return ("Back", "", "chevron.up", "Back")
        }
    }
    private var isDoor: Bool { if case .make = slice { return false } else { return true } }

    var body: some View {
        let (a, b) = RingSpace.angles(index, of: count), start = 180 - 180 * entry, folded = isCalm ? false : !isOpen
        let shape = RingSlice(from: folded ? start - 0.6 : a, to: folded ? start + 0.6 : b, inner: RingSpace.inner, outer: folded ? RingSpace.inner + 40 : RingSpace.outer + (isPointed ? 9 : 0))
        let middle = (a + b) / 2 * .pi / 180, radius = RingSpace.inner + (RingSpace.outer - RingSpace.inner) * 0.56, room = radius * CGFloat((b - a) * .pi / 180), label = label
        Button(action: action) {
            ZStack {
                shape.fill(isPointed ? AnyShapeStyle(LinearGradient(colors: [isDoor ? .white.opacity(0.32) : tint, isDoor ? .white.opacity(0.2) : tint.opacity(0.78)], startPoint: .top, endPoint: .bottom))
                           : AnyShapeStyle(LinearGradient(colors: [.white.opacity(isDoor ? 0.05 : 0.105), .white.opacity(isDoor ? 0.03 : 0.06)], startPoint: .top, endPoint: .bottom)))
                    .background(shape.fill(.black.opacity(onGlass ? 0.22 : 0)))
                    .shadow(color: isPointed && !isDoor ? tint.opacity(0.5) : .clear, radius: 12, y: 3)
                shape.stroke(.white.opacity(isPointed ? 0.35 : onGlass ? 0.2 : 0.1), lineWidth: 0.75)
                VStack(spacing: 2) {
                    if let symbol = label.symbol { Image(systemName: Symbol.first(symbol, "circle.dashed")).font(.system(size: 16, weight: .semibold)).frame(height: 19) }
                    Text(label.title)
                        .font(.system(size: label.symbol == nil ? 14 : 11.5, weight: .bold, design: label.symbol == nil ? .rounded : .default))
                        .lineLimit(label.title.contains(" ") ? 2 : 1).minimumScaleFactor(0.6).multilineTextAlignment(.center)
                    if !label.sub.isEmpty { Text(label.sub).font(.system(size: 10, weight: .medium)).opacity(0.72).lineLimit(1).minimumScaleFactor(0.75).contentTransition(.numericText()) }
                }
                .foregroundStyle(.white.opacity(isPointed ? 1 : isDoor ? 0.7 : 0.92))
                .frame(width: max(room - 5, 30))
                .scaleEffect(isPointed ? 1.12 : 1)
                .offset(x: CGFloat(cos(middle)) * (radius + (isPointed ? 5 : 0)), y: CGFloat(sin(middle)) * (radius + (isPointed ? 5 : 0)) - RingSpace.height / 2)
                .opacity(isOpen ? 1 : 0)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label.title + (label.sub.isEmpty ? "" : " " + label.sub))
        .accessibilityHint(label.help)
        .zIndex(isPointed ? 1 : 0)
        // From where you came in, outwards.
        .animation(.spring(response: 0.4, dampingFraction: 0.8).delay(isCalm ? 0 : abs(Double(index) + 0.5 - entry * Double(count)) * 0.014), value: isOpen)
        .animation(.spring(response: 0.26, dampingFraction: 0.72), value: isPointed)
    }
}

/// The middle: what you're holding, and what would happen to it.
private struct RingHub: View {
    @ObservedObject var ring: RingModel
    let isDrag: Bool
    @Environment(\.onGlass) private var onGlass

    private struct Half: Shape {
        let radius: CGFloat
        func path(in rect: CGRect) -> Path { Path { p in p.addArc(center: CGPoint(x: rect.midX, y: rect.minY), radius: radius, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false); p.closeSubpath() } }
    }

    var body: some View {
        let recipe = ring.recipe, isIdle = ring.pointed == nil
        ZStack(alignment: .top) {
            Half(radius: RingSpace.inner - 6)
                .fill(.white.opacity(isIdle ? 0.1 : 0.06))
                .background(Half(radius: RingSpace.inner - 6).fill(.black.opacity(onGlass ? 0.25 : 0)))
            VStack(spacing: 3) {
                HoldStack(files: ring.files, kind: ring.kind, count: ring.count)
                    .frame(height: 30)
                Group {
                    if let recipe {
                        Text(ring.size.flatMap { Recipe.named($0) }.map { "\(recipe.label) · \($0.label)" } ?? recipe.label + (recipe.sub.isEmpty || recipe.sub.count > 6 ? "" : " " + recipe.sub))
                    } else if let title = ring.detail { Text(title) } else if let size = ring.size.flatMap({ Recipe.named($0) }) { Text("At \(size.label)") } else { Text(isDrag ? "Keep on Shelf" : ring.kind.count(ring.count)) }
                }
                .font(.system(size: 12, weight: .bold)).lineLimit(1)
                if let recipe, let detail = ring.detail { Text(detail).id(recipe.id).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.72)).lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.center).frame(width: 104) } else if isIdle { Text(ring.weight > 0 ? formatBytes(Double(ring.weight)) : " ").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.6)).contentTransition(.numericText()) }
            }
            .frame(width: 128, height: RingSpace.inner - 12, alignment: .top)
            .padding(.top, 4)
            .animation(.easeOut(duration: 0.12), value: ring.pointed)
        }
        .frame(width: RingSpace.inner * 2, height: RingSpace.inner, alignment: .top)
        .animation(.easeOut(duration: 0.18), value: isIdle)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Up to three of the files, fanned out a little.
struct HoldStack: View {
    let files: [URL]
    let kind: FileKind
    let count: Int

    var body: some View {
        if files.isEmpty {
            Image(systemName: kind.symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(kind.tint)
        } else {
            ZStack {
                ForEach(Array(files.prefix(3).enumerated().reversed()), id: \.element) { i, url in
                    FileThumbnail(url: url, size: 30)
                        .rotationEffect(.degrees(Double(i) * 8 - Double(min(files.count, 3) - 1) * 4))
                        .offset(x: CGFloat(i) * 5 - CGFloat(min(files.count, 3) - 1) * 2.5)
                }
            }
            .overlay(alignment: .topTrailing) {
                if count > 1 { Text("\(count)").font(.system(size: 9.5, weight: .bold)).monospacedDigit().padding(.horizontal, 4.5).padding(.vertical, 1).background(Capsule().fill(kind.tint)).offset(x: 11, y: -3) }
            }
        }
    }
}
