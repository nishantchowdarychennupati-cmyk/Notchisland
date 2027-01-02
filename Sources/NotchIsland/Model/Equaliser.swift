import Foundation

/// Ten bands, and a volume that goes past the top. Each band is a small filter that lifts or lowers its part of the sound
/// (Robert Bristow-Johnson's "peaking EQ").
struct EqualiserSettings: Codable, Equatable {
    static let bands: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let reach = 12.0

    var isOn = false
    /// In decibels, for each band.
    var gains = [Double](repeating: 0, count: 10)
    /// 1 is as it comes. Up to 3.
    var boost = 1.0
    var mono = false

    /// Nothing to do: then nothing is done at all.
    var isFlat: Bool { boost == 1 && !mono && gains.allSatisfy { abs($0) < 0.1 } }

    static let presets: [(name: String, gains: [Double])] = [
        ("Flat", [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]), ("More Bass", [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]), ("Clear Voices", [-4, -3, -1, 0, 2, 4, 4, 3, 1, 0]),
        ("More Treble", [0, 0, 0, 0, 0, 0, 2, 4, 5, 6]), ("Small Speakers", [-6, 0, 4, 3, 1, 0, 1, 2, 2, 1]), ("Late at Night", [-4, -3, -2, 0, 1, 2, 1, 0, -2, -3])
    ]
}

struct Biquad {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0

    static func peak(_ hertz: Double, gain: Double, rate: Double, q: Double = 1.1) -> Biquad {
        // (Above half the sample rate there is nothing to filter.)
        guard abs(gain) >= 0.05, hertz < rate * 0.48 else { return Biquad() }
        let a = pow(10, gain / 40), w = 2 * Double.pi * hertz / rate, alpha = sin(w) / (2 * q), c = cos(w), a0 = 1 + alpha / a
        return Biquad(b0: (1 + alpha * a) / a0, b1: -2 * c / a0, b2: (1 - alpha * a) / a0, a1: -2 * c / a0, a2: (1 - alpha / a) / a0)
    }
}

/// Runs on the audio thread: no memory is asked for and nothing waits.
struct EqualiserEngine {
    private var filters = [Biquad](repeating: Biquad(), count: 10)
    /// Two memories for each band and side.
    private var memory = [Double](repeating: 0, count: 40)
    private var boost = 1.0, goal = 1.0
    private var mono = false
    private var limit = 1.0

    mutating func set(_ settings: EqualiserSettings, rate: Double) {
        for i in 0..<10 { filters[i] = .peak(EqualiserSettings.bands[i], gain: settings.gains.indices.contains(i) ? min(max(settings.gains[i], -EqualiserSettings.reach), EqualiserSettings.reach) : 0, rate: rate) }
        goal = min(max(settings.boost, 0), 3)
        mono = settings.mono
    }

    /// One moment of sound, left and right.
    mutating func run(_ left: Float, _ right: Float) -> (Float, Float) {
        var l = Double(left), r = Double(right)
        if mono { l = (l + r) / 2; r = l }
        for i in 0..<10 {
            let f = filters[i], m = i * 4
            let x = f.b0 * l + memory[m], y = f.b0 * r + memory[m + 2]
            memory[m] = f.b1 * l - f.a1 * x + memory[m + 1]
            memory[m + 1] = f.b2 * l - f.a2 * x
            memory[m + 2] = f.b1 * r - f.a1 * y + memory[m + 3]
            memory[m + 3] = f.b2 * r - f.a2 * y
            l = x; r = y
        }
        // Glides to a new volume, so that nothing clicks.
        boost += (goal - boost) * 0.001
        l *= boost; r *= boost
        // What would be too loud for the speakers is turned down at once and comes back slowly. That sounds better than cutting it off.
        let peak = max(abs(l), abs(r)), need = peak > 0.97 ? 0.97 / peak : 1
        limit = min(need, limit + (1 - limit) * 0.0001)
        if !(l.isFinite && r.isFinite) { memory = memory.map { _ in 0 }; return (0, 0) }
        return (Float(l * limit), Float(r * limit))
    }
}
