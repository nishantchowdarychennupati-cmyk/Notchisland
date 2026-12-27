import Foundation

/// The papers your screen can be made of.
enum PaperKind: String, CaseIterable, Codable, Identifiable {
    case matte, vellum, weave, linen, canvas, watercolour, washi, parchment, kraft, newsprint, notebook, ink
    var id: Self { self }

    var title: String {
        switch self {
        case .matte: return "Soft Matte"
        case .vellum: return "Vellum"
        case .weave: return "Fine Weave"
        case .linen: return "Linen"
        case .canvas: return "Canvas"
        case .watercolour: return "Watercolour"
        case .washi: return "Washi"
        case .parchment: return "Parchment"
        case .kraft: return "Kraft"
        case .newsprint: return "Newsprint"
        case .notebook: return "Notebook"
        case .ink: return "E-Ink"
        }
    }

    var summary: String {
        switch self {
        case .matte: return "Fine, even grain. Takes the shine off."
        case .vellum: return "Barely there, with a soft cloudiness."
        case .weave: return "Threads so fine you feel them more than see them."
        case .linen: return "Uneven threads, warm and calm."
        case .canvas: return "A painter’s cloth, over and under."
        case .watercolour: return "Cold-pressed, with tooth."
        case .washi: return "Long fibres drifting through."
        case .parchment: return "Old, warm and a little blotchy."
        case .kraft: return "Brown paper with flecks."
        case .newsprint: return "Grey, soft and slightly rough."
        case .notebook: return "Faint lines to write along."
        case .ink: return "Low contrast, like an e-reader."
        }
    }

    /// The colour the paper brings, and how much of it, on a light and on a dark screen.
    var tone: (red: Double, green: Double, blue: Double, light: Double, dark: Double) {
        switch self {
        case .matte: return (0.94, 0.93, 0.90, 0.05, 0.02)
        case .vellum: return (0.96, 0.94, 0.88, 0.10, 0.03)
        case .weave: return (0.93, 0.92, 0.88, 0.05, 0.02)
        case .linen: return (0.90, 0.85, 0.76, 0.11, 0.04)
        case .canvas: return (0.90, 0.87, 0.80, 0.09, 0.03)
        case .watercolour: return (0.95, 0.94, 0.91, 0.06, 0.02)
        case .washi: return (0.95, 0.92, 0.85, 0.09, 0.03)
        case .parchment: return (0.90, 0.78, 0.56, 0.18, 0.07)
        case .kraft: return (0.76, 0.59, 0.41, 0.20, 0.08)
        case .newsprint: return (0.84, 0.82, 0.76, 0.17, 0.05)
        case .notebook: return (0.96, 0.95, 0.90, 0.07, 0.02)
        case .ink: return (0.80, 0.81, 0.78, 0.30, 0.10)
        }
    }

    /// How strong the grain is at full strength.
    var grain: Double {
        switch self {
        case .matte: return 0.30
        case .vellum: return 0.16
        case .weave: return 0.26
        case .linen: return 0.30
        case .canvas: return 0.32
        case .watercolour: return 0.34
        case .washi: return 0.28
        case .parchment: return 0.27
        case .kraft: return 0.30
        case .newsprint: return 0.30
        case .notebook: return 0.22
        case .ink: return 0.18
        }
    }
}

/// Makes a square sheet of paper that joins up with itself on every side. Nothing is drawn or photographed: each is
/// noise, shaped.
enum PaperMill {
    static let side = 1024

    /// The sheet as clear and solid pixels (premultiplied RGBA), to lay over the screen.
    static func sheet(_ kind: PaperKind, dark: Bool, side n: Int = side) -> [UInt8] {
        let relief = relief(kind, n), tone = kind.tone, veil = dark ? tone.dark : tone.light
        // White can't get any lighter, nor black any darker. So a light page is shaded a little all over, more in the
        // hollows and less on the hills; a dark one is lifted a little, more on the hills. Both show the whole relief.
        let depth = kind.grain * (dark ? 0.24 : 0.52), shade = dark ? 0.55 : 1.0
        let ink = dark ? (0.92, 0.91, 0.88) : (tone.red * 0.26, tone.green * 0.24, tone.blue * 0.22)
        var out = [UInt8](repeating: 0, count: n * n * 4)
        out.withUnsafeMutableBufferPointer { out in
            relief.withUnsafeBufferPointer { relief in
                func byte(_ value: Double) -> UInt8 { UInt8(min(255, value * 255 + 0.5)) }
                let red = tone.red * shade, green = tone.green * shade, blue = tone.blue * shade
                for i in 0..<n * n {
                    let v = Double(max(Float(-1), min(Float(1), relief[i])))
                    let a: Double = depth * (dark ? 0.5 + 0.5 * v : 0.5 - 0.5 * v)
                    let rest: Double = veil * (1 - a)
                    out[i * 4] = byte(ink.0 * a + red * rest)
                    out[i * 4 + 1] = byte(ink.1 * a + green * rest)
                    out[i * 4 + 2] = byte(ink.2 * a + blue * rest)
                    out[i * 4 + 3] = byte(a + rest)
                }
            }
        }
        return out
    }

