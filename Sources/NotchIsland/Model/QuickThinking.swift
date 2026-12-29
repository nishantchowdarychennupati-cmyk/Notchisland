import Foundation

// The parts of the command bar that only think: sums, lengths of time, units and matching names.
// Nothing here touches the screen, so it can be tested on its own.

/// Works out sums as you type them: "12.5 * 4", "(3+4)^2", "15% of 80", "20% off 60", "sqrt 81".
enum QuickMath {
    static func evaluate(_ text: String) -> Double? {
        var s = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("=") { s.removeFirst() }
        if s.hasSuffix("=") { s.removeLast() }
        // Only a sum if there's something to do with the numbers.
        guard s.contains(where: \.isNumber) || s.contains("pi") else { return nil }
        if let percent = percentPhrase(s) { return percent }
        for (word, symbol) in [("×", "*"), ("÷", "/"), ("−", "-"), (" x ", "*"), (" times ", "*"), (" plus ", "+"),
                               (" minus ", "-"), ("divided by", "/")] {
            s = s.replacingOccurrences(of: word, with: symbol)
        }
        s = plainNumbers(s)
        guard s.contains(where: { "+-*/^%".contains($0) }) || s.contains("sqrt") || s.contains("(") else { return nil }
        var parser = Parser(s)
        guard let value = parser.expression(), parser.atEnd, value.isFinite else { return nil }
        // "-5" or "50%" on their own aren't questions.
        return parser.operations > 0 ? value : nil
    }

    /// "1,000" and "1,000.50", but "12,50" and "1.000,50" as well.
    static func number(_ text: String) -> Double? { Double(plain(text)) }

    /// One number, written the way a computer reads it.
    private static func plain(_ text: String) -> String {
        var s = text
        let commas = s.filter { $0 == "," }.count, dots = s.filter { $0 == "." }.count
        if commas > 0, dots > 0 {
            // The last of them is the decimal one.
            let decimal: Character = s.lastIndex(of: ",")! > s.lastIndex(of: ".")! ? "," : "."
            s.removeAll { ($0 == "," || $0 == ".") && $0 != decimal }
        } else if commas == 1, let comma = s.firstIndex(of: ","), s.hasPrefix("0,") || (1...2).contains(s.distance(from: comma, to: s.endIndex) - 1) {
            // (Two digits after it are cents; three are thousands.)
        } else if commas > 0 || dots > 1 {
            s.removeAll { $0 == "," || $0 == "." }
        }
        return s.replacingOccurrences(of: ",", with: ".")
    }

    /// The same for every number in a sum.
    private static func plainNumbers(_ text: String) -> String {
        var out = "", run = ""
        for c in text + " " {
            if c.isASCII && c.isNumber || !run.isEmpty && (c == "," || c == ".") { run.append(c); continue }
            if !run.isEmpty {
                while let last = run.last, last == "," || last == "." { run.removeLast() }
                out += plain(run)
                run = ""
            }
            if c != "," { out.append(c) }
        }
        return out
    }

    /// Grouped, and without a tail of rounding noise.
    static func format(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 { return Int64(value).formatted(.number) }
        let digits = abs(value) >= 1 ? 6 : 10
        return value.formatted(.number.precision(.fractionLength(0...digits)))
    }

