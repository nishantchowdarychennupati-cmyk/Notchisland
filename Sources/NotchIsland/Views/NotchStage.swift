import SwiftUI

/// The top of a Mac's screen with a living notch: it shows what the words below it are about.
struct NotchStage: View {
    enum Act: Equatable {
        case closed
        /// Open on the player, with these modules in its row.
        case open([IslandTab])
        /// The volume beside the notch.
        case level(Double)
        case ring
        /// What came out of the ring.
        case made
        /// Search, with what's been typed and what it found.
        case search(String, [Line])
    }

    /// One thing Search has found.
    struct Line: Equatable {
        var app: String?
        var symbol = ""
        var color = Color.orange
        let title: String
        var detail = ""
        let verb: String
    }

    let act: Act
    let style: IslandStyle
    var accent = Color(red: 1, green: 0.62, blue: 0.36)
    var ring: RingModel?
    /// The file that's being dragged, from 0 (at the bottom of the stage) to 1 (in the ring).
    var flight: CGFloat? = nil

    private static let notch = CGSize(width: 124, height: 28)
    private static let scale: CGFloat = 0.78

    private var size: CGSize {
        switch act {
        case .closed: return Self.notch
        case .open(let tabs): return CGSize(width: min(max(Self.notch.width + 2 * (CGFloat(tabs.count) * step(tabs.count) + 20), 420), 512), height: 134)
        case .level: return CGSize(width: Self.notch.width + 176, height: Self.notch.height)
        case .ring: return CGSize(width: (RingSpace.outer * 2 + 24) * Self.scale + 26, height: Self.notch.height + RingSpace.height * Self.scale + 6)
        case .made: return CGSize(width: 324, height: 92)
        case .search(_, let lines): return CGSize(width: 430, height: 80 + CGFloat(lines.count) * 36 + (lines.isEmpty ? 0 : 10))
        }
    }
    /// Room for a module in the row. (The window's own buttons stay free on the left.)
    private func step(_ count: Int) -> CGFloat { min(20, 172 / CGFloat(max(count, 1))) }
    private var isOpen: Bool { switch act { case .closed, .level: return false; default: return true } }

    var body: some View {
        let shape = NotchShape(topRadius: isOpen ? 11 : 6, bottomRadius: isOpen ? 26 : 10)
        ZStack(alignment: .top) {
            Dusk()
            menuBar
            if let flight { SamplePhoto(width: 58).rotationEffect(.degrees(Double(flight) * 7 - 7)).shadow(color: .black.opacity(0.35), radius: 8, y: 5).modifier(Flight(at: flight)).opacity(flight > 0.98 ? 0 : 1) }
            ZStack(alignment: .top) {
                IslandBackground(shape: shape, style: style, dim: 0.34, isOpen: isOpen, notchHeight: Self.notch.height, accent: accent, dropTargeted: false)
                content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.horizontal, 11)
            }
            .frame(width: size.width + 22, height: size.height, alignment: .top)
            // (One outline for both, so nothing shows outside it while it grows.)
            .clipShape(shape)
            .shadow(color: .black.opacity(isOpen ? 0.38 : 0), radius: 22, y: 12)
            // The camera housing itself never moves.
            NotchShape(topRadius: 6, bottomRadius: 10).fill(.black).frame(width: Self.notch.width + 12, height: Self.notch.height)
        }
        .frame(maxWidth: .infinity)
        .clipped()
        .environment(\.colorScheme, .dark)
        .animation(isOpen ? Motion.page : .spring(response: 0.38, dampingFraction: 0.92), value: act)
        .accessibilityHidden(true)
    }

    private var menuBar: some View {
        HStack(spacing: 13) {
            Spacer()
            // (The open island reaches over these. Half an icon beside it would look like a mistake.)
            Group { Image(systemName: "wifi"); Image(systemName: "battery.75percent") }.opacity(isOpen ? 0 : 1)
            Text(Date.now, format: .dateTime.hour().minute())
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 18)
        .frame(height: Self.notch.height)
    }

    @ViewBuilder private var content: some View {
        switch act {
        case .closed: EmptyView()
        case .open(let tabs):
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(tabs) { tab in
                            Image(systemName: tab.symbol).font(.system(size: min(9.5, step(tabs.count) * 0.52), weight: .semibold))
                                .foregroundStyle(.white.opacity(tab == tabs.first ? 1 : 0.6))
                                .frame(width: step(tabs.count), height: 17)
                                .background(Capsule().fill(.white.opacity(tab == tabs.first ? 0.2 : 0)))
                                .transition(.scale(scale: 0.3).combined(with: .opacity))
                        }
                    }
                    .padding(.leading, 13)
                    Spacer(minLength: Self.notch.width)
                    HStack(spacing: 9) { Image(systemName: "battery.75percent"); Image(systemName: "gearshape.fill") }
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.7)).padding(.trailing, 16)
                }
                .frame(height: Self.notch.height + 6)
                player.padding(.horizontal, 20).padding(.top, 9)
            }
            .animation(Motion.move, value: tabs)
            .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
        case .level(let level):
            HStack {
                Image(systemName: "speaker.wave.2.fill", variableValue: level).font(.system(size: 13, weight: .semibold)).frame(width: 82)
                Spacer()
                Capsule().fill(.white.opacity(0.25)).frame(width: 62, height: 5)
                    .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 62 * level) }
                    .frame(width: 82)
            }
            .frame(height: Self.notch.height)
            .transition(.opacity)
        case .ring:
            if let ring {
                ConvertRing(ring: ring).scaleEffect(Self.scale, anchor: .top)
                    .frame(width: (RingSpace.outer * 2 + 24) * Self.scale, height: RingSpace.height * Self.scale, alignment: .top)
                    .allowsHitTesting(false)
                    .padding(.top, Self.notch.height + 2)
                    .transition(.opacity)
            }
        case .search(let text, let lines):
            VStack(spacing: 0) {
                HStack(spacing: 11) {
                    ZStack {
                        if let app = lines.first?.app { AppIcon(path: app).frame(width: 24, height: 24).transition(.scale(scale: 0.7).combined(with: .opacity)) } else {
                            Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    .frame(width: 24)
                    Text(text.isEmpty ? "Search or ask" : text).font(.system(size: 18, weight: .medium)).foregroundStyle(.white.opacity(text.isEmpty ? 0.4 : 1))
                        .overlay(alignment: text.isEmpty ? .leading : .trailing) { Rectangle().fill(.white).frame(width: 1.5, height: 21).offset(x: text.isEmpty ? -2 : 3) }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20).frame(height: 44)
                ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                    HStack(spacing: 10) {
                        if let app = line.app { AppIcon(path: app).frame(width: 22, height: 22) } else {
                            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(line.color.gradient).overlay { Image(systemName: line.symbol).font(.system(size: 11, weight: .semibold)) }.frame(width: 22, height: 22)
                        }
                        // (The next result takes the place of the last one, without the two showing through each other.)
                        Text(line.title).font(.system(size: 13, weight: .semibold)).contentTransition(.identity)
                        Text(line.detail).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.55)).contentTransition(.identity)
                        Spacer(minLength: 0)
                        Text(line.verb).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(i == 0 ? 0.8 : 0.4))
                        if i == 0 { Image(systemName: "return").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.7)) }
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 10).frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(i == 0 ? 0.15 : 0)).padding(.vertical, 1))
                    .padding(.horizontal, 9)
                }
                .transition(.opacity)
            }
            .padding(.top, Self.notch.height + 4)
            .transition(.opacity)
        case .made:
            HStack(spacing: 12) {
                SamplePhoto(width: 50)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Lisbon.webp").font(.system(size: 13, weight: .semibold))
                    Text("4.8 MB → 610 KB").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.65)).monospacedDigit()
                }
                Spacer(minLength: 0)
                Image(systemName: "checkmark.circle.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(.green)
            }
            .padding(.horizontal, 22)
            .padding(.top, Self.notch.height + 9)
            .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
        }
    }

    private var player: some View {
        HStack(spacing: 14) {
            Cover().frame(width: 74, height: 74).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).shadow(color: .black.opacity(0.35), radius: 7, y: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Golden Hour Drive").font(.system(size: 14, weight: .bold))
                Text("The Midnight Coast").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.62))
                Spacer(minLength: 0)
                Capsule().fill(.white.opacity(0.2)).frame(height: 4).overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(accent).frame(width: g.size.width * 0.38) } }
                HStack(spacing: 16) { Image(systemName: "backward.fill"); Image(systemName: "pause.fill").font(.system(size: 16)); Image(systemName: "forward.fill") }
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).padding(.top, 6)
            }
            .frame(height: 74)
        }
    }
}