    /// Hills and hollows, from -1 to 1.
    static func relief(_ kind: PaperKind, _ n: Int) -> [Float] {
        let k = max(n / 1024, 1)
        func fine(_ seed: UInt64, _ r: Int = 1) -> [Float] { even(smooth(noise(seed, n), n, r * k, r * k, times: r == 1 ? 1 : 2)) }
        switch kind {
        case .matte: return mix(n, [(fine(1), 0.42), (fine(2, 2), 0.10)])
        case .vellum: return mix(n, [(fine(3), 0.20), (even(smooth(noise(4, n), n, 34 * k, 34 * k)), 0.13)])
        case .weave: return mix(n, [(weave(n, 4 * k, wobble: 0), 0.30), (fine(5), 0.20)])
        case .canvas: return mix(n, [(weave(n, 8 * k, wobble: 0.35), 0.40), (fine(6), 0.16), (threads(7, n, 60 * k, 2 * k), 0.12)])
        case .linen: return mix(n, [(threads(8, n, 90 * k, 1 * k), 0.26), (turned(threads(9, n, 90 * k, 1 * k), n), 0.26), (fine(10), 0.13)])
        case .watercolour:
            // Bumps, lit from the top left.
            let hills = smooth(noise(11, n), n, 4 * k, 4 * k), d = 2 * k
            var lit = [Float](repeating: 0, count: n * n)
            for y in 0..<n { for x in 0..<n { lit[y * n + x] = hills[((y + d) & (n - 1)) * n + ((x + d) & (n - 1))] - hills[((y - d) & (n - 1)) * n + ((x - d) & (n - 1))] } }
            return mix(n, [(even(lit), 0.24), (fine(12), 0.18)])
        case .washi: return mix(n, [(even(smooth(fibres(13, n, count: 230, long: 210 * k), n, 1, 1)), 0.24), (fine(14), 0.17), (even(smooth(noise(15, n), n, 40 * k, 40 * k)), 0.06)])
        case .parchment: return mix(n, [(even(smooth(noise(16, n), n, 90 * k, 80 * k)), 0.17), (even(smooth(noise(17, n), n, 12 * k, 14 * k)), 0.07), (fine(18), 0.24)])
        case .kraft: return mix(n, [(threads(19, n, 34 * k, 1 * k), 0.20), (fine(20), 0.18), (flecks(21, n, count: 1500, size: 2 * k), 0.75)])
        case .newsprint: return mix(n, [(fine(22, 2), 0.18), (fine(23), 0.28), (flecks(24, n, count: 700, size: 1 * k), 0.45)])
        case .notebook:
            var sheet = mix(n, [(fine(25), 0.26)])
            // A line every 32 points.
            for y in stride(from: 32 * k, to: n, by: 64 * k) { for t in 0..<2 * k { for x in 0..<n { sheet[(y + t) * n + x] -= 0.62 } } }
            return sheet
        case .ink: return mix(n, [(fine(26), 0.36)])
        }
    }

    // MARK: Shaping

    private static func noise(_ seed: UInt64, _ n: Int) -> [Float] {
        var state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
        var a = [Float](repeating: 0, count: n * n)
        a.withUnsafeMutableBufferPointer { a in
            for i in 0..<a.count {
                state ^= state << 13; state ^= state >> 7; state ^= state << 17
                // (Two halves of one number, added: closer to how real grain is spread.)
                a[i] = Float(UInt32(truncatingIfNeeded: state) & 0xFFFF) / 65535 + Float((state >> 32) & 0xFFFF) / 65535 - 1
            }
        }
        return a
    }