    private static func percentPhrase(_ s: String) -> Double? {
        for (word, combine) in [(" of ", { (p: Double, n: Double) in n * p / 100 }), (" off ", { p, n in n * (1 - p / 100) }),
                                (" on ", { p, n in n * (1 + p / 100) })] as [(String, (Double, Double) -> Double)] {
            guard let range = s.range(of: word) else { continue }
            let left = s[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let right = s[range.upperBound...].filter { !"$€£₹".contains($0) }.trimmingCharacters(in: .whitespaces)
            guard left.hasSuffix("%") || left.hasSuffix("percent"), let whole = number(right),
                  let percent = number(left.replacingOccurrences(of: "percent", with: "").replacingOccurrences(of: "%", with: "")
                    .trimmingCharacters(in: .whitespaces)) else { continue }
            return combine(percent, whole)
        }
        return nil
    }

    private struct Parser {
        private let characters: [Character]
        private var i = 0
        private(set) var operations = 0
        private var depth = 0

        init(_ text: String) { characters = Array(text.filter { !$0.isWhitespace }) }

        var atEnd: Bool { i >= characters.count }
        private var next: Character? { i < characters.count ? characters[i] : nil }

        private mutating func take(_ options: String) -> Character? {
            guard let c = next, options.contains(c) else { return nil }
            i += 1
            return c
        }

        private mutating func take(word: String) -> Bool {
            let letters = Array(word)
            guard i + letters.count <= characters.count, Array(characters[i..<(i + letters.count)]) == letters else { return false }
            i += letters.count
            return true
        }

        mutating func expression() -> Double? {
            depth += 1
            defer { depth -= 1 }
            guard depth < 40, var value = term() else { return nil }
            while let op = take("+-") {
                guard let right = term() else { return nil }
                operations += 1
                value = op == "+" ? value + right : value - right
            }
            return value
        }

        private mutating func term() -> Double? {
            guard var value = factor() else { return nil }
            while true {
                if let op = take("*/") {
                    guard let right = factor() else { return nil }
                    operations += 1
                    value = op == "*" ? value * right : value / right
                } else if next == "(" {
                    // 2(3+4)
                    guard let right = factor() else { return nil }
                    operations += 1
                    value *= right
                } else {
                    return value
                }
            }
        }

        private mutating func factor() -> Double? {
            if take("-") != nil { return factor().map { -$0 } }
            if take("+") != nil { return factor() }
            guard var base = primary() else { return nil }
            while take("%") != nil { base /= 100 }
            if take("^") != nil {
                guard let power = factor() else { return nil }
                operations += 1
                return pow(base, power)
            }
            return base
        }

        private mutating func primary() -> Double? {
            if take("(") != nil {
                guard let value = expression(), take(")") != nil else { return nil }
                return value
            }
            if take(word: "sqrt") || take("√") != nil {
                guard let value = factor(), value >= 0 else { return nil }
                operations += 1
                return value.squareRoot()
            }
            if take(word: "pi") || take("π") != nil { return Double.pi }
            _ = take("$€£₹")
            let start = i
            while let c = next, c.isASCII, c.isNumber || c == "." { i += 1 }
            guard i > start else { return nil }
            return Double(String(characters[start..<i]))
        }
    }
}

/// Reads lengths of time: "10", "10 min", "1h 30m", "90 seconds", "1:30" and keeps the words around them.
enum QuickTime {
    /// Seconds, and whatever else was typed (a name for the timer). `bare` allows a plain number to mean minutes.
    static func parse(_ text: String, bare: Bool) -> (seconds: Double, rest: String)? {
        let words = text.lowercased().split(separator: " ").map(String.init)
        let original = text.split(separator: " ").map(String.init)
        var total = 0.0, used = Set<Int>(), i = 0
        while i < words.count {
            let word = words[i]
            if let clock = clockTime(word), used.isEmpty {
                total += clock
                used.insert(i)
            } else if let whole = compact(word) {
                total += whole
                used.insert(i)
            } else if let number = Double(word), number > 0 {
                if i + 1 < words.count, let unit = unit(words[i + 1]) {
                    total += number * unit
                    used.formUnion([i, i + 1])
                    i += 1
                } else if bare && used.isEmpty {
                    total += number * 60
                    used.insert(i)
                }
            } else if (word == "an" || word == "a"), i + 1 < words.count, let unit = unit(words[i + 1]) {
                total += unit
                used.formUnion([i, i + 1])
                i += 1
            } else if word == "half", i + 2 < words.count, words[i + 1] == "an", words[i + 2].hasPrefix("hour") {
                total += 1800
                used.formUnion([i, i + 1, i + 2])
                i += 2
            }
            i += 1
        }
        guard total > 0, total <= 24 * 3600 else { return nil }
        let filler: Set<String> = ["for", "and", "in", "called", "named", "to"]
        var rest = original.enumerated().filter { !used.contains($0.offset) }.map(\.element)
        while let first = rest.first, filler.contains(first.lowercased()) { rest.removeFirst() }
        while let last = rest.last, filler.contains(last.lowercased()) { rest.removeLast() }
        return (total, rest.joined(separator: " "))
    }

