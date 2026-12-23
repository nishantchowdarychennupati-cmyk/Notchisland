import Foundation

/// Reads the usage lines Claude Code writes to its session logs and works out what they'd cost at Anthropic's
/// API prices. (On a Claude subscription you don't pay per token; the figure then shows what your plan is worth.)
enum CodeCost {
    struct Entry: Equatable {
        let id: String
        let model: String
        let time: Date
        let input: Int
        let output: Int
        let cacheWrite5m: Int
        let cacheWrite1h: Int
        let cacheRead: Int

        var tokens: Int { input + output + cacheWrite5m + cacheWrite1h + cacheRead }
    }

    /// Dollars per million tokens. Cache writes cost 1.25× input for five minutes and 2× for an hour; reads are
    /// a small share of the input price that differs by model.
    private struct Price {
        let input: Double, output: Double, read: Double
    }

    private static func price(_ model: String, prompt: Int) -> Price? {
        // Longest names first, so "opus-4-8" isn't taken for "opus-4".
        let table: [(String, Price)] = [
            ("fable-5-2", Price(input: 8, output: 40, read: 0.025)), ("mythos-5-2", Price(input: 8, output: 40, read: 0.025)),
            ("fable-5-1", Price(input: 10, output: 50, read: 0.025)), ("mythos-5-1", Price(input: 10, output: 50, read: 0.025)),
            ("fable-5", Price(input: 10, output: 50, read: 0.1)), ("mythos-5", Price(input: 10, output: 50, read: 0.1)),
            ("opus-5-6", Price(input: 4, output: 20, read: 0.05)), ("opus-5-5", Price(input: 4, output: 20, read: 0.05)),
            ("opus-5", Price(input: 5, output: 25, read: 0.1)), ("opus-4-8", Price(input: 5, output: 25, read: 0.1)),
            ("opus-4-7", Price(input: 5, output: 25, read: 0.1)), ("opus-4-6", Price(input: 5, output: 25, read: 0.1)),
            ("sonnet-5-6", Price(input: 2, output: 10, read: 0.05)), ("sonnet-5-5", Price(input: 2, output: 10, read: 0.05)),
            ("sonnet-5", Price(input: 2, output: 10, read: 0.1)), ("sonnet-4-6", Price(input: 3, output: 15, read: 0.1)),
            ("haiku-5-5", prompt > 100_000 ? Price(input: 0.5, output: 2.5, read: 0.1) : Price(input: 0.1, output: 0.5, read: 0.1)),
            ("haiku-4-5", Price(input: 1, output: 5, read: 0.1))
        ]
        return table.first { model.contains($0.0) }?.1
    }

    /// Nil for models without a known price, rather than a guess.
    static func dollars(_ e: Entry) -> Double? {
        guard let p = price(e.model, prompt: e.input + e.cacheRead + e.cacheWrite5m + e.cacheWrite1h) else { return nil }
        let input = Double(e.input) + Double(e.cacheWrite5m) * 1.25 + Double(e.cacheWrite1h) * 2 + Double(e.cacheRead) * p.read
        return (input * p.input + Double(e.output) * p.output) / 1_000_000
    }

    /// One line of a session log, if it's a reply with its token counts.
    static func entry(from line: Data) -> Entry? {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any], json["type"] as? String == "assistant",
              let message = json["message"] as? [String: Any], let usage = message["usage"] as? [String: Any],
              let model = message["model"] as? String, model.contains("claude"),
              let stamp = json["timestamp"] as? String, let time = parse(stamp) else { return nil }
        func count(_ key: String, in dict: [String: Any]?) -> Int { (dict?[key] as? NSNumber)?.intValue ?? 0 }
        let detail = usage["cache_creation"] as? [String: Any]
        let hour = count("ephemeral_1h_input_tokens", in: detail)
        let written = count("cache_creation_input_tokens", in: usage)
        // The same reply is logged once per block it contains; its id lets it be counted once.
        let id = (message["id"] as? String ?? "") + (json["requestId"] as? String ?? json["uuid"] as? String ?? "")
        return Entry(id: id, model: model, time: time, input: count("input_tokens", in: usage), output: count("output_tokens", in: usage),
                     cacheWrite5m: max(written - hour, 0), cacheWrite1h: hour, cacheRead: count("cache_read_input_tokens", in: usage))
    }

    private static func parse(_ stamp: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: stamp) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: stamp)
    }

    /// "claude-opus-5-6" → "Opus 5.6"
    static func name(_ model: String) -> String {
        let parts = model.replacingOccurrences(of: "claude-", with: "").split(separator: "-").map(String.init)
        guard let family = parts.first else { return model }
        let numbers = parts.dropFirst().filter { $0.count < 3 && Int($0) != nil }
        return family.prefix(1).uppercased() + family.dropFirst() + (numbers.isEmpty ? "" : " " + numbers.joined(separator: "."))
    }

    static func money(_ dollars: Double) -> String { String(format: "$%.2f", dollars) }

    /// 1_234_567 → "1.2M"
    static func short(_ tokens: Int) -> String {
        if tokens >= 1_000_000 { return String(format: "%.1fM", Double(tokens) / 1_000_000) }
        if tokens >= 1_000 { return "\(Int((Double(tokens) / 1_000).rounded()))K" }
        return "\(tokens)"
    }
}