    /// Averages over neighbours, going round at the edges so that the sheet joins up.
    private static func smooth(_ from: [Float], _ n: Int, _ rx: Int, _ ry: Int, times: Int = 2) -> [Float] {
        var a = from, b = from
        for _ in 0..<times {
            for (r, along, across) in [(rx, 1, n), (ry, n, 1)] where r > 0 {
                let width = Float(2 * r + 1)
                a.withUnsafeBufferPointer { a in
                    b.withUnsafeMutableBufferPointer { b in
                        for line in 0..<n {
                            let start = line * across
                            var sum: Float = 0
                            for i in -r...r { sum += a[start + ((i + n) % n) * along] }
                            for i in 0..<n {
                                b[start + i * along] = sum / width
                                sum += a[start + ((i + r + 1) % n) * along] - a[start + ((i - r + n) % n) * along]
                            }
                        }
                    }
                }
                swap(&a, &b)
            }
        }
        return a
    }

    /// The same average and spread for every ingredient.
    private static func even(_ a: [Float]) -> [Float] {
        let mean = a.reduce(0, +) / Float(a.count)
        let spread = (a.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(a.count)).squareRoot()
        return a.map { ($0 - mean) / max(spread, 0.0001) }
    }

    private static func mix(_ n: Int, _ parts: [([Float], Float)]) -> [Float] {
        var all = [Float](repeating: 0, count: n * n)
        for (part, share) in parts { for i in 0..<all.count { all[i] += part[i] * share } }
        return all
    }

    private static func turned(_ a: [Float], _ n: Int) -> [Float] {
        var b = a
        for y in 0..<n { for x in 0..<n { b[x * n + y] = a[y * n + x] } }
        return b
    }

    /// Threads running across, each a little different from its neighbours.
    private static func threads(_ seed: UInt64, _ n: Int, _ long: Int, _ thick: Int) -> [Float] { even(smooth(noise(seed, n), n, long, thick, times: 1)) }

    /// Over one, under the next.
    private static func weave(_ n: Int, _ pitch: Int, wobble: Float) -> [Float] {
        let uneven = wobble > 0 ? even(smooth(noise(40, n), n, pitch * 2, pitch * 2)) : []
        var a = [Float](repeating: 0, count: n * n)
        for y in 0..<n {
            for x in 0..<n {
                let over = (x / pitch + y / pitch) % 2 == 0
                let across = sinf(Float(over ? y % pitch : x % pitch) / Float(pitch) * .pi), along = sinf(Float(over ? x % pitch : y % pitch) / Float(pitch) * .pi)
                a[y * n + x] = across * (0.55 + 0.45 * along) + (wobble > 0 ? uneven[y * n + x] * wobble * 0.3 : 0)
            }
        }
        return even(a)
    }

    private static func fibres(_ seed: UInt64, _ n: Int, count: Int, long: Int) -> [Float] {
        var random = Dice(seed), a = [Float](repeating: 0, count: n * n)
        for _ in 0..<count {
            var x = random.next() * Float(n), y = random.next() * Float(n), angle = random.next() * 6.283, bend = (random.next() - 0.5) * 0.03
            let light: Float = random.next() < 0.6 ? -1 : 0.8
            for _ in 0..<Int(Float(long) * (0.4 + random.next())) {
                a[(Int(y) & (n - 1)) * n + (Int(x) & (n - 1))] += light
                x += cosf(angle); y += sinf(angle); angle += bend; bend += (random.next() - 0.5) * 0.004
                if x < 0 { x += Float(n) }; if y < 0 { y += Float(n) }
            }
        }
        return a
    }

    private static func flecks(_ seed: UInt64, _ n: Int, count: Int, size: Int) -> [Float] {
        var random = Dice(seed), a = [Float](repeating: 0, count: n * n)
        for _ in 0..<count {
            let x = Int(random.next() * Float(n)), y = Int(random.next() * Float(n)), w = 1 + Int(random.next() * Float(size * 4)), h = 1 + Int(random.next() * Float(size)), v = -0.35 - random.next() * 0.65
            for j in 0..<h { for i in 0..<w { a[((y + j) & (n - 1)) * n + ((x + i) & (n - 1))] = v } }
        }
        return smooth(a, n, 1, 1, times: 1)
    }

    private struct Dice {
        var state: UInt64
        init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
        mutating func next() -> Float { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return Float(state >> 40) / 16_777_216 }
    }
}
