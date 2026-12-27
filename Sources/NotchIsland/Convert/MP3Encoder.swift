import Foundation

/// Writes MP3 (MPEG-1 Layer III), which macOS can read but not write. Follows the standard, ISO 11172-3: a bank of 32 filters, a
/// transform into 576 frequencies, then each group of frequencies gets as much precision as the ear can tell.
final class MP3Encoder {
    private static let rates = [44_100, 48_000, 32_000]
    private static let kilobits = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]
    /// Where the groups of frequencies start.
    private static let groups: [[Int]] = [
        [0, 4, 8, 12, 16, 20, 24, 30, 36, 44, 52, 62, 74, 90, 110, 134, 162, 196, 238, 288, 342, 418, 576],
        [0, 4, 8, 12, 16, 20, 24, 30, 36, 42, 50, 60, 72, 88, 106, 128, 156, 190, 230, 276, 330, 384, 576],
        [0, 4, 8, 12, 16, 20, 24, 30, 36, 44, 54, 66, 82, 102, 126, 156, 194, 240, 296, 364, 448, 550, 576]
    ]
    /// Bits for the scale factors of the lower and the upper groups.
    private static let scaleBits = [(0, 0), (0, 1), (0, 2), (0, 3), (3, 0), (1, 1), (1, 2), (1, 3), (2, 1), (2, 2), (2, 3), (3, 1), (3, 2), (3, 3), (4, 2), (4, 3)]

    static func supports(_ rate: Int) -> Bool { rates.contains(rate) }

    private let rateIndex: Int, bitIndex: Int, channels: Int, rate: Int, bits: Int, edges: [Int]
    private let cosines: [Float], transform: [Float], floor: [Float]
    private let powers: [Float], roots: [Float]
    private let sideBytes: Int

    // What carries over from frame to frame.
    private var history: [[Float]], place: [Int], before: [[Float]]
    private var heads = Data(), slots: [Int] = [], stream = Data(), spare = 0, left = 0

    /// Rates of 44,100, 48,000 and 32,000 only.
    init(rate: Int, channels: Int, kilobits: Int) {
        (self.rate, self.channels, bits) = (rate, channels, kilobits * 1000)
        rateIndex = Self.rates.firstIndex(of: rate)!
        bitIndex = Self.kilobits.firstIndex(of: kilobits)!
        edges = Self.groups[rateIndex]
        sideBytes = channels == 1 ? 17 : 32
        var waves: [Float] = []
        for i in 0..<32 { for k in 0..<64 { let angle = Double((2 * i + 1) * (k - 16)) * Double.pi / 64; waves.append(Float(cos(angle))) } }
        cosines = waves
        // The window and the transform in one.
        waves = []
        for m in 0..<18 {
            for k in 0..<36 {
                let window = sin(Double.pi / 36 * (Double(k) + 0.5)), angle = Double.pi / 72 * Double((2 * k + 19) * (2 * m + 1))
                waves.append(Float(window * cos(angle) / 9))
            }
        }
        transform = waves
        powers = (0..<8210).map { Float(pow(Double($0), 4.0 / 3)) }
        roots = (0..<512).map { Float(pow(2.0, Double($0 - 256) * -0.1875)) }
        // The quietest sound anyone hears at each frequency (Terhardt), full volume being about 96 dB.
        floor = (0..<576).map { i -> Float in
            let f = max((Double(i) + 0.5) * Double(rate) / 1_152_000, 0.02), low = 3.64 * pow(f, -0.8), middle = 6.5 * exp(-0.6 * (f - 3.3) * (f - 3.3)), high = 0.001 * f * f * f * f
            return Float(pow(10, (min(low - middle + high, 90) - 96) / 10))
        }
        history = Array(repeating: [Float](repeating: 0, count: 1024), count: channels)
        place = Array(repeating: 0, count: channels)
        before = Array(repeating: [Float](repeating: 0, count: 576), count: channels)
    }

    // MARK: From sound to frequencies

    /// 576 samples of one channel become 576 frequencies.
    private func analyse(_ samples: UnsafePointer<Float>, _ c: Int, into out: inout [Float]) {
        var bands = [Float](repeating: 0, count: 576)
        history[c].withUnsafeMutableBufferPointer { x in
            MP3Tables.window.withUnsafeBufferPointer { window in cosines.withUnsafeBufferPointer { cosines in bands.withUnsafeMutableBufferPointer { bands in
                var y = [Float](repeating: 0, count: 64), at = place[c]
                y.withUnsafeMutableBufferPointer { y in
                    for slot in 0..<18 {
                        // (Written twice, 512 apart, so that the newest 512 always lie in one piece.)
                        at = (at - 32) & 511
                        for i in 0..<32 { let s = samples[slot * 32 + i]; x[at + 31 - i] = s; x[at + 31 - i + 512] = s }
                        for k in 0..<64 {
                            var sum: Float = 0
                            for j in stride(from: k, to: 512, by: 64) { sum += window[j] * x[at + j] }
                            y[k] = sum
                        }
                        for i in 0..<32 {
                            var sum: Float = 0
                            for k in 0..<64 { sum += cosines[i * 64 + k] * y[k] }
                            // Every other sample of every other band is turned over.
                            bands[i * 18 + slot] = i & 1 == 1 && slot & 1 == 1 ? -sum : sum
                        }
                    }
                }
                place[c] = at
            } } }
        }
        before[c].withUnsafeMutableBufferPointer { old in bands.withUnsafeBufferPointer { new in transform.withUnsafeBufferPointer { t in out.withUnsafeMutableBufferPointer { out in
            for band in 0..<32 {
                for m in 0..<18 {
                    var sum: Float = 0
                    for k in 0..<18 { sum += t[m * 36 + k] * old[band * 18 + k] + t[m * 36 + 18 + k] * new[band * 18 + k] }
                    out[band * 18 + m] = sum
                }
            }
            for i in 0..<576 { old[i] = new[i] }
            // Neighbouring bands overlap a little: that's taken out.
            for band in 0..<31 {
                for i in 0..<8 {
                    let a = out[band * 18 + 17 - i], b = out[band * 18 + 18 + i]
                    out[band * 18 + 17 - i] = a * Self.cs[i] + b * Self.ca[i]
                    out[band * 18 + 18 + i] = b * Self.cs[i] - a * Self.ca[i]
                }
            }
        } } } }
    }

    private static let cs: [Float] = [0.857492926, 0.881741997, 0.949628649, 0.983314592, 0.995517816, 0.999160558, 0.999899195, 0.999993155]
    private static let ca: [Float] = [-0.514495755, -0.471731969, -0.313377454, -0.181913200, -0.094574193, -0.040965583, -0.014198569, -0.003699975]

    // MARK: How precise

    private struct Granule {
        var values = [Int32](repeating: 0, count: 576), gain = 210, scales = [Int](repeating: 0, count: 22), scaleKind = 0
        var pairs = 0, ones = 0, tables = (0, 0, 0), first = 0, second = 0, onesTable = 0, bits = 0, scaleLength = 0
    }

    /// How much noise nobody hears in each group: some way under the sound itself and what's near it.
    private func allowed(_ x: [Float]) -> [Float] {
        var energy = [Float](repeating: 0, count: 22)
        for g in 0..<22 { for i in edges[g]..<edges[g + 1] { energy[g] += x[i] * x[i] } }
        return (0..<22).map { g in
            var around = energy[g]
            // Loud groups hide noise in the ones above them, less in the ones below.
            for n in 1..<4 { if g >= n { around = max(around, energy[g - n] * pow(10, -1.1 * Float(n))) }; if g + n < 22 { around = max(around, energy[g + n] * pow(10, -2.2 * Float(n))) } }
            let under: Float = g < 8 ? 30 : g < 13 ? 26 : g < 17 ? 20 : g < 20 ? 15 : 11, width = Float(edges[g + 1] - edges[g])
            return max(around * pow(10, -under / 10), floor[edges[g]] * width * 0.5)
        }
    }

    /// Rounds everything at this gain. False when a value gets too big for the format.
    private func round(_ roots34: [Float], _ g: inout Granule) -> Bool {
        guard g.gain >= 0, g.gain < 256 else { return false }
        for group in 0..<22 {
            // (A scale factor makes its group finer.)
            let step = Self.power(-0.1875 * Float(g.gain - 210) + 0.375 * Float((1 + g.scaleKind) * g.scales[group]))
            for i in edges[group]..<edges[group + 1] {
                let v = roots34[i] * step + 0.4054
                guard v < 8206 else { return false }
                g.values[i] = Int32(v)
            }
        }
        return true
    }
    private static func power(_ x: Float) -> Float { exp2(x) }

    private static let shorts: [(Int, [Int])] = [(1, [1]), (2, [2, 3]), (3, [5, 6]), (5, [7, 8, 9]), (7, [10, 11, 12]), (15, [13, 15])]
    /// For values above 15: how many more bits each table adds for the rest.
    private static let extra: [(table: Int, bits: Int, codes: Int)] = [(16, 1, 16), (17, 2, 16), (18, 3, 16), (19, 4, 16), (20, 6, 16), (21, 8, 16), (22, 10, 16), (23, 13, 16), (24, 4, 24), (25, 5, 24), (26, 6, 24), (27, 7, 24), (28, 8, 24), (29, 9, 24), (30, 11, 24), (31, 13, 24)]
    private static let lengths: [[UInt8]] = (0..<33).map { MP3Tables.codes[$0]?.lengths ?? [] }
    private static let widths: [Int] = (0..<33).map { MP3Tables.codes[$0]?.width ?? 0 }

    /// The best table for these values, and how many bits they take with it.
    private static func best(_ v: UnsafeBufferPointer<Int32>, _ from: Int, _ to: Int) -> (table: Int, bits: Int) {
        var most: Int32 = 0
        for i in from..<to { most = max(most, v[i]) }
        if most == 0 { return (0, 0) }
        if most <= 15 {
            let tables = shorts.first { Int(most) <= $0.0 }!.1
            var least = (0, Int.max)
            for table in tables {
                let width = widths[table]
                var sum = 0
                lengths[table].withUnsafeBufferPointer { l in for i in stride(from: from, to: to, by: 2) { sum += Int(l[Int(v[i]) * width + Int(v[i + 1])]) } }
                if sum < least.1 { least = (table, sum) }
            }
            var signs = 0
            for i in from..<to where v[i] != 0 { signs += 1 }
            return (least.0, least.1 + signs)
        }
        var a = 0, b = 0, big = 0, signs = 0
        lengths[16].withUnsafeBufferPointer { la in lengths[24].withUnsafeBufferPointer { lb in
            for i in stride(from: from, to: to, by: 2) {
                let x = Int(min(v[i], 15)), y = Int(min(v[i + 1], 15))
                a += Int(la[x * 16 + y])
                b += Int(lb[x * 16 + y])
                big += (x == 15 ? 1 : 0) + (y == 15 ? 1 : 0)
                signs += (x != 0 ? 1 : 0) + (y != 0 ? 1 : 0)
            }
        } }
        var least = (0, Int.max)
        for option in extra where Int(most) - 15 < 1 << option.bits { let sum = (option.codes == 16 ? a : b) + big * option.bits; if sum < least.1 { least = (option.table, sum) } }
        return (least.0, least.1 + signs)
    }

    /// Splits the values into three parts with a table each, a tail of zeros and ones, and counts the bits.
    private func count(_ g: inout Granule) -> Int {
        g.values.withUnsafeBufferPointer { v in
            var end = 576
            while end > 0, v[end - 1] == 0, v[end - 2] == 0 { end -= 2 }
            var ones = 0
            while end - ones * 4 >= 4, case let i = end - ones * 4, v[i - 1] <= 1, v[i - 2] <= 1, v[i - 3] <= 1, v[i - 4] <= 1 { ones += 1 }
            let start = end - ones * 4
            (g.pairs, g.ones) = (start / 2, ones)
            var a = 0, b = 0
            for q in 0..<ones {
                let i = start + q * 4, value = Int(v[i]) * 8 + Int(v[i + 1]) * 4 + Int(v[i + 2]) * 2 + Int(v[i + 3]), signs = Int(v[i] + v[i + 1] + v[i + 2] + v[i + 3])
                a += Int(Self.lengths[32][value]) + signs
                b += 4 + signs
            }
            g.onesTable = b < a ? 1 : 0
            var total = min(a, b)
            guard start > 0 else { (g.tables, g.first, g.second) = ((0, 0, 0), 0, 0); return total }
            // The two borders lie between groups. A few likely places are tried.
            let groups = (0..<22).first { edges[$0 + 1] >= start } ?? 21
            var least = Int.max
            let guess = max(min(groups / 3, 15), 0)
            for first in Set([guess, max(guess - 1, 0), min(guess + 2, 15), min(guess + 4, 15)]) {
                let one = min(edges[min(first + 1, 22)], start), head = Self.best(v, 0, one)
                for second in Set([min(groups / 3, 7), min(groups / 3 + 2, 7), min(max(groups / 3 - 2, 0), 7)]) {
                    let two = min(edges[min(first + second + 2, 22)], start), middle = Self.best(v, one, max(two, one)), tail = Self.best(v, max(two, one), start), sum = head.bits + middle.bits + tail.bits
                    if sum < least { least = sum; (g.tables, g.first, g.second) = ((head.table, middle.table, tail.table), first, second) }
                }
            }
            total += least
            return total
        }
    }

    /// As precise as the bits allow, with the noise where it's heard least.
    private func quantise(_ x: [Float], _ most: Int) -> Granule {
        let most = min(most, 4095)
        var peak: Float = 0
        let roots34 = x.map { v -> Float in let a = abs(v); peak = max(peak, a); return sqrt(a * sqrt(a)) }
        guard peak > 1e-9 else { return Granule() }
        let limit = allowed(x)
        var g = Granule(), best: Granule?, bestScore = Float.infinity
        for turn in 0..<18 {
            // The finest gain that still fits.
            g.scaleLength = Self.scaleLength(&g)
            guard g.scaleLength >= 0 else { break }
            let room = most - g.scaleLength
            var low = 0, high = 255
            while low < high {
                let middle = (low + high) / 2
                g.gain = middle
                if round(roots34, &g), count(&g) <= room { high = middle } else { low = middle + 1 }
            }
            g.gain = low
            guard round(roots34, &g) else { break }
            g.bits = count(&g)
            guard g.bits <= room else { break }
            // How much noise that makes, group by group.
            var over: Float = 0, loud = [Float](repeating: 0, count: 21), worst: Float = 0
            for group in 0..<22 {
                let step = Self.power(0.25 * Float(g.gain - 210) - 0.5 * Float((1 + g.scaleKind) * g.scales[group]))
                var noise: Float = 0
                for i in edges[group]..<edges[group + 1] { let d = abs(x[i]) - powers[Int(g.values[i])] * step; noise += d * d }
                let ratio = noise / limit[group]
                // (Twice as far over is more than twice as bad.)
                if ratio > 1 { let much = log2(ratio); over += much * much; if group < 21 { worst = max(worst, much); loud[group] = much } }
            }
            if over < bestScore { (best, bestScore) = (g, over) }
            if over == 0 || turn == 17 { break }
            // The groups where it's heard most get finer; once that's been all of them, nothing is won.
            var changed = 0
            for group in 0..<21 where loud[group] > worst * 0.5 && g.scales[group] < (group < 11 ? 15 : 7) { g.scales[group] += 1; changed += 1 }
            if changed == 0 || (0..<21).allSatisfy({ g.scales[$0] > 0 }) { break }
        }
        return best ?? Granule()
    }

    /// Finds how to write the scale factors, and in how many bits. -1 when they're too big.
    private static func scaleLength(_ g: inout Granule) -> Int {
        let a = g.scales[0..<11].max() ?? 0, b = g.scales[11..<21].max() ?? 0
        var least = -1
        for bits in scaleBits where a < 1 << bits.0 && b < 1 << bits.1 { let sum = 11 * bits.0 + 10 * bits.1; if least < 0 || sum < least { least = sum } }
        return least
    }

    // MARK: Writing

    private struct Bits {
        var data = Data(), word: UInt64 = 0, count = 0
        mutating func put(_ value: Int, _ bits: Int) {
            guard bits > 0 else { return }
            word = word << UInt64(bits) | UInt64(value)
            count += bits
            while count >= 8 { count -= 8; data.append(UInt8(truncatingIfNeeded: word >> UInt64(count))) }
        }
        mutating func fill() { if count > 0 { put(0, 8 - count) } }
        var length: Int { data.count * 8 + count }
    }

    private static func write(_ g: Granule, _ x: [Float], _ edges: [Int], to out: inout Bits) -> Int {
        let start = out.length, a = g.scales[0..<11].max() ?? 0, b = g.scales[11..<21].max() ?? 0
        let way = scaleBits.indices.filter { a < 1 << scaleBits[$0].0 && b < 1 << scaleBits[$0].1 }.min { 11 * scaleBits[$0].0 + 10 * scaleBits[$0].1 < 11 * scaleBits[$1].0 + 10 * scaleBits[$1].1 } ?? 0
        for i in 0..<21 { out.put(g.scales[i], i < 11 ? scaleBits[way].0 : scaleBits[way].1) }
        let end = g.pairs * 2, one = min(edges[min(g.first + 1, 22)], end), two = max(min(edges[min(g.first + g.second + 2, 22)], end), one)
        for (table, from, to) in [(g.tables.0, 0, one), (g.tables.1, one, two), (g.tables.2, two, end)] where table > 0 {
            let more = extra.first { $0.table == table }, codes = MP3Tables.codes[more?.codes ?? table]!
            for i in stride(from: from, to: to, by: 2) {
                let p = Int(g.values[i]), q = Int(g.values[i + 1]), u = more == nil ? p : min(p, 15), v = more == nil ? q : min(q, 15), n = u * codes.width + v
                out.put(Int(codes.codes[n]), Int(codes.lengths[n]))
                if let more, u == 15 { out.put(p - 15, more.bits) }
                if p != 0 { out.put(x[i] < 0 ? 1 : 0, 1) }
                if let more, v == 15 { out.put(q - 15, more.bits) }
                if q != 0 { out.put(x[i + 1] < 0 ? 1 : 0, 1) }
            }
        }
        let quads = MP3Tables.codes[32]!
        for n in 0..<g.ones {
            let i = end + n * 4, value = (0..<4).reduce(0) { $0 * 2 + Int(g.values[i + $1]) }
            if g.onesTable == 1 { out.put(15 - value, 4) } else { out.put(Int(quads.codes[value]), Int(quads.lengths[value])) }
            for k in 0..<4 where g.values[i + k] != 0 { out.put(x[i + k] < 0 ? 1 : 0, 1) }
        }
        return out.length - start
    }

    /// 1152 samples of every channel, from -1 to 1.
    func add(_ sound: [[Float]]) {
        var lines = Array(repeating: Array(repeating: [Float](repeating: 0, count: 576), count: channels), count: 2)
        for part in 0..<2 { for c in 0..<channels { sound[c].withUnsafeBufferPointer { analyse($0.baseAddress! + part * 576, c, into: &lines[part][c]) } } }
        // What both ears hear alike is written once, and the difference beside it, when that's little.
        var isJoint = false
        if channels == 2 {
            var sum: Float = 0, difference: Float = 0
            for part in 0..<2 { for i in 0..<576 { let l = lines[part][0][i], r = lines[part][1][i]; sum += (l + r) * (l + r); difference += (l - r) * (l - r) } }
            isJoint = difference < sum * 0.35
            if isJoint { for part in 0..<2 { for i in 0..<576 { let l = lines[part][0][i], r = lines[part][1][i]; lines[part][0][i] = (l + r) * 0.70710678; lines[part][1][i] = (l - r) * 0.70710678 } } }
        }
        // How long this frame is: mostly the same, one byte more now and then to come out even.
        let exact = 144 * bits, size = exact / rate
        left += exact % rate
        let isPadded = left >= rate
        if isPadded { left -= rate }
        let slot = size + (isPadded ? 1 : 0) - 4 - sideBytes

        // Quiet moments leave bits behind for the busy ones.
        let mean = slot * 8 / (2 * channels), needs = (0..<2).flatMap { part in (0..<channels).map { c in need(lines[part][c]) } }, all = max(needs.reduce(0, +), 1)
        var main = Bits(), side = Bits(), open = (slot + spare) * 8, granules: [Granule] = []
        let share = (slot * 8) + spare * 8 * 6 / 10
        for n in 0..<(2 * channels) {
            let left = 2 * channels - n - 1, wanted = Int(Float(share) * (0.35 / Float(2 * channels) + 0.65 * needs[n] / all))
            granules.append(quantise(lines[n / channels][n % channels], min(max(wanted, mean / 3), open - left * mean / 4)))
            open -= granules[n].bits + granules[n].scaleLength
        }
        side.put(spare, 9)
        side.put(0, channels == 1 ? 5 : 3)
        side.put(0, 4 * channels)
        for n in 0..<(2 * channels) {
            let g = granules[n], length = Self.write(g, lines[n / channels][n % channels], edges, to: &main), a = g.scales[0..<11].max() ?? 0, b = g.scales[11..<21].max() ?? 0
            let way = Self.scaleBits.indices.filter { a < 1 << Self.scaleBits[$0].0 && b < 1 << Self.scaleBits[$0].1 }.min { 11 * Self.scaleBits[$0].0 + 10 * Self.scaleBits[$0].1 < 11 * Self.scaleBits[$1].0 + 10 * Self.scaleBits[$1].1 } ?? 0
            for (value, size) in [(length, 12), (g.pairs, 9), (g.gain, 8), (way, 4), (0, 1), (g.tables.0, 5), (g.tables.1, 5), (g.tables.2, 5), (g.first, 4), (g.second, 3), (0, 1), (g.scaleKind, 1), (g.onesTable, 1)] { side.put(value, size) }
        }
        main.fill()
        // What's left over is kept for later, but only so much of it.
        spare += slot - main.data.count
        if spare > 511 { main.data.append(Data(count: spare - 511)); spare = 511 }
        stream.append(main.data)
        slots.append(slot)
        heads += [0xFF, 0xFB, UInt8(bitIndex << 4 | rateIndex << 2 | (isPadded ? 2 : 0)), channels == 1 ? 0xC4 : isJoint ? 0x64 : 0x04]
        heads += side.data
    }

    /// How hard it is to write: loud frequencies above what can't be heard anyway.
    private func need(_ x: [Float]) -> Float {
        let limit = allowed(x)
        var sum: Float = 1
        for g in 0..<22 {
            let width = Float(edges[g + 1] - edges[g])
            var energy: Float = 0
            for i in edges[g]..<edges[g + 1] { energy += x[i] * x[i] }
            if energy > limit[g] { sum += width * log2(1 + sqrt(energy / limit[g])) }
        }
        return sum
    }

    /// Everything put together: each frame's head, and the stream of codes cut to fit between them.
    func finish() -> Data {
        var out = information(), at = stream.startIndex, head = heads.startIndex
        out.reserveCapacity(stream.count + heads.count + 2048)
        stream.append(Data(count: spare))
        for slot in slots {
            out += heads[head..<(head + 4 + sideBytes)]
            head += 4 + sideBytes
            let end = min(at + slot, stream.endIndex)
            out += stream[at..<end]
            if end - at < slot { out += Data(count: slot - (end - at)) }
            at = end
        }
        return out
    }

    /// A silent first frame that says how long it all is, so players needn't guess.
    private func information() -> Data {
        let size = 144 * bits / rate, whole = heads.count + slots.reduce(0, +) + size
        func big(_ n: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: n >> $0) } }
        var frame = Data([0xFF, 0xFB, UInt8(bitIndex << 4 | rateIndex << 2), channels == 1 ? 0xC4 : 0x04]) + Data(count: sideBytes)
        frame += Array("Info".utf8) + big(7) + big(slots.count) + big(whole)
        frame += (0..<100).map { UInt8($0 * 256 / 100) }
        return frame + Data(count: size - frame.count)
    }

    /// 16-bit samples, left and right in turn.
    static func encode(_ samples: Data, rate: Int, channels: Int, kilobits: Int = 256, step: (Double) -> Bool = { _ in true }) -> Data? {
        let encoder = MP3Encoder(rate: rate, channels: channels, kilobits: kilobits), frames = samples.count / 2 / channels
        // (The filters look back: a little silence at the end lets the last samples through.)
        let count = (frames + 1105 + 1151) / 1152
        return samples.withUnsafeBytes { raw -> Data? in
            let all = raw.bindMemory(to: Int16.self)
            var sound = Array(repeating: [Float](repeating: 0, count: 1152), count: channels)
            for n in 0..<count {
                for c in 0..<channels { for i in 0..<1152 { let at = (n * 1152 + i) * channels + c; sound[c][i] = at < all.count ? Float(Int16(littleEndian: all[at])) / 32768 : 0 } }
                encoder.add(sound)
                if n % 40 == 0, !step(Double(n) / Double(count)) { return nil }
            }
            return encoder.finish()
        }
    }
}
