import AppKit
import SwiftUI

extension Color {
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }

    var hexString: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "#FF9F0A" }
        func byte(_ x: CGFloat) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }
}

extension CGImage {
    /// The colour that stands out in the picture (not its muddy average), adjusted so it reads well as an
    /// accent on black or dark glass. Neutral covers give a soft white.
    func prominentColor() -> NSColor? {
        let side = 28
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(self, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        // Sort the vivid pixels into hues and keep the strongest group.
        struct Group { var weight = 0.0, red = 0.0, green = 0.0, blue = 0.0 }
        var groups = [Group](repeating: Group(), count: 12)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let red = Double(pixels[i]) / 255, green = Double(pixels[i + 1]) / 255, blue = Double(pixels[i + 2]) / 255
            let high = max(red, green, blue), low = min(red, green, blue)
            let spread = high - low
            guard high > 0.2, spread / high > 0.24 else { continue }
            var hue: Double
            if high == red {
                hue = (green - blue) / spread
            } else if high == green {
                hue = (blue - red) / spread + 2
            } else {
                hue = (red - green) / spread + 4
            }
            if hue < 0 { hue += 6 }
            let index = min(Int(hue * 2), 11)
            let saturation = spread / high
            let weight = saturation * saturation * high
            groups[index].weight += weight
            groups[index].red += red * weight
            groups[index].green += green * weight
            groups[index].blue += blue * weight
        }
        guard let best = groups.max(by: { $0.weight < $1.weight }), best.weight > Double(side * side) * 0.012 else {
            return NSColor(white: 0.92, alpha: 1)
        }
        let base = NSColor(srgbRed: best.red / best.weight, green: best.green / best.weight, blue: best.blue / best.weight, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        base.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let vivid = NSColor(hue: h, saturation: min(max(s, 0.45), 0.9), brightness: max(b, 0.9), alpha: 1)
        // Deep blues and purples look dark even at full brightness; lift them towards white.
        guard let rgb = vivid.usingColorSpace(.sRGB) else { return vivid }
        let luminance = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
        return luminance < 0.36 ? (rgb.blended(withFraction: min(0.36 - luminance + 0.08, 0.4), of: .white) ?? rgb) : rgb
    }
}

extension Color {
    /// What can be read on this colour: black on the bright ones, white on the deep ones (blue, purple, red).
    var ink: Color {
        guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return .black }
        func light(_ part: CGFloat) -> Double { part <= 0.04045 ? Double(part) / 12.92 : pow((Double(part) + 0.055) / 1.055, 2.4) }
        return 0.2126 * light(rgb.redComponent) + 0.7152 * light(rgb.greenComponent) + 0.0722 * light(rgb.blueComponent) > 0.3 ? .black : .white
    }
}

extension Date {
    /// "3:46" or "15:46", as the lock screen writes it. (SwiftUI's own format, told to leave out AM and PM, makes it "03:46".)
    var clock: String {
        let words = DateFormatter()
        words.locale = .autoupdatingCurrent
        words.setLocalizedDateFormatFromTemplate("jmm")
        words.dateFormat = words.dateFormat.filter { $0 != "a" }.trimmingCharacters(in: .whitespaces)
        return words.string(from: self)
    }
}

extension TimelineSchedule where Self == PeriodicTimelineSchedule {
    /// Ticks at the moment the seconds since then change. (Ticking from "now" shows some seconds for longer than others,
    /// and skips one now and then.)
    static func seconds(since start: Date?) -> PeriodicTimelineSchedule { .periodic(from: (start ?? Date()).addingTimeInterval(0.01), by: 1) }

    /// Ticks when the seconds of the song change, and not at all while it's paused.
    static func song(_ media: MediaController) -> PeriodicTimelineSchedule {
        media.isPlaying ? .seconds(since: Date().addingTimeInterval(-media.position(at: Date()))) : .periodic(from: .now, by: 3600)
    }
}

/// SF Symbols come and go between macOS versions; a missing one draws nothing at all.
enum Symbol {
    private static var known: [String: Bool] = [:]

    static func exists(_ name: String) -> Bool {
        if let answer = known[name] { return answer }
        let answer = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        known[name] = answer
        return answer
    }

    /// The first of these that this macOS has.
    static func first(_ names: String...) -> String { names.first(where: exists) ?? names.last ?? "circle" }
}

enum SystemSettingsLink {
    /// Opens a System Settings pane by its identifier (e.g. "com.apple.BluetoothSettings").
    static func openPane(_ identifier: String) {
        guard let url = URL(string: "x-apple.systempreferences:\(identifier)") else { return }
        Front.leave()
        Front.open(url)
    }

    /// Opens a list under Privacy & Security.
    static func open(_ anchor: String) {
        // (Since macOS 27.3 no link leads to Full Disk Access, only to the page it's on.)
        openPane(Permission.hasNewLists && anchor == "Privacy_AllFiles" ? "com.apple.settings.PrivacySecurity.extension" : "com.apple.preference.security?\(anchor)")
    }
}

func formatTime(_ seconds: Double) -> String {
    let s = max(0, Int(seconds))
    if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
    return String(format: "%d:%02d", s / 60, s % 60)
}
