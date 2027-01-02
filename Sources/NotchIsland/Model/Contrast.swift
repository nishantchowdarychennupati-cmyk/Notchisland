import Foundation

/// How well one colour can be read on another, by the rules websites go by (WCAG 2).
enum Contrast {
    static func parts(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        if text.count == 3 { text = text.map { "\($0)\($0)" }.joined() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        return (Double(value >> 16 & 255) / 255, Double(value >> 8 & 255) / 255, Double(value & 255) / 255)
    }

    static func light(_ hex: String) -> Double? {
        guard let c = parts(hex) else { return nil }
        func line(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * line(c.r) + 0.7152 * line(c.g) + 0.0722 * line(c.b)
    }

    static func ratio(_ a: String, _ b: String) -> Double? {
        guard let x = light(a), let y = light(b) else { return nil }
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    static func verdict(_ ratio: Double) -> String {
        ratio >= 7 ? "AAA: reads well at any size" : ratio >= 4.5 ? "AA: fine for text" : ratio >= 3 ? "Large text only" : "Too little for text"
    }
}
