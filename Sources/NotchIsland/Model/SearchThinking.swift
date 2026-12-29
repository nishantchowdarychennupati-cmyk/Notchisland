import Foundation

// The parts of Search that only think: what you usually mean, money, emoji and signs.
// Nothing here touches the screen, so it can be tested on its own.

/// Remembers what you chose for what you typed, so the second time it's the first in the list. Only on this Mac.
struct SearchMemory: Codable, Equatable {
    struct Use: Codable, Equatable {
        var weight: Double
        var last: Date
    }

    private(set) var used: [String: Use] = [:]
    /// What you typed → what you took.
    private(set) var meant: [String: String] = [:]
    private var order: [String] = []

    /// Halves in two weeks: what you did all summer doesn't stand in the way in autumn.
    private static func faded(_ use: Use, _ now: Date) -> Double { use.weight * pow(0.5, max(now.timeIntervalSince(use.last), 0) / (14 * 86400)) }

    mutating func chose(_ id: String, for typed: String, now: Date = Date()) {
        used[id] = Use(weight: (used[id].map { Self.faded($0, now) } ?? 0) + 1, last: now)
        if used.count > 300, let weakest = used.min(by: { (a, b) -> Bool in Self.faded(a.value, now) < Self.faded(b.value, now) }) { used[weakest.key] = nil }
        let words = QuickMatch.fold(typed)
        guard !words.isEmpty, words.count <= 40 else { return }
        meant[words] = id
        order.removeAll { $0 == words }
        order.append(words)
        if order.count > 300 { meant[order.removeFirst()] = nil }
    }

    /// Added to how well the name fits (0…1).
    func boost(_ id: String, typed: String, now: Date = Date()) -> Double {
        var extra = used[id].map { min(0.14, 0.05 * log2(1 + Self.faded($0, now))) } ?? 0
        let words = QuickMatch.fold(typed)
        if meant[words] == id { extra += 0.4 } else if !words.isEmpty, meant.contains(where: { $0.value == id && $0.key.hasPrefix(words) }) { extra += 0.12 }
        return extra
    }

    /// What you take most, of one kind ("app:"), the most first.
    func favourites(_ kind: String, _ count: Int, now: Date = Date()) -> [String] {
        var list: [(id: String, weight: Double)] = []
        for (id, use) in used where id.hasPrefix(kind) { list.append((id, Self.faded(use, now))) }
        list.sort { (a, b) -> Bool in a.weight == b.weight ? a.id < b.id : a.weight > b.weight }
        return list.prefix(count).map { $0.id }
    }

    /// What you took last, leaving out a kind.
    func recent(_ count: Int, without kinds: [String]) -> [String] {
        var list: [(id: String, last: Date)] = []
        for (id, use) in used where !kinds.contains(where: { id.hasPrefix($0) }) { list.append((id, use.last)) }
        list.sort { (a, b) -> Bool in a.last > b.last }
        return list.prefix(count).map { $0.id }
    }

    mutating func forget(_ id: String) {
        used[id] = nil
        meant = meant.filter { $0.value != id }
        order.removeAll { meant[$0] == nil }
    }
}

/// "100 usd in eur", "$20 to pounds", "€15", "2500 rupees in dollars"
enum QuickMoney {
    struct Question: Equatable {
        let amount: Double
        let from: String
        let to: String
    }

    /// `home` is what you pay with: a price in another currency on its own means "how much is that for me?".
    static func read(_ text: String, home: String) -> Question? {
        let s = text.lowercased().trimmingCharacters(in: .whitespaces)
        for separator in [" in ", " to ", " into ", " as ", " = "] {
            guard let range = s.range(of: separator, options: .backwards) else { continue }
            if let (amount, from) = price(String(s[..<range.lowerBound])), let to = code(String(s[range.upperBound...])), from != to { return Question(amount: amount, from: from, to: to) }
        }
        // (On its own it has to be plain that it's money: "5 pounds" could be anything.)
        if let (amount, from) = price(s), from != home, s.contains(where: { signs[$0] != nil }) || known.contains(where: { s.hasSuffix(" " + $0.lowercased()) || s.hasPrefix($0.lowercased() + " ") }) {
            return Question(amount: amount, from: from, to: home)
        }
        return nil
    }

