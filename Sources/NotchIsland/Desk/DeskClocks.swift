import SwiftUI

/// What every look is given.
struct DeskContext {
    let model: IslandModel
    let store: DeskStore
    let style: DeskStyle
    let size: CGSize
    /// A hundredth of the height the layout is measured in.
    var u: CGFloat { min(size.height, size.width * 0.64) / 100 }
    /// Small pictures in Settings and the studio don't start anything.
    var isStill = false
    var animate: Bool { !isStill && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}

/// Text in the chosen typeface, or lit segments for the LCD.
struct DeskDigits: View {
    let text: String
    let size: CGFloat
    let style: DeskStyle
    var weight: Font.Weight = .semibold
    var color: Color?

    var body: some View {
        if style.font == .segments {
            SegmentText(text: text, height: size * 0.74 * style.scale, color: color ?? style.text)
        } else {
            Text(text).font(style.big(size, weight)).monospacedDigit().foregroundStyle(color ?? style.text).lineLimit(1).fixedSize()
        }
    }
}

/// Seven-segment figures.
struct SegmentText: View {
    let text: String
    let height: CGFloat
    let color: Color
    private static let lit: [Character: [Int]] = ["0": [0, 1, 2, 4, 5, 6], "1": [2, 5], "2": [0, 2, 3, 4, 6], "3": [0, 2, 3, 5, 6], "4": [1, 2, 3, 5], "5": [0, 1, 3, 5, 6],
                                                  "6": [0, 1, 3, 4, 5, 6], "7": [0, 2, 5], "8": [0, 1, 2, 3, 4, 5, 6], "9": [0, 1, 2, 3, 5, 6], "-": [3]]

    var body: some View {
        HStack(spacing: height * 0.13) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, c in
                if c == ":" {
                    VStack(spacing: height * 0.24) { ForEach(0..<2, id: \.self) { _ in RoundedRectangle(cornerRadius: height * 0.02).fill(color).frame(width: height * 0.1, height: height * 0.1) } }
                        .frame(height: height)
                } else {
                    Canvas { context, size in
                        for part in 0..<7 {
                            context.fill(Self.path(part, size), with: .color(color.opacity(Self.lit[c]?.contains(part) == true ? 1 : 0.07)))
                        }
                    }
                    .frame(width: height * 0.52, height: height)
                }
            }
        }
    }

    private static func path(_ part: Int, _ s: CGSize) -> Path {
        let t = s.height * 0.115, g = t * 0.12, w = s.width, h = s.height
        func across(_ y: CGFloat) -> Path {
            Path { p in p.addLines([CGPoint(x: t / 2 + g, y: y), CGPoint(x: t + g, y: y - t / 2), CGPoint(x: w - t - g, y: y - t / 2), CGPoint(x: w - t / 2 - g, y: y), CGPoint(x: w - t - g, y: y + t / 2), CGPoint(x: t + g, y: y + t / 2)]); p.closeSubpath() }
        }
        func down(_ x: CGFloat, _ from: CGFloat, _ to: CGFloat) -> Path {
            Path { p in p.addLines([CGPoint(x: x, y: from + g), CGPoint(x: x + t / 2, y: from + t / 2 + g), CGPoint(x: x + t / 2, y: to - t / 2 - g), CGPoint(x: x, y: to - g), CGPoint(x: x - t / 2, y: to - t / 2 - g), CGPoint(x: x - t / 2, y: from + t / 2 + g)]); p.closeSubpath() }
        }
        switch part {
        case 0: return across(t / 2)
        case 1: return down(t / 2, t / 2, h / 2)
        case 2: return down(w - t / 2, t / 2, h / 2)
        case 3: return across(h / 2)
        case 4: return down(t / 2, h / 2, h - t / 2)
        case 5: return down(w - t / 2, h / 2, h - t / 2)
        default: return across(h - t / 2)
        }
    }
}

private func longDate(_ date: Date) -> String { date.formatted(.dateTime.weekday(.wide).day().month(.wide)) }

// MARK: - Clocks

struct ClockLook: View {
    let c: DeskContext
    let look: DeskLook
    let now: Date

