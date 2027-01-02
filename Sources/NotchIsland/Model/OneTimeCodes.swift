import Foundation

/// The six digits an authenticator app shows (RFC 6238), worked out from the secret a website gives you.
struct OneTimeCode: Codable, Equatable, Identifiable {
    enum Hash: String, Codable { case sha1, sha256, sha512 }

    var id = UUID()
    var issuer: String
    var account: String
    /// As the website writes it, in base 32.
    var secret: String
    var digits = 6
    var period = 30
    var hash = Hash.sha1

    var title: String { issuer.isEmpty ? account : issuer }

    /// `otpauth://totp/GitHub:me?secret=…`, which is what the QR code on the website says.
    init?(link: String) {
        guard let parts = URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines)), parts.scheme?.lowercased() == "otpauth", parts.host?.lowercased() == "totp" else { return nil }
        func item(_ name: String) -> String? { parts.queryItems?.first { $0.name.lowercased() == name }?.value }
        guard let secret = item("secret"), Self.bytes(secret) != nil else { return nil }
        let label = parts.path.hasPrefix("/") ? String(parts.path.dropFirst()) : parts.path
        let names = label.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        self.init(issuer: item("issuer") ?? (names.count > 1 ? names[0] : ""), account: names.last ?? "", secret: secret)
        if let digits = item("digits").flatMap(Int.init), (6...8).contains(digits) { self.digits = digits }
        if let period = item("period").flatMap(Int.init), (10...120).contains(period) { self.period = period }
        if let hash = item("algorithm").flatMap({ Hash(rawValue: $0.lowercased()) }) { self.hash = hash }
    }

    init(issuer: String, account: String, secret: String) { (self.issuer, self.account, self.secret) = (issuer, account, secret) }

    /// Base 32, however it's written: small letters, spaces and dashes are fine.
    static func bytes(_ text: String) -> [UInt8]? {
        let clean = text.uppercased().filter { !" -=".contains($0) }
        guard clean.count >= 8 else { return nil }
        var result: [UInt8] = [], held: UInt32 = 0, count = 0
        for letter in clean.utf8 {
            let value: UInt8
            switch letter {
            case 65...90: value = letter - 65
            case 50...55: value = letter - 50 + 26
            default: return nil
            }
            held = (held << 5 | UInt32(value)) & 0xFFFF
            count += 5
            if count >= 8 { count -= 8; result.append(UInt8(truncatingIfNeeded: held >> UInt32(count))) }
        }
        return result
    }

    /// The counter goes in as eight bytes; `sign` is the keyed hash.
    func code(at date: Date, sign: (Hash, [UInt8], [UInt8]) -> [UInt8]) -> String? {
        guard let key = Self.bytes(secret) else { return nil }
        let step = UInt64(max(date.timeIntervalSince1970, 0)) / UInt64(period)
        let sum = sign(hash, key, (0..<8).map { UInt8(truncatingIfNeeded: step >> UInt64(56 - 8 * $0)) })
        guard let last = sum.last, sum.count >= 20 else { return nil }
        let at = Int(last & 15)
        let number = (UInt32(sum[at] & 127) << 24) | (UInt32(sum[at + 1]) << 16) | (UInt32(sum[at + 2]) << 8) | UInt32(sum[at + 3])
        let digits = min(max(self.digits, 6), 8), wrap = [6: UInt32(1_000_000), 7: 10_000_000, 8: 100_000_000][digits]!
        let text = String(number % wrap)
        return String(repeating: "0", count: digits - text.count) + text
    }

    func secondsLeft(at date: Date) -> Double { Double(period) - date.timeIntervalSince1970.truncatingRemainder(dividingBy: Double(period)) }

    /// "123 456", which is easier to carry over by eye.
    static func spaced(_ code: String) -> String { code.count < 6 ? code : String(code.prefix(code.count / 2)) + " " + String(code.dropFirst(code.count / 2)) }
}