    private static func price(_ text: String) -> (Double, String)? {
        let s = text.trimmingCharacters(in: .whitespaces)
        guard let first = s.firstIndex(where: { $0.isASCII && $0.isNumber }) else { return nil }
        let before = s[..<first].trimmingCharacters(in: .whitespaces)
        let digits = s[first...].prefix { $0.isASCII && $0.isNumber || $0 == "." || $0 == "," }
        var after = s[digits.endIndex...].trimmingCharacters(in: .whitespaces), scale = 1.0
        for (word, factor) in [("k", 1e3), ("m", 1e6), ("million", 1e6), ("billion", 1e9), ("bn", 1e9), ("lakh", 1e5), ("crore", 1e7)] where after == word || after.hasPrefix(word + " ") {
            scale = factor
            after = String(after.dropFirst(word.count)).trimmingCharacters(in: .whitespaces)
        }
        guard let number = QuickMath.number(String(digits)), number > 0, before.isEmpty != after.isEmpty else { return nil }
        return code(before.isEmpty ? after : before).map { (number * scale, $0) }
    }

    static func code(_ text: String) -> String? {
        let s = text.trimmingCharacters(in: .whitespaces)
        if s.count == 1, let sign = s.first { return signs[sign] }
        let upper = s.uppercased()
        if known.contains(upper) { return upper }
        return names[s] ?? (s.hasSuffix("s") ? names[String(s.dropLast())] : nil)
    }

    /// The ones the European Central Bank publishes every working day.
    static let known: Set<String> = ["AUD", "BGN", "BRL", "CAD", "CHF", "CNY", "CZK", "DKK", "EUR", "GBP", "HKD", "HUF", "IDR", "ILS", "INR", "ISK", "JPY", "KRW", "MXN", "MYR",
                                     "NOK", "NZD", "PHP", "PLN", "RON", "SEK", "SGD", "THB", "TRY", "USD", "ZAR"]
    private static let signs: [Character: String] = ["$": "USD", "€": "EUR", "£": "GBP", "¥": "JPY", "₹": "INR", "₩": "KRW", "₪": "ILS", "₺": "TRY", "฿": "THB", "₱": "PHP"]
    private static let names: [String: String] = [
        "dollar": "USD", "buck": "USD", "us dollar": "USD", "euro": "EUR", "pound": "GBP", "quid": "GBP", "british pound": "GBP", "yen": "JPY", "rupee": "INR", "indian rupee": "INR",
        "yuan": "CNY", "renminbi": "CNY", "rmb": "CNY", "swiss franc": "CHF", "franc": "CHF", "won": "KRW", "swedish krona": "SEK", "norwegian krone": "NOK", "danish krone": "DKK",
        "real": "BRL", "reai": "BRL", "peso": "MXN", "mexican peso": "MXN", "philippine peso": "PHP", "rand": "ZAR", "zloty": "PLN", "zł": "PLN", "lira": "TRY", "shekel": "ILS", "baht": "THB",
        "ringgit": "MYR", "rupiah": "IDR", "koruna": "CZK", "forint": "HUF", "leu": "RON", "lei": "RON", "lev": "BGN", "canadian dollar": "CAD", "australian dollar": "AUD", "aussie dollar": "AUD",
        "singapore dollar": "SGD", "hong kong dollar": "HKD", "new zealand dollar": "NZD", "kiwi dollar": "NZD"
    ]

    /// `rates` are for one euro.
    static func convert(_ question: Question, rates: [String: Double]) -> Double? {
        func rate(_ code: String) -> Double? { code == "EUR" ? 1 : rates[code] }
        guard let from = rate(question.from), let to = rate(question.to), from > 0 else { return nil }
        return question.amount / from * to
    }
}

/// Emoji, flags and the signs that are hard to find on a keyboard, by name.
enum Emoji {
    struct Item: Equatable {
        let text: String
        /// All it can be found by.
        let name: String
        /// What it's called first of all.
        var title = ""
    }

    static let all: [Item] = {
        var list: [Item] = []
        for value in UInt32(0x203C)...0x1FAFF {
            guard let scalar = Unicode.Scalar(value), scalar.properties.isEmoji, !scalar.properties.isEmojiModifier, !(0x1F1E6...0x1F1FF).contains(value), let name = scalar.properties.name else { continue }
            let text = scalar.properties.isEmojiPresentation ? String(scalar) : String(scalar) + "\u{FE0F}"
            let plain = name.lowercased()
            list.append(Item(text: text, name: nicknames[text].map { $0 + " " + plain } ?? plain, title: plain))
        }
        list += together.map { Item(text: $0.0, name: $0.1) }
        let english = Locale(identifier: "en")
        for region in Locale.Region.isoRegions where region.identifier.count == 2 && region.identifier.allSatisfy(\.isLetter) {
            guard let country = english.localizedString(forRegionCode: region.identifier) else { continue }
            let flag = String(String.UnicodeScalarView(region.identifier.unicodeScalars.compactMap { Unicode.Scalar(0x1F1E6 + $0.value - 65) }))
            list.append(Item(text: flag, name: "flag " + country.lowercased()))
        }
        return list
    }()