    /// "10 min", "1 h 30 min", "45 s"
    static func describe(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        var parts: [String] = []
        if s >= 3600 { parts.append("\(s / 3600) h") }
        if s / 60 % 60 > 0 { parts.append("\(s / 60 % 60) min") }
        if s % 60 > 0 && s < 3600 { parts.append("\(s % 60) s") }
        return parts.isEmpty ? "0 s" : parts.joined(separator: " ")
    }

    private static func unit(_ word: String) -> Double? {
        switch word {
        case "s", "sec", "secs", "second", "seconds": return 1
        case "m", "min", "mins", "minute", "minutes": return 60
        case "h", "hr", "hrs", "hour", "hours": return 3600
        default: return nil
        }
    }

    /// "10m", "1h30m", "1h30", "90s", "25min"
    private static func compact(_ word: String) -> Double? {
        guard word.first?.isNumber == true, word.contains(where: \.isLetter) else { return nil }
        var total = 0.0, number = "", letters = "", last = 0.0
        func flush() -> Bool {
            guard let value = Double(number), let scale = unit(letters) else { return false }
            total += value * scale
            last = scale
            number = ""
            letters = ""
            return true
        }
        for c in word {
            if c.isNumber || c == "." {
                if !letters.isEmpty, !flush() { return nil }
                number.append(c)
            } else {
                letters.append(c)
            }
        }
        if letters.isEmpty {
            // "1h30": the trailing number is the next unit down.
            guard let value = Double(number), last > 1 else { return nil }
            return total + value * last / 60
        }
        return flush() ? total : nil
    }

    /// "1:30" is a minute and a half, "1:05:00" is an hour and five minutes.
    private static func clockTime(_ word: String) -> Double? {
        let parts = word.split(separator: ":", omittingEmptySubsequences: false).map { Double($0) }
        guard parts.count == 2 || parts.count == 3, !parts.contains(nil) else { return nil }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }
}

/// "5 km in miles", "72 f to c", "3 cups in ml", "2.5 gb in mb"
enum QuickUnits {
    struct Answer: Equatable {
        let value: Double
        let symbol: String
        let question: String
        var text: String { "\(QuickMath.format(value)) \(symbol)" }
    }

