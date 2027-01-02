import Foundation

/// Things you copy that shouldn't stay in a history: card numbers, keys for websites and programs.
enum SecretText {
    enum Kind: String { case card = "Card number", key = "Access key" }

    static func kind(of text: String) -> Kind? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 12, clean.count < 5000 else { return nil }
        if isCard(clean) { return .card }
        if clean.contains("-----BEGIN ") && clean.contains("PRIVATE KEY-----") { return .key }
        guard clean.count < 400, !clean.contains(where: \.isWhitespace) else { return nil }
        let starts = ["sk-", "sk_live_", "rk_live_", "ghp_", "gho_", "ghs_", "github_pat_", "glpat-", "xoxb-", "xoxp-", "xapp-", "AKIA", "ASIA", "AIza", "hf_", "npm_", "pypi-", "SG.", "dop_v1_", "shpat_"]
        return starts.contains { clean.hasPrefix($0) && clean.count >= max(20, $0.count + 12) } ? .key : nil
    }

    /// 13 to 19 digits, spaces and dashes allowed, that add up the way card numbers do.
    static func isCard(_ text: String) -> Bool {
        guard text.allSatisfy({ ($0.isASCII && $0.isNumber) || $0 == " " || $0 == "-" }) else { return false }
        let digits = text.compactMap(\.wholeNumberValue)
        // (They begin with 2 to 6. That leaves out most phone numbers, times and serial numbers.)
        guard (13...19).contains(digits.count), (2...6).contains(digits[0]), Set(digits).count > 1 else { return false }
        let sum = digits.reversed().enumerated().reduce(0) { $0 + ($1.offset % 2 == 0 ? $1.element : ($1.element * 2 > 9 ? $1.element * 2 - 9 : $1.element * 2)) }
        return sum % 10 == 0
    }
}