    static let signs: [Item] = [("→", "arrow right"), ("←", "arrow left"), ("↑", "arrow up"), ("↓", "arrow down"), ("↔", "arrow both ways"), ("⇒", "double arrow implies"), ("⌘", "command key"), ("⌥", "option key"),
                                ("⌃", "control key"), ("⇧", "shift key"), ("⏎", "return key"), ("⎋", "escape key"), ("©", "copyright"), ("®", "registered"), ("™", "trademark"), ("°", "degree"), ("•", "bullet dot"),
                                ("…", "ellipsis dots"), ("—", "em dash"), ("–", "en dash"), ("€", "euro sign"), ("£", "pound sign"), ("¥", "yen sign"), ("₹", "rupee sign"), ("½", "half"), ("¼", "quarter"), ("¾", "three quarters"),
                                ("×", "times multiply"), ("÷", "divide"), ("±", "plus minus"), ("≈", "about approximately"), ("≠", "not equal"), ("≤", "less or equal"), ("≥", "greater or equal"), ("∞", "infinity"),
                                ("√", "square root"), ("π", "pi"), ("∑", "sum sigma"), ("µ", "micro mu"), ("Ω", "ohm omega"), ("✓", "tick check"), ("✗", "cross x"), ("★", "star"), ("☆", "star outline"), ("§", "section"),
                                ("¶", "paragraph"), ("“”", "quotes curly"), ("«»", "quotes french"), ("²", "squared superscript two"), ("³", "cubed superscript three"), ("¿", "question upside down"), ("¡", "exclamation upside down")]
        .map { Item(text: $0.0, name: $0.1) }

    /// To choose from before you've typed anything.
    static let popular = ["❤️", "😂", "👍", "🙏", "😍", "😊", "🔥", "🎉", "✨", "😭", "🥰", "😅", "🤔", "👏", "✅", "🚀", "💯", "👀", "🙌", "😎", "🤝", "💪", "😉", "🤣", "😘", "🥳", "💡", "👋", "😢", "🤷", "🙄", "😴", "☕", "🍕", "🎂", "⭐",
                          "🌈", "☀️", "❌", "⚠️", "📌", "📅", "💰", "🏠", "✈️", "🎁"]

    /// What people call them, where Unicode's own name is another.
    private static let nicknames: [String: String] = [
        "❤️": "red heart love", "👍": "thumbs up yes like ok", "👎": "thumbs down no dislike", "😂": "laughing crying lol tears of joy", "🤣": "rofl laughing", "😍": "heart eyes love", "🥰": "in love hearts",
        "😘": "kiss", "🙏": "please thank you pray", "🔥": "fire hot lit", "✨": "sparkles new magic", "🎉": "party congratulations tada", "✅": "check done tick yes", "❌": "cross no wrong", "⚠️": "warning", "💯": "hundred percent",
        "🤔": "thinking hmm", "😭": "crying sob", "😊": "happy smile blush", "😎": "cool sunglasses", "🤷": "shrug", "🤦": "facepalm", "👏": "clap applause bravo", "💪": "strong muscle", "👀": "eyes look", "🚀": "rocket ship launch",
        "💡": "idea light bulb", "⭐": "star", "🌟": "star glowing", "😅": "sweat smile phew", "😉": "wink", "😢": "sad cry tear", "😡": "angry mad", "😱": "scared shocked", "🥳": "party birthday", "🤝": "handshake deal",
        "👋": "wave hello bye", "💩": "poop", "☕": "coffee tea", "🍕": "pizza", "🍺": "beer", "🎂": "birthday cake", "🎁": "gift present", "📌": "pin", "📎": "paperclip", "🔒": "lock", "🔑": "key", "💰": "money bag",
        "📈": "chart up growth", "📉": "chart down", "⏰": "alarm clock", "📅": "calendar date", "🐛": "bug", "✈️": "plane flight travel", "🏠": "house home", "☀️": "sun sunny", "🌧️": "rain", "❄️": "snow cold", "🌈": "rainbow",
        "👌": "ok perfect", "✌️": "peace victory", "🤞": "fingers crossed luck", "🫶": "heart hands love", "💀": "skull dead", "😴": "sleeping tired", "🙄": "eye roll", "😬": "grimace awkward", "🤯": "mind blown", "🥹": "holding back tears touched"
    ]