    static func convert(_ text: String) -> Answer? {
        let s = text.lowercased().trimmingCharacters(in: .whitespaces)
        for separator in [" in ", " to ", " into ", " as "] {
            guard let range = s.range(of: separator, options: .backwards) else { continue }
            let left = s[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let right = s[range.upperBound...].trimmingCharacters(in: .whitespaces)
            let digits = left.prefix { $0.isNumber || $0 == "." || $0 == "-" || $0 == "," }
            let name = left.dropFirst(digits.count).trimmingCharacters(in: .whitespaces)
            guard let number = QuickMath.number(String(digits)),
                  let from = table[name], let to = table[right], type(of: from) == type(of: to), from != to else { continue }
            let result = Measurement(value: number, unit: from).converted(to: to)
            return Answer(value: result.value, symbol: to.symbol, question: "\(QuickMath.format(number)) \(from.symbol)")
        }
        return nil
    }

    private static let table: [String: Dimension] = {
        var t: [String: Dimension] = [:]
        func add(_ unit: Dimension, _ names: String...) { names.forEach { t[$0] = unit } }
        add(UnitLength.kilometers, "km", "kms", "kilometer", "kilometers", "kilometre", "kilometres")
        add(UnitLength.meters, "m", "meter", "meters", "metre", "metres")
        add(UnitLength.centimeters, "cm", "centimeter", "centimeters", "centimetre", "centimetres")
        add(UnitLength.millimeters, "mm", "millimeter", "millimeters", "millimetre", "millimetres")
        add(UnitLength.miles, "mi", "mile", "miles")
        add(UnitLength.yards, "yd", "yard", "yards")
        add(UnitLength.feet, "ft", "foot", "feet", "'")
        add(UnitLength.inches, "in", "inch", "inches", "\"")
        add(UnitMass.kilograms, "kg", "kgs", "kilo", "kilos", "kilogram", "kilograms")
        add(UnitMass.grams, "g", "gram", "grams")
        add(UnitMass.pounds, "lb", "lbs", "pound", "pounds")
        add(UnitMass.ounces, "oz", "ounce", "ounces")
        add(UnitMass.stones, "st", "stone", "stones")
        add(UnitTemperature.celsius, "c", "°c", "celsius", "degrees c", "degrees celsius")
        add(UnitTemperature.fahrenheit, "f", "°f", "fahrenheit", "degrees f", "degrees fahrenheit")
        add(UnitTemperature.kelvin, "k", "kelvin")
        add(UnitVolume.liters, "l", "liter", "liters", "litre", "litres")
        add(UnitVolume.milliliters, "ml", "milliliter", "milliliters", "millilitre", "millilitres")
        add(UnitVolume.cups, "cup", "cups")
        add(UnitVolume.tablespoons, "tbsp", "tablespoon", "tablespoons")
        add(UnitVolume.teaspoons, "tsp", "teaspoon", "teaspoons")
        add(UnitVolume.fluidOunces, "fl oz", "fluid ounce", "fluid ounces")
        add(UnitVolume.pints, "pt", "pint", "pints")
        add(UnitVolume.gallons, "gal", "gallon", "gallons")
        add(UnitSpeed.kilometersPerHour, "km/h", "kmh", "kph")
        add(UnitSpeed.milesPerHour, "mph")
        add(UnitSpeed.metersPerSecond, "m/s")
        add(UnitSpeed.knots, "kn", "knot", "knots")
        add(UnitInformationStorage.bytes, "b", "byte", "bytes")
        add(UnitInformationStorage.kilobytes, "kb", "kilobyte", "kilobytes")
        add(UnitInformationStorage.megabytes, "mb", "megabyte", "megabytes")
        add(UnitInformationStorage.gigabytes, "gb", "gigabyte", "gigabytes")
        add(UnitInformationStorage.terabytes, "tb", "terabyte", "terabytes")
        add(UnitDuration.seconds, "s", "sec", "second", "seconds")
        add(UnitDuration.minutes, "min", "mins", "minute", "minutes")
        add(UnitDuration.hours, "h", "hr", "hrs", "hour", "hours")
        add(UnitArea.squareMeters, "m2", "sqm", "square meters", "square metres")
        add(UnitArea.squareFeet, "ft2", "sqft", "square feet")
        add(UnitArea.acres, "acre", "acres")
        add(UnitArea.hectares, "ha", "hectare", "hectares")
        return t
    }()
}

/// How well what you typed matches a name: 0 not at all, 1 exactly. Finds "vsc" in "Visual Studio Code".
enum QuickMatch {
    static func score(_ query: String, _ name: String) -> Double { score(folded: fold(query), in: fold(name)) }

    /// For long lists, whose names are folded once and kept.
    static func score(folded q: String, in n: String) -> Double {
        guard !q.isEmpty, !n.isEmpty else { return 0 }
        if q == n { return 1 }
        if n.hasPrefix(q) { return 0.92 - 0.1 * lengthPenalty(q, n) }
        let words = n.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        if words.contains(where: { $0.hasPrefix(q) }) { return 0.8 - 0.1 * lengthPenalty(q, n) }
        let initials = String(words.compactMap(\.first))
        if q.count > 1, initials.hasPrefix(q) { return 0.75 }
        // Several words, each starting a word of the name in order: "dash day" → "Dashboard Day".
        let parts = q.split(separator: " ")
        if parts.count > 1 {
            var rest = words[...]
            var all = true
            for part in parts {
                guard let at = rest.firstIndex(where: { $0.hasPrefix(part) }) else { all = false; break }
                rest = rest[(at + 1)...]
            }
            if all { return 0.78 - 0.1 * lengthPenalty(q, n) }
        }
        if q.count > 2, n.contains(q) { return 0.55 }
        // Letters in order, starting at the start of a word ("sfri" → "Safari").
        if q.count > 2, let first = q.first, words.contains(where: { $0.first == first && isSubsequence(q, String($0)) }) { return 0.4 }
        return 0
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
    }

    private static func lengthPenalty(_ q: String, _ n: String) -> Double { 1 - Double(q.count) / Double(max(n.count, 1)) }

    private static func isSubsequence(_ q: String, _ n: String) -> Bool {
        var i = n.startIndex
        for c in q {
            guard let found = n[i...].firstIndex(of: c) else { return false }
            i = n.index(after: found)
        }
        return true
    }
}