    var body: some View {
        let s = c.style, u = c.u
        switch look {
        case .flip:
            VStack(spacing: 5 * u) {
                HStack(spacing: 4 * u) {
                    FlipCard(text: s.hourText(now), width: 58 * u, height: 62 * u, c: c)
                    FlipCard(text: s.minuteText(now), width: 58 * u, height: 62 * u, c: c)
                }
                Text(longDate(now)).font(s.big(5 * u, .medium)).foregroundStyle(s.dim)
            }
        case .digital:
            VStack(spacing: 2 * u) {
                HStack(alignment: .lastTextBaseline, spacing: 2 * u) {
                    DeskDigits(text: s.time(now), size: 43 * u, style: s)
                    if s.seconds { DeskDigits(text: seconds, size: 12 * u, style: s, color: s.accent) }
                }
                Text(longDate(now)).font(s.big(6.4 * u, .medium)).foregroundStyle(s.dim)
            }
        case .glass: GlassClock(c: c, now: now)
        case .editorial:
            HStack(alignment: .top, spacing: 4 * u) {
                Text(s.hourText(now)).font(s.big(68 * u, .heavy)).monospacedDigit().fixedSize().foregroundStyle(s.text)
                VStack(alignment: .leading, spacing: 3 * u) {
                    Text(s.minuteText(now)).font(s.big(32 * u, .heavy)).monospacedDigit().fixedSize().foregroundStyle(s.text)
                    Rectangle().fill(s.accent).frame(width: 20 * u, height: 2.2 * u)
                    Text(now.formatted(.dateTime.weekday(.wide))).font(s.big(5.4 * u, .bold)).foregroundStyle(s.text)
                    Text(now.formatted(.dateTime.day().month(.wide))).font(s.big(5 * u, .medium)).foregroundStyle(s.dim)
                }
                .padding(.top, 8 * u)
            }
        case .dots:
            VStack(spacing: 9 * u) {
                DotText(text: s.time(now), cell: 4.2 * u, color: s.accent, columns: 32)
                Text(longDate(now).uppercased()).font(.system(size: 3.8 * u, weight: .semibold, design: .monospaced)).tracking(1.2 * u).foregroundStyle(s.dim)
            }
        case .words: WordClock(now: now, size: 7.4 * u, style: s)
        case .solar: SunMoonClock(c: c, now: now)
        case .stacked:
            HStack(spacing: 14 * u) {
                VStack(spacing: -7 * u) {
                    DeskDigits(text: s.hourText(now), size: 53 * u, style: s, weight: .bold)
                    DeskDigits(text: s.minuteText(now), size: 53 * u, style: s, weight: .bold, color: s.accent)
                }
                VStack(alignment: .leading, spacing: u) {
                    Text(now.formatted(.dateTime.weekday(.wide))).font(s.big(8 * u)).foregroundStyle(s.text)
                    Text(now.formatted(.dateTime.day().month(.wide))).font(s.big(8 * u, .medium)).foregroundStyle(s.dim)
                }
            }
        case .bedside:
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(now.formatted(.dateTime.weekday(.wide))).font(s.big(7.4 * u)).foregroundStyle(s.accent)
                    DeskDigits(text: s.time(now), size: 26 * u, style: s)
                }
                .frame(maxWidth: .infinity)
                Rectangle().fill(s.faint).frame(width: 1.5, height: 60 * u)
                DeskMonth(c: c, now: now, cell: 8.6 * u).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 3 * u)
        case .bubbles:
            let digits = Array(s.hourText(now) + s.minuteText(now)).map(String.init)
            HStack(spacing: -7 * u) {
                ForEach(digits.indices, id: \.self) { i in bubble(digits[i], i, digits.count) }
            }
            .compositingGroup()
            .animation(.spring(response: 0.6, dampingFraction: 0.7), value: digits)
        default: EmptyView()
        }
    }

    private static let bubbleColors = ["#FF6B8B", "#FFB547", "#3FC1C9", "#8E7CFF"].map { Color(hex: $0) ?? .pink }

    private func bubble(_ digit: String, _ i: Int, _ count: Int) -> some View {
        let s = c.style, up: CGFloat = i % 2 == 0 ? -4 : 4
        let color: Color = s.night ? s.text.opacity(i % 2 == 0 ? 1 : 0.7) : Self.bubbleColors[(i + 4 - count) % 4]
        return Text(digit)
            .font(.system(size: 70 * c.u * s.scale, weight: .black, design: .rounded))
            .foregroundStyle(color.opacity(0.88))
            .blendMode(s.night ? .normal : .hardLight)
            .offset(y: up * c.u)
            .contentTransition(.numericText())
    }

    private var seconds: String { String(format: "%02d", Calendar.current.component(.second, from: now)) }
}

/// A split card. The top half falls as the number changes.
private struct FlipCard: View {
    let text: String
    let width: CGFloat, height: CGFloat
    let c: DeskContext
    @State private var shown = ""
    @State private var old = ""
    @State private var fall = 1.0

    var body: some View {
        ZStack {
            half(shown.isEmpty ? text : shown, top: true)
            half(fall < 1 ? old : shown.isEmpty ? text : shown, top: false)
            // The old top half falls to the middle, then the new bottom half carries on.
            if fall < 0.5 {
                half(old, top: true).modifier(FlipTurn(angle: -180 * fall)).brightness(-0.25 * fall)
            } else if fall < 1 {
                half(shown, top: false).modifier(FlipTurn(angle: 180 * (1 - fall))).brightness(-0.25 * (1 - fall))
            }
            Rectangle().fill(.black.opacity(0.75)).frame(width: width, height: max(height * 0.008, 1))
        }
        .frame(width: width, height: height)
        .onAppear { shown = text }
        .onChange(of: text) { _, new in
            old = shown
            shown = new
            guard c.animate else { return }
            fall = 0
            withAnimation(.timingCurve(0.45, 0.05, 0.35, 1, duration: 0.62)) { fall = 1 }
            if c.store.s.flipTick && !c.style.night { Chime.play(.tick, volume: c.store.s.chimeVolume * 0.5) }
        }
    }