    /// Those made of several.
    private static let together: [(String, String)] = [("❤️‍🔥", "heart on fire"), ("❤️‍🩹", "mending heart"), ("🏳️‍🌈", "rainbow flag pride"), ("🏴‍☠️", "pirate flag"), ("👨‍💻", "man technologist coding laptop"),
        ("👩‍💻", "woman technologist coding laptop"), ("👨‍🍳", "man cook chef"), ("👩‍🍳", "woman cook chef"), ("👩‍🚀", "woman astronaut"), ("👨‍🚀", "man astronaut"), ("👩‍🏫", "woman teacher"), ("👨‍🏫", "man teacher"),
        ("👨‍👩‍👧", "family"), ("👨‍👩‍👧‍👦", "family of four"), ("🧑‍🤝‍🧑", "people holding hands friends"), ("🙋‍♀️", "woman raising hand"), ("🙋‍♂️", "man raising hand"), ("🤷‍♀️", "woman shrug"), ("🤷‍♂️", "man shrug"),
        ("🤦‍♀️", "woman facepalm"), ("🤦‍♂️", "man facepalm"), ("🏃‍♀️", "woman running"), ("🏃‍♂️", "man running"), ("🧘‍♀️", "woman yoga"), ("🧘‍♂️", "man yoga"), ("😶‍🌫️", "face in clouds"), ("😮‍💨", "face exhaling sigh"),
        ("😵‍💫", "dizzy face spiral eyes"), ("🐻‍❄️", "polar bear"), ("🐦‍⬛", "black bird"), ("🏴󠁧󠁢󠁥󠁮󠁧󠁿", "flag england"), ("🏴󠁧󠁢󠁳󠁣󠁴󠁿", "flag scotland"), ("🏴󠁧󠁢󠁷󠁬󠁳󠁿", "flag wales")]

    /// Every word you type has to start a word of the name; the closer to the start and the shorter the name, the better.
    static func find(_ query: String, count: Int) -> [Item] {
        let words = QuickMatch.fold(query).split(separator: " ")
        guard !words.isEmpty else { return [] }
        var hits: [(item: Item, score: Double)] = []
        for item in signs + all {
            let parts = item.name.split(whereSeparator: { $0 == " " || $0 == "-" })
            var score = 0.0
            for word in words {
                guard let at = parts.firstIndex(where: { $0.hasPrefix(word) }) else { score = -1; break }
                score += (parts[at].count == word.count ? 1 : 0.6) - Double(min(at, 9)) * 0.04
            }
            guard score > 0 else { continue }
            // "fire" is the fire itself, not the fire engine.
            let whole = item.title == words.joined(separator: " ") || nicknames[item.text]?.hasPrefix(words.joined(separator: " ")) == true
            hits.append((item, score / Double(words.count) - Double(min(parts.count, 12)) * 0.01 + (whole ? 0.3 : 0)))
        }
        // (Equally good ones stay in the order of the catalogue.)
        let order = hits.indices.sorted { (a, b) -> Bool in hits[a].score == hits[b].score ? a < b : hits[a].score > hits[b].score }
        return order.prefix(count).map { hits[$0].item }
    }
}

/// "translate good morning", "good morning in French", "how do you say thank you in Japanese".
enum QuickTranslate {
    struct Wish: Equatable {
        let text: String
        /// Nil is the language you translated into last.
        var language: String?
        /// It can't mean anything else.
        let isPlain: Bool
    }

    static func read(_ typed: String, languages: [(code: String, names: [String])]) -> Wish? {
        var words = typed.trimmingCharacters(in: .whitespacesAndNewlines), isPlain = false
        for start in ["translate ", "how do you say ", "how do i say ", "how to say ", "what is ", "what's ", "what’s ", "say "] where words.lowercased().hasPrefix(start) {
            // ("What is" and "say" can begin anything. They only count with a language at the end.)
            isPlain = start == "translate " || start.hasPrefix("how")
            let rest = String(words.dropFirst(start.count))
            if let wish = named(rest, languages) { return Wish(text: wish.text, language: wish.code, isPlain: true) }
            guard start == "translate " else { return nil }
            words = clean(rest)
            return words.count > 1 ? Wish(text: words, language: nil, isPlain: isPlain) : nil
        }
        return named(words, languages).map { Wish(text: $0.text, language: $0.code, isPlain: false) }
    }

    /// The part before "in French", "to French" or "into French".
    private static func named(_ words: String, _ languages: [(code: String, names: [String])]) -> (text: String, code: String)? {
        for link in [" into ", " to ", " in "] {
            guard let place = words.range(of: link, options: [.backwards, .caseInsensitive]) else { continue }
            let name = QuickMatch.fold(clean(String(words[place.upperBound...])))
            guard let language = languages.first(where: { $0.names.contains { QuickMatch.fold($0) == name } }) else { continue }
            let text = clean(String(words[..<place.lowerBound]))
            return text.isEmpty ? nil : (text, language.code)
        }
        return nil
    }

    private static func clean(_ text: String) -> String { text.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”„‘’'?").union(.whitespacesAndNewlines)) }
}
