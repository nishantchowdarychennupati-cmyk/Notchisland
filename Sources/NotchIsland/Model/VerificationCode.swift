import Foundation

/// Finds a one-time code in a message ("Your code is 482 913"), so it can be copied with one press.
enum VerificationCode {
    private static let hints = ["code", "otp", "passcode", "verification", "verify", "one-time", "one time", "2fa", "security", "login", "log in", "sign in",
                                "código", "codigo", "bestätigung", "vérification", "verifica", "pin"]

    // Four to eight digits, perhaps split in the middle ("123-456") or with a letter prefix ("G-482913").
    private static let regex = try? NSRegularExpression(pattern: #"(?<![\d.,/$€£₹:#+])(?<!\d-)(\d{3}[ -]\d{3,4}|\d{4,8})(?![\d.,/%:]*\d)"#)

    static func find(in text: String) -> String? {
        let lower = text.lowercased()
        guard hints.contains(where: lower.contains) else { return nil }
        guard let regex else { return nil }
        let ns = text as NSString
        var best: (code: String, score: Int)?
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let code = ns.substring(with: match.range(at: 1)).filter(\.isNumber)
            var score = code.count == 6 ? 3 : 0
            // Years and "expires in 1000 seconds" look like codes too.
            if code.count == 4, let year = Int(code), (1990...2040).contains(year) { score -= 3 }
            let before = ns.substring(to: match.range.location).lowercased().suffix(28), after = ns.substring(from: NSMaxRange(match.range)).lowercased().prefix(28)
            if hints.contains(where: before.contains) { score += 3 }
            if hints.contains(where: after.contains) { score += 2 }
            for unit in ["minute", "min ", "second", "hour", "day", "km", "am", "pm"] where after.trimmingCharacters(in: .whitespaces).hasPrefix(unit) { score -= 4 }
            if score > (best?.score ?? 0) { best = (code, score) }
        }
        return best?.code
    }
}