    private func half(_ value: String, top: Bool) -> some View {
        let s = c.style, dark = s.night
        return ZStack {
            RoundedRectangle(cornerRadius: height * 0.09, style: .continuous)
                .fill(LinearGradient(colors: dark ? [Color(white: 0.05), Color(white: 0.03)] : [s.text.opacity(0.15), s.text.opacity(0.09)], startPoint: .top, endPoint: .bottom))
                .background(RoundedRectangle(cornerRadius: height * 0.09, style: .continuous).fill(s.back))
            Text(value).font(s.font == .segments ? .system(size: height * 0.72, weight: .bold, design: .rounded) : s.font.font(height * 0.72, .bold)).monospacedDigit()
                .foregroundStyle(s.text).minimumScaleFactor(0.5).lineLimit(1).padding(.horizontal, width * 0.05)
        }
        .frame(width: width, height: height)
        .mask(alignment: top ? .top : .bottom) { Rectangle().frame(height: height / 2) }
    }
}

private struct FlipTurn: ViewModifier {
    let angle: Double
    func body(content: Content) -> some View { content.rotation3DEffect(.degrees(angle), axis: (1, 0, 0), anchor: .center, perspective: 0.35) }
}

/// Clear figures in front of slowly drifting colour.
private struct GlassClock: View {
    let c: DeskContext
    let now: Date
    @State private var drift = false