/// Up in an arc from the lower left to the notch.
private struct Flight: ViewModifier, Animatable {
    var at: CGFloat
    var animatableData: CGFloat { get { at } set { at = newValue } }
    func body(content: Content) -> some View {
        let left = 1 - at
        content.offset(x: -190 * left * left - 70 * at * left, y: 36 + 150 * left).scaleEffect(0.62 + 0.38 * left, anchor: .top)
    }
}

/// An evening sky.
private struct Dusk: View {
    var body: some View {
        if #available(macOS 15, *) {
            MeshGradient(width: 3, height: 3, points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.44, 0.56], [1, 0.42], [0, 1], [0.5, 1], [1, 1]], colors: [
                Color(red: 0.1, green: 0.13, blue: 0.4), Color(red: 0.2, green: 0.2, blue: 0.56), Color(red: 0.12, green: 0.17, blue: 0.47),
                Color(red: 0.4, green: 0.27, blue: 0.7), Color(red: 0.78, green: 0.32, blue: 0.56), Color(red: 0.3, green: 0.32, blue: 0.75),
                Color(red: 0.98, green: 0.52, blue: 0.4), Color(red: 1, green: 0.74, blue: 0.48), Color(red: 0.88, green: 0.36, blue: 0.5)
            ])
        } else {
            LinearGradient(colors: [Color(red: 0.12, green: 0.16, blue: 0.46), Color(red: 0.62, green: 0.3, blue: 0.62), Color(red: 1, green: 0.66, blue: 0.46)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// A record cover: the sun going down behind a hill.
private struct Cover: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                LinearGradient(colors: [Color(red: 0.99, green: 0.55, blue: 0.4), Color(red: 1, green: 0.78, blue: 0.5)], startPoint: .top, endPoint: .bottom)
                Circle().fill(Color(red: 1, green: 0.93, blue: 0.74)).frame(width: w * 0.42).position(x: w * 0.62, y: h * 0.45)
                Path { p in p.move(to: CGPoint(x: 0, y: h * 0.74)); p.addQuadCurve(to: CGPoint(x: w, y: h * 0.62), control: CGPoint(x: w * 0.42, y: h * 0.4)); p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0, y: h)) }.fill(Color(red: 0.36, green: 0.17, blue: 0.42))
                Path { p in p.move(to: CGPoint(x: 0, y: h * 0.86)); p.addQuadCurve(to: CGPoint(x: w, y: h * 0.84), control: CGPoint(x: w * 0.66, y: h * 0.62)); p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0, y: h)) }.fill(Color(red: 0.2, green: 0.1, blue: 0.3))
            }
        }
    }
}

private struct SamplePhoto: View {
    let width: CGFloat
    var body: some View {
        Cover().frame(width: width, height: width * 0.72).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .padding(3).background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white))
    }
}
