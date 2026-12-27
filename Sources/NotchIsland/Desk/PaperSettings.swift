import Foundation

/// Everything about the paper over your screen.
struct PaperSettings: Codable, Equatable {
    enum Rule: String, Codable, CaseIterable { case everywhere, except, only }
    enum Change: String, Codable, CaseIterable { case appearance, sun, hours }

    var on = false
    /// The paper by day, and at night if that is another one.
    var paper = PaperKind.matte
    var night = PaperKind.vellum
    var hasNight = false
    var change = Change.appearance
    var nightFrom = 20 * 60
    var nightUntil = 7 * 60
    /// How strong each paper is, on light and on dark screens ("linen", "linen-dark").
    var strengths: [String: Double] = [:]
    /// Large or small grain.
    var grain = 1.0
    var warmth = 0.0
    var softness = 0.0
    var rule = Rule.everywhere
    var apps: [String] = []
    var restsOnBattery = false
    var restsInFilms = true
    var hiddenFromPictures = true
    var hiddenDisplays: [String] = []
    /// Up to four, to switch between.
    var favourites: [PaperKind] = [.matte, .vellum, .linen, .parchment]
    var hotKeys = true

    func strength(_ kind: PaperKind, dark: Bool) -> Double { strengths[kind.rawValue + (dark ? "-dark" : "")] ?? 0.55 }
    mutating func set(_ value: Double, _ kind: PaperKind, dark: Bool) { strengths[kind.rawValue + (dark ? "-dark" : "")] = value }

    /// Whether it's night for the paper. `sun` is today's sunrise and sunset in minutes, if known.
    func isNight(minute: Int, isDark: Bool, sun: (rise: Int, set: Int)?) -> Bool {
        guard hasNight else { return false }
        switch change {
        case .appearance: return isDark
        case .sun: return sun.map { minute < $0.rise || minute >= $0.set } ?? (minute < 7 * 60 || minute >= 19 * 60)
        case .hours: return nightFrom == nightUntil ? false : nightFrom < nightUntil ? (minute >= nightFrom && minute < nightUntil) : (minute >= nightFrom || minute < nightUntil)
        }
    }

    func allows(app: String) -> Bool {
        switch rule {
        case .everywhere: return true
        case .except: return !apps.contains(app)
        case .only: return apps.contains(app)
        }
    }

    /// The favourite after this one.
    func following(_ kind: PaperKind) -> PaperKind {
        let list = favourites.isEmpty ? PaperKind.allCases : favourites
        guard let i = list.firstIndex(of: kind) else { return list[0] }
        return list[(i + 1) % list.count]
    }

    mutating func star(_ kind: PaperKind) {
        if let i = favourites.firstIndex(of: kind) { favourites.remove(at: i) } else { favourites.append(kind); if favourites.count > 4 { favourites.removeFirst() } }
    }

    /// Settings from another version may lack some keys, or have ones that no longer mean anything: those keep their defaults.
    static func read(_ data: Data?) -> PaperSettings {
        let fresh = PaperSettings()
        guard let data, let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let start = try? JSONEncoder().encode(fresh),
              var all = (try? JSONSerialization.jsonObject(with: start)) as? [String: Any] else { return fresh }
        func decode(_ all: [String: Any]) -> PaperSettings? { (try? JSONSerialization.data(withJSONObject: all)).flatMap { try? JSONDecoder().decode(PaperSettings.self, from: $0) } }
        for (key, value) in saved where all[key] != nil {
            let before = all[key]
            all[key] = value
            if decode(all) == nil { all[key] = before }
        }
        return decode(all) ?? fresh
    }
}