    var body: some View {
        let s = c.style, u = c.u
        let colors: [Color] = s.night ? [s.text, s.text.opacity(0.6), s.text] : [s.accent, Color(hex: "#E754A0")!, Color(hex: "#4B7BFF")!]
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(RadialGradient(colors: [colors[i].opacity(0.75), colors[i].opacity(0)], center: .center, startRadius: 0, endRadius: 38 * u))
                    .frame(width: 80 * u, height: 80 * u)
                    .offset(x: CGFloat(i - 1) * 42 * u + (drift ? 12 : -12) * u * (i == 1 ? -1 : 1), y: (i == 1 ? 14 : -8) * u + (drift ? -8 : 8) * u)
            }
            VStack(spacing: 2 * u) {
                Text(s.time(now)).font(s.big(44 * u, .bold)).monospacedDigit().fixedSize()
                    .foregroundStyle(LinearGradient(colors: [s.text.opacity(0.95), s.text.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                    .overlay {
                        Text(s.time(now)).font(s.big(44 * u, .bold)).monospacedDigit().fixedSize().foregroundStyle(.clear)
                            .background(LinearGradient(colors: [.white.opacity(0.5), .clear, .white.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .mask(Text(s.time(now)).font(s.big(44 * u, .bold)).monospacedDigit().fixedSize())
                    }
                    .shadow(color: .black.opacity(0.2), radius: 2 * u, y: u)
                Text(longDate(now)).font(s.big(6 * u, .medium)).foregroundStyle(s.text.opacity(0.75))
            }
        }
        .onAppear { if c.animate && !s.night { withAnimation(.easeInOut(duration: 24).repeatForever(autoreverses: true)) { drift = true } } }
    }
}

/// Figures made of lamps, on a panel of unlit ones.
struct DotText: View {
    let text: String
    let cell: CGFloat
    let color: Color
    var columns = 0
    static let glyphs: [Character: [Int]] = ["0": [14, 17, 17, 17, 17, 17, 14], "1": [4, 12, 4, 4, 4, 4, 14], "2": [14, 17, 1, 6, 8, 16, 31], "3": [14, 17, 1, 6, 1, 17, 14], "4": [2, 6, 10, 18, 31, 2, 2],
                                             "5": [31, 16, 30, 1, 1, 17, 14], "6": [6, 8, 16, 30, 17, 17, 14], "7": [31, 1, 2, 4, 8, 8, 8], "8": [14, 17, 17, 14, 17, 17, 14], "9": [14, 17, 17, 15, 1, 2, 12], ":": [0, 1, 1, 0, 1, 1, 0]]

    var body: some View {
        let widths = text.map { $0 == ":" ? 1 : 5 }, used = widths.reduce(0, +) + max(text.count - 1, 0)
        let across = max(columns, used + 2), start = (across - used) / 2
        Canvas { context, _ in
            var lit = Set<Int>(), x = start
            for (i, ch) in text.enumerated() {
                for (row, bits) in (Self.glyphs[ch] ?? []).enumerated() { for b in 0..<widths[i] where bits & (1 << (widths[i] - 1 - b)) != 0 { lit.insert((row + 1) * 1000 + x + b) } }
                x += widths[i] + 1
            }
            for row in 0..<9 {
                for column in 0..<across {
                    let on = lit.contains(row * 1000 + column), r = CGRect(x: (CGFloat(column) + 0.12) * cell, y: (CGFloat(row) + 0.12) * cell, width: cell * 0.76, height: cell * 0.76)
                    if on { context.fill(Path(ellipseIn: r.insetBy(dx: -cell * 0.24, dy: -cell * 0.24)), with: .color(color.opacity(0.2))) }
                    context.fill(Path(ellipseIn: r), with: .color(on ? color : color.opacity(0.09)))
                }
            }
        }
        .frame(width: CGFloat(across) * cell, height: 9 * cell)
    }
}

/// The time as words picked out of a panel.
struct WordClock: View {
    let now: Date
    let size: CGFloat
    let style: DeskStyle
    private static let rows = [["IT", "IS", "ABOUT", "HALF"], ["TWENTY", "FIVE", "TEN"], ["QUARTER", "MINUTES"], ["PAST", "TO", "SEVEN", "ONE"], ["ELEVEN", "TWO", "EIGHT"], ["THREE", "TWELVE", "SIX"], ["FOUR", "NINE", "FIVE", "TEN"], ["O’CLOCK", "EXACTLY"]]

    static func sentence(_ date: Date) -> String {
        let (h, m) = parts(date)
        let hours = ["twelve", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven"], hour = hours[(m > 30 ? h + 1 : h) % 12]
        switch m {
        case 0: return "\(hour) o’clock"
        case 15: return "quarter past \(hour)"
        case 30: return "half past \(hour)"
        case 45: return "quarter to \(hour)"
        default:
            let name = [5: "five", 10: "ten", 20: "twenty", 25: "twenty-five"][m > 30 ? 60 - m : m] ?? ""
            return "\(name) \(m > 30 ? "to" : "past") \(hour)"
        }
    }

    /// To the five minutes just gone.
    private static func parts(_ date: Date) -> (Int, Int) { (Calendar.current.component(.hour, from: date), Calendar.current.component(.minute, from: date) / 5 * 5) }

    private var lit: Set<String> {
        let (h, m) = Self.parts(now), over = Calendar.current.component(.minute, from: now) % 5
        var on: Set<String> = ["0-0", "0-1"]
        if m == 0 { on.insert("7-0") } else { on.insert(m > 30 ? "3-1" : "3-0") }
        switch m > 30 ? 60 - m : m {
        case 5: on.formUnion(["1-1", "2-1"])
        case 10: on.formUnion(["1-2", "2-1"])
        case 15: on.insert("2-0")
        case 20: on.formUnion(["1-0", "2-1"])
        case 25: on.formUnion(["1-0", "1-1", "2-1"])
        case 30: on.insert("0-3")
        default: break
        }
        on.insert(["5-1", "3-3", "4-1", "5-0", "6-0", "6-2", "5-2", "3-2", "4-2", "6-1", "6-3", "4-0"][(m > 30 ? h + 1 : h) % 12])
        if m == 0 && over == 0 { on.insert("7-1") }
        return on
    }

    var body: some View {
        let lit = self.lit, over = Calendar.current.component(.minute, from: now) % 5
        VStack(alignment: .leading, spacing: size * 0.34) {
            ForEach(Array(Self.rows.enumerated()), id: \.offset) { y, row in
                HStack(spacing: size * 0.55) {
                    ForEach(Array(row.enumerated()), id: \.offset) { x, word in
                        let on = lit.contains("\(y)-\(x)")
                        Text(word).font(.system(size: size, weight: .bold, design: style.font == .serif ? .serif : .rounded)).tracking(size * 0.2)
                            .foregroundStyle(on ? style.text : style.text.opacity(0.09))
                            .shadow(color: on ? style.accent.opacity(0.7) : .clear, radius: size * 0.3)
                    }
                }
            }
            HStack(spacing: size * 0.5) { ForEach(0..<4, id: \.self) { i in Circle().fill(i < over ? style.accent : style.text.opacity(0.09)).frame(width: size * 0.3, height: size * 0.3) } }.padding(.top, size * 0.3)
        }
        .fixedSize()
        .animation(.easeInOut(duration: 0.8), value: lit)
    }
}

/// The sun on its way over a planet by day, tonight's moon after dark.
private struct SunMoonClock: View {
    let c: DeskContext
    let now: Date

    var body: some View {
        let s = c.style, u = c.u, w = c.size.width, h = c.size.height
        let sky = DeskSun.today(c.model, now), up = sky.map { now >= $0.rise && now < $0.set } ?? (6..<18).contains(Calendar.current.component(.hour, from: now))
        let part = sky.map { min(max(now.timeIntervalSince($0.rise) / max($0.set.timeIntervalSince($0.rise), 1), 0), 1) } ?? 0.5
        ZStack {
            Color.black
            Canvas { context, size in
                var seed = SeededRandom(seed: 11)
                for _ in 0..<150 { let r = CGFloat(seed.next(in: 0.4...1.5)); context.fill(Path(ellipseIn: CGRect(x: size.width * seed.next(in: 0...1), y: size.height * seed.next(in: 0...0.8), width: r, height: r)), with: .color(.white.opacity(Double(seed.next(in: 0.1...0.6)) * (up ? 0.35 : 1)))) }
            }
            if up && !s.night {
                let x = w * (0.12 + 0.76 * part), y = h * (0.52 - 0.36 * sin(part * .pi)), warm = 1 - sin(part * .pi)
                Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.8 - 0.3 * warm, blue: 0.5 - 0.35 * warm).opacity(0.55), .clear], center: .center, startRadius: 0, endRadius: 42 * u)).frame(width: 84 * u, height: 84 * u).position(x: x, y: y)
                Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.97, blue: 0.88), Color(red: 1, green: 0.78 - 0.25 * warm, blue: 0.42 - 0.25 * warm)], center: .init(x: 0.42, y: 0.4), startRadius: 0, endRadius: 7 * u)).frame(width: 13 * u, height: 13 * u).position(x: x, y: y)
            } else {
                MoonDisc(phase: SkyMath.moon(at: now), tint: s.night ? s.text : .white).frame(width: 15 * u, height: 15 * u).position(x: w / 2, y: h * 0.17)
            }
            // The planet's edge, lit from above.
            Ellipse().fill(RadialGradient(colors: [Color(red: 0.05, green: 0.12, blue: 0.24), Color(red: 0.02, green: 0.05, blue: 0.12), .black], center: .init(x: 0.3 + 0.4 * part, y: 0), startRadius: 0, endRadius: h * 0.62))
                .overlay(Ellipse().strokeBorder(LinearGradient(colors: [(s.night ? s.text : Color(red: 0.5, green: 0.8, blue: 1)).opacity(up ? 0.95 : 0.5), .clear], startPoint: .top, endPoint: .center), lineWidth: 0.6 * u))
                .shadow(color: (s.night ? s.text : Color(red: 0.25, green: 0.6, blue: 1)).opacity(up ? 0.85 : 0.4), radius: 5 * u)
                .frame(width: w * 1.5, height: h * 1.2).position(x: w / 2, y: h * 1.37)
            VStack(spacing: u) {
                Text(s.time(now)).font(s.big(28 * u)).monospacedDigit().foregroundStyle(s.night ? s.text : .white)
                Text(longDate(now) + (sky.map { " · \(up ? "Sunset" : "Sunrise") \(s.clock(up ? $0.set : ($0.rise > now ? $0.rise : $0.rise.addingTimeInterval(86400))))" } ?? "")).font(s.big(3.6 * u, .medium)).foregroundStyle((s.night ? s.text : .white).opacity(0.6))
            }
            .offset(y: 2 * u)
        }
    }
}

enum DeskSun {
    /// Today's sunrise and sunset where the forecast is for.
    static func today(_ model: IslandModel, _ now: Date) -> (rise: Date, set: Date)? {
        guard let place = model.weather.coordinate else { return nil }
        return SkyMath.sun(on: now, latitude: place.latitude, longitude: place.longitude)
    }
}

struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next(in range: ClosedRange<Double>) -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return range.lowerBound + Double(state % 100_000) / 100_000 * (range.upperBound - range.lowerBound)
    }
}

/// The moon as it is tonight.
struct MoonDisc: View {
    let phase: Double
    var tint = Color.white

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2, m = CGPoint(x: size.width / 2, y: size.height / 2), whole = CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2)
            context.fill(Path(ellipseIn: whole), with: .color(tint.opacity(0.09)))
            // The lit side is a half circle closed by an ellipse.
            let light = cos(phase * 2 * .pi), waxing = phase < 0.5
            var lit = Path()
            lit.addArc(center: m, radius: r, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: !waxing)
            let steps = 40
            for i in 0...steps { let a = Double.pi / 2 - Double(i) / Double(steps) * .pi; lit.addLine(to: CGPoint(x: m.x + r * CGFloat(cos(a) * light) * (waxing ? 1 : -1), y: m.y + r * CGFloat(sin(a)))) }
            lit.closeSubpath()
            context.clip(to: lit)
            context.fill(Path(ellipseIn: whole), with: .radialGradient(Gradient(colors: [tint, tint.opacity(0.72)]), center: CGPoint(x: m.x - r * 0.2, y: m.y - r * 0.25), startRadius: 0, endRadius: r * 1.3))
            for (x, y, w) in [(-0.32, -0.3, 0.3), (0.18, -0.42, 0.22), (0.3, 0.02, 0.26), (-0.12, 0.12, 0.17), (-0.42, 0.3, 0.13), (0.08, 0.48, 0.2), (0.44, 0.4, 0.09)] {
                context.fill(Path(ellipseIn: CGRect(x: m.x + r * (x - w / 2), y: m.y + r * (y - w / 2), width: r * w * 1.15, height: r * w)), with: .color(.black.opacity(0.13)))
            }
        }
    }
}

/// A month of days with today ringed and busy days marked.
struct DeskMonth: View {
    let c: DeskContext
    let now: Date
    let cell: CGFloat
    var title = true

    var body: some View {
        let s = c.style, cal = Calendar.current
        let first = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7, count = cal.range(of: .day, in: .month, for: now)?.count ?? 30, today = cal.component(.day, from: now)
        let names = (0..<7).map { cal.veryShortStandaloneWeekdaySymbols[($0 + cal.firstWeekday - 1) % 7] }
        VStack(alignment: .leading, spacing: cell * 0.14) {
            if title { Text(now.formatted(.dateTime.month(.wide))).font(s.big(cell * 0.72)).foregroundStyle(s.accent).padding(.leading, cell * 0.2) }
            HStack(spacing: 0) { ForEach(0..<7, id: \.self) { Text(names[$0]).font(.system(size: cell * 0.36, weight: .semibold)).foregroundStyle(s.dim).frame(width: cell) } }
            ForEach(0..<6, id: \.self) { row in
                if row * 7 < lead + count {
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            let day = row * 7 + column - lead + 1
                            Text(day > 0 && day <= count ? "\(day)" : " ")
                                .font(.system(size: cell * 0.44, weight: day == today ? .bold : .medium, design: .rounded)).monospacedDigit()
                                .foregroundStyle(day == today ? (s.night ? .black : s.back) : (day < today ? s.dim : s.text))
                                .frame(width: cell, height: cell * 0.78)
                                .background { if day == today { Circle().fill(s.accent).frame(width: cell * 0.78, height: cell * 0.78) } }
                        }
                    }
                }
            }
        }
        .fixedSize()
    }
}

// MARK: - Dials

struct Dial: View {
    let look: DeskLook
    let now: Date
    let style: DeskStyle
    var zone = TimeZone.current
    var plate = true

    var body: some View {
        Canvas { context, size in draw(context, size) }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        var cal = Calendar.current
        cal.timeZone = zone
        let p = cal.dateComponents([.hour, .minute, .second], from: now)
        let second = Double(p.second ?? 0), minute = Double(p.minute ?? 0) + second / 60, hour = Double((p.hour ?? 0) % 12) + minute / 60
        let m = CGPoint(x: size.width / 2, y: size.height / 2), r = min(size.width, size.height) / 2
        func at(_ turn: Double, _ d: CGFloat) -> CGPoint { CGPoint(x: m.x + d * CGFloat(sin(turn * 2 * .pi)), y: m.y - d * CGFloat(cos(turn * 2 * .pi))) }
        func line(_ a: CGPoint, _ b: CGPoint, _ width: CGFloat, _ color: Color, round: Bool = true) {
            context.stroke(Path { $0.move(to: a); $0.addLine(to: b) }, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: round ? .round : .butt))
        }
        func label(_ text: String, _ size: CGFloat, _ weight: Font.Weight, _ at: CGPoint) { context.draw(Text(text).font(style.font.font(size, weight)).foregroundColor(style.text), at: at) }
        if look == .edge {
            // The marks run out to the edges of the screen.
            for i in 0..<60 {
                let a = Double(i) / 60 * 2 * .pi, dx = CGFloat(sin(a)), dy = CGFloat(-cos(a)), reach = min(size.width / 2 / max(abs(dx), 0.0001), size.height / 2 / max(abs(dy), 0.0001))
                let long = i % 5 == 0
                line(CGPoint(x: m.x + dx * reach * (long ? 0.86 : 0.92), y: m.y + dy * reach * (long ? 0.86 : 0.92)), CGPoint(x: m.x + dx * reach * 0.985, y: m.y + dy * reach * 0.985), r * (long ? 0.022 : 0.008), long ? style.text : style.dim)
            }
            for (i, name) in ["12", "3", "6", "9"].enumerated() { label(name, r * 0.27, .heavy, CGPoint(x: m.x + [0, size.width * 0.37, 0, -size.width * 0.37][i], y: m.y + [-r * 0.66, 0, r * 0.66, 0][i])) }
        } else {
            if plate, look != .classic { context.fill(Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2)), with: .color(style.text.opacity(0.09))) }
            for i in 0..<60 {
                let long = i % 5 == 0, turn = Double(i) / 60
                if look == .numerals { let q = at(turn, r * 0.94), d = r * (long ? 0.028 : 0.014); context.fill(Path(ellipseIn: CGRect(x: q.x - d / 2, y: q.y - d / 2, width: d, height: d)), with: .color(long ? style.text : style.dim)); continue }
                line(at(turn, r * (long ? 0.85 : 0.92)), at(turn, r * 0.97), r * (long ? (look == .station ? 0.028 : 0.022) : 0.009), long ? style.text : style.dim, round: look == .classic)
            }
            if look == .numerals { for h in 1...12 { label("\(h)", r * 0.24, .bold, at(Double(h) / 12, r * 0.74)) } }
            if look == .station { for h in 1...12 { label("\(h)", r * 0.115, .semibold, at(Double(h) / 12, r * 0.73)) } }
        }
        let wide = look == .numerals || look == .edge
        line(at(hour / 12 + 0.5, look == .station ? r * 0.1 : 0), at(hour / 12, r * 0.52), r * (wide ? 0.068 : 0.05), style.text, round: look != .station)
        line(at(minute / 60 + 0.5, look == .station ? r * 0.1 : 0), at(minute / 60, r * 0.8), r * (wide ? 0.05 : 0.036), style.text, round: look != .station)
        if style.seconds {
            line(at(second / 60 + 0.5, r * 0.17), at(second / 60, r * 0.88), r * 0.013, style.accent)
            if look == .station { let q = at(second / 60, r * 0.66), d = r * 0.09; context.fill(Path(ellipseIn: CGRect(x: q.x - d / 2, y: q.y - d / 2, width: d, height: d)), with: .color(style.accent)) }
        }
        context.fill(Path(ellipseIn: CGRect(x: m.x - r * 0.04, y: m.y - r * 0.04, width: r * 0.08, height: r * 0.08)), with: .color(style.accent))
    }
}

struct AnalogLook: View {
    let c: DeskContext
    let look: DeskLook
    let now: Date

    var body: some View {
        if look == .edge {
            Dial(look: .edge, now: now, style: c.style)
        } else {
            VStack(spacing: 3.4 * c.u) {
                Dial(look: look, now: now, style: c.style).frame(width: (look == .classic ? 76 : 84) * c.u * min(c.style.scale, 1.08), height: (look == .classic ? 76 : 84) * c.u * min(c.style.scale, 1.08))
                if look == .classic { Text(longDate(now)).font(c.style.big(4.6 * c.u, .medium)).foregroundStyle(c.style.dim) }
            }
        }
    }
}

// MARK: - The world

struct WorldLook: View {
    let c: DeskContext
    let look: DeskLook
    let now: Date

    static func city(_ zone: String) -> String { (zone.split(separator: "/").last.map(String.init) ?? zone).replacingOccurrences(of: "_", with: " ") }
    static func isDay(_ zone: TimeZone, _ now: Date) -> Bool {
        var cal = Calendar.current
        cal.timeZone = zone
        return (6..<18).contains(cal.component(.hour, from: now))
    }
    static func day(_ zone: TimeZone, _ now: Date) -> String {
        let days = Int((Double(zone.secondsFromGMT(for: now)) + now.timeIntervalSince1970) / 86400) - Int((Double(TimeZone.current.secondsFromGMT(for: now)) + now.timeIntervalSince1970) / 86400)
        return days == 0 ? "Today" : (days > 0 ? "Tomorrow" : "Yesterday")
    }
    static func ahead(_ zone: TimeZone, _ now: Date) -> String {
        let hours = Double(zone.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)) / 3600
        return hours == 0 ? "Same time" : (hours > 0 ? "+" : "−") + abs(hours).formatted(.number.precision(.fractionLength(0...2))) + " h"
    }

    private var cities: [String] { Array(c.model.prefs.worldClocks.prefix(6)) }

    var body: some View {
        let s = c.style, u = c.u
        switch look {
        case .cities:
            VStack(spacing: 10 * u) {
                VStack(spacing: 0) {
                    DeskDigits(text: s.time(now), size: 36 * u, style: s)
                    Text(longDate(now)).font(s.big(4.6 * u, .medium)).foregroundStyle(s.dim)
                }
                HStack(spacing: 6 * u) {
                    ForEach(cities, id: \.self) { id in
                        let zone = TimeZone(identifier: id) ?? .current
                        VStack(spacing: 1.2 * u) {
                            Image(systemName: Self.isDay(zone, now) ? "sun.max.fill" : "moon.fill").font(.system(size: 4 * u)).foregroundStyle(s.accent)
                            Text(Self.city(id)).font(s.big(4 * u, .medium)).foregroundStyle(s.dim).lineLimit(1).minimumScaleFactor(0.6)
                            Text(s.time(now, zone: zone)).font(s.big(7.6 * u)).monospacedDigit().foregroundStyle(s.text).lineLimit(1).minimumScaleFactor(0.6)
                            Text(Self.day(zone, now)).font(s.big(3.2 * u, .medium)).foregroundStyle(s.dim)
                        }
                        .frame(width: 22 * u)
                    }
                }
            }
        case .map:
            ZStack(alignment: .topLeading) {
                WorldMapDots(now: now, style: s, pin: pin).frame(width: 148 * u, height: 65 * u).frame(maxWidth: .infinity, maxHeight: .infinity).offset(y: 12 * u)
                VStack(alignment: .leading, spacing: 0) {
                    DeskDigits(text: s.time(now), size: 20 * u, style: s)
                    Text(c.model.weather.place.isEmpty ? Self.city(TimeZone.current.identifier) : c.model.weather.place).font(s.big(5 * u)).foregroundStyle(s.accent)
                }
                .padding(8 * u)
            }
        default: overlap
        }
    }

    private var pin: (Double, Double)? { c.model.weather.coordinate.map { ($0.latitude, $0.longitude) } }

    /// Two cities side by side, and the hours both are at work.
    private var overlap: some View {
        let s = c.style, u = c.u, pair = Array((cities + ["Europe/London", "Asia/Tokyo"]).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.prefix(2)).map { TimeZone(identifier: $0) ?? .current }
        let names = Array((cities + ["Europe/London", "Asia/Tokyo"]).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.prefix(2))
        func hours(_ zone: TimeZone) -> (Date, Date) {
            var cal = Calendar.current
            cal.timeZone = zone
            let start = cal.startOfDay(for: now)
            return (start.addingTimeInterval(9 * 3600), start.addingTimeInterval(18 * 3600))
        }
        let a = hours(pair[0]), b = hours(pair[1]), shifts = [-86400.0, 0, 86400]
        let shared = shifts.map { (max(a.0, b.0.addingTimeInterval($0)), min(a.1, b.1.addingTimeInterval($0))) }.first { $0.1 > $0.0 }
        return ZStack(alignment: .bottom) {
            HStack(spacing: 0) {
                ForEach(0..<2, id: \.self) { i in
                    VStack(spacing: 2 * u) {
                        Text(Self.city(names[i])).font(s.big(7 * u)).opacity(0.85)
                        Text(s.time(now, zone: pair[i])).font(s.big(25 * u)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        Text(shared.map { zoned($0.0, pair[i]) + " – " + zoned($0.1, pair[i]) } ?? Self.ahead(pair[i], now)).font(s.big(4.6 * u, .medium)).opacity(0.8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { if s.night { Color.black } else { LinearGradient(colors: sky(pair[i]), startPoint: .top, endPoint: .bottom) } }
                }
            }
            Text(shared.map { now < $0.0 ? "Shared working hours in \(JobCenter.length($0.0.timeIntervalSince(now)))" : (now < $0.1 ? "Both at work for \(JobCenter.length($0.1.timeIntervalSince(now)))" : "Shared hours are over for today") } ?? "No shared working hours")
                .font(s.big(4.2 * u)).padding(.horizontal, 6 * u).padding(.vertical, 2.6 * u).background(Capsule().fill(.black.opacity(0.55))).padding(.bottom, 9 * u)
        }
        .foregroundStyle(s.night ? s.text : .white)
    }

    private func zoned(_ date: Date, _ zone: TimeZone) -> String { c.style.time(date, zone: zone) }

    private func sky(_ zone: TimeZone) -> [Color] {
        var cal = Calendar.current
        cal.timeZone = zone
        switch cal.component(.hour, from: now) {
        case 5..<8: return [Color(hex: "#4B4E8F")!, Color(hex: "#F0A27A")!]
        case 8..<17: return [Color(hex: "#2A6FB5")!, Color(hex: "#7FBCE0")!]
        case 17..<20: return [Color(hex: "#3E2B5C")!, Color(hex: "#E2694B")!]
        default: return [Color(hex: "#0B1026")!, Color(hex: "#23305A")!]
        }
    }
}

/// The world in dots, bright where the sun is up.
struct WorldMapDots: View {
    let now: Date
    let style: DeskStyle
    var pin: (Double, Double)?

    var body: some View {
        Canvas { context, size in
            let sun = SkyMath.subsolar(at: now), rad = Double.pi / 180, cw = size.width / CGFloat(WorldDots.columns), ch = size.height / CGFloat(WorldDots.rows)
            var day = Path(), night = Path()
            for dot in WorldDots.land {
                let lat = WorldDots.latitude(dot.y) * rad, lon = WorldDots.longitude(dot.x) * rad
                let height = sin(lat) * sin(sun.latitude * rad) + cos(lat) * cos(sun.latitude * rad) * cos(lon - sun.longitude * rad)
                let box = CGRect(x: (CGFloat(dot.x) + 0.16) * cw, y: (CGFloat(dot.y) + 0.16) * ch, width: cw * 0.68, height: cw * 0.68)
                if height > 0 { day.addEllipse(in: box) } else { night.addEllipse(in: box) }
            }
            context.fill(night, with: .color(style.text.opacity(0.22)))
            context.fill(day, with: .color(style.text.opacity(0.92)))
            func place(_ lat: Double, _ lon: Double) -> CGPoint { CGPoint(x: size.width * (lon + 180) / 360, y: size.height * (80 - lat) / 136) }
            let s = place(sun.latitude, sun.longitude), r = cw * 1.3
            context.stroke(Path(ellipseIn: CGRect(x: s.x - r, y: s.y - r, width: r * 2, height: r * 2)), with: .color(style.accent.opacity(0.8)), lineWidth: cw * 0.35)
            if let pin { let q = place(pin.0, pin.1), d = cw * 1.1; context.fill(Path(ellipseIn: CGRect(x: q.x - d * 2, y: q.y - d * 2, width: d * 4, height: d * 4)), with: .color(style.accent.opacity(0.28))); context.fill(Path(ellipseIn: CGRect(x: q.x - d, y: q.y - d, width: d * 2, height: d * 2)), with: .color(style.accent)) }
        }
    }
}
