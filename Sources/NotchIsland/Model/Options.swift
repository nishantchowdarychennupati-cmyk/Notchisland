import AppKit
import CoreImage
import SwiftUI

// MARK: - Mirror

enum MirrorShape: String, CaseIterable, Identifiable {
    case rounded, circle, capsule, squircle, hexagon, heart
    var id: Self { self }

    var title: String {
        switch self {
        case .rounded: return "Rounded"
        case .circle: return "Circle"
        case .capsule: return "Capsule"
        case .squircle: return "Squircle"
        case .hexagon: return "Hexagon"
        case .heart: return "Heart"
        }
    }

    var symbol: String {
        switch self {
        case .rounded: return "rectangle.fill"
        case .circle: return "circle.fill"
        case .capsule: return "capsule.fill"
        case .squircle: return "app.fill"
        case .hexagon: return "hexagon.fill"
        case .heart: return "heart.fill"
        }
    }

    /// Width relative to height.
    var aspect: CGFloat {
        switch self {
        case .rounded: return 4.0 / 3.0
        case .capsule: return 1.9
        default: return 1
        }
    }

    var shape: AnyShape {
        switch self {
        case .rounded: return AnyShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        case .circle: return AnyShape(Circle())
        case .capsule: return AnyShape(Capsule())
        case .squircle: return AnyShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
        case .hexagon: return AnyShape(HexagonShape())
        case .heart: return AnyShape(HeartShape())
        }
    }
}

enum MirrorFilter: String, CaseIterable, Identifiable {
    case none, mono, noir, chrome, warm, cool, fade
    var id: Self { self }

    var title: String {
        switch self {
        case .none: return "Natural"
        case .mono: return "Mono"
        case .noir: return "Noir"
        case .chrome: return "Vivid"
        case .warm: return "Warm"
        case .cool: return "Cool"
        case .fade: return "Fade"
        }
    }

    /// Core Image filter applied to the camera layer.
    var ciName: String? {
        switch self {
        case .none: return nil
        case .mono: return "CIPhotoEffectMono"
        case .noir: return "CIPhotoEffectNoir"
        case .chrome: return "CIPhotoEffectChrome"
        case .warm: return "CIPhotoEffectInstant"
        case .cool: return "CIPhotoEffectProcess"
        case .fade: return "CIPhotoEffectFade"
        }
    }
}

struct HexagonShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        for i in 0..<6 {
            let angle = CGFloat(i) * .pi / 3 - .pi / 2
            let point = CGPoint(x: c.x + r * cos(angle), y: c.y + r * sin(angle))
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        p.closeSubpath()
        return p
    }
}

struct HeartShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY + h * 0.98))
        p.addCurve(to: CGPoint(x: rect.minX, y: rect.minY + h * 0.32),
                   control1: CGPoint(x: rect.minX + w * 0.32, y: rect.minY + h * 0.78),
                   control2: CGPoint(x: rect.minX, y: rect.minY + h * 0.58))
        p.addArc(center: CGPoint(x: rect.minX + w * 0.25, y: rect.minY + h * 0.3), radius: w * 0.25,
                 startAngle: .degrees(175), endAngle: .degrees(-10), clockwise: false)
        p.addArc(center: CGPoint(x: rect.minX + w * 0.75, y: rect.minY + h * 0.3), radius: w * 0.25,
                 startAngle: .degrees(190), endAngle: .degrees(5), clockwise: false)
        p.addCurve(to: CGPoint(x: rect.midX, y: rect.minY + h * 0.98),
                   control1: CGPoint(x: rect.maxX, y: rect.minY + h * 0.58),
                   control2: CGPoint(x: rect.minX + w * 0.68, y: rect.minY + h * 0.78))
        p.closeSubpath()
        return p
    }
}

// MARK: - Motion

enum TabTransition: String, CaseIterable, Identifiable {
    case depth, slide, fade, zoom, flip, blur
    var id: Self { self }

    var title: String {
        switch self {
        case .depth: return "Depth"
        case .slide: return "Slide"
        case .fade: return "Fade"
        case .zoom: return "Zoom"
        case .flip: return "Flip"
        case .blur: return "Blur"
        }
    }

    func transition(forward: Bool) -> AnyTransition {
        switch self {
        case .depth:
            // The new page glides in from the side while coming into focus; the old one recedes.
            return .asymmetric(
                insertion: .modifier(active: DepthModifier(amount: 1, dx: forward ? 26 : -26),
                                     identity: DepthModifier(amount: 0, dx: 0))
                    .animation(.spring(response: 0.36, dampingFraction: 0.9).delay(0.07)),
                // The old page clears out first, so two pages are never readable on top of each other.
                removal: .modifier(active: DepthModifier(amount: 1, dx: forward ? -14 : 14),
                                   identity: DepthModifier(amount: 0, dx: 0))
                    .animation(.easeOut(duration: 0.1))
            )
        case .slide:
            return .asymmetric(
                insertion: .opacity.combined(with: .move(edge: forward ? .trailing : .leading)),
                removal: .opacity.combined(with: .move(edge: forward ? .leading : .trailing))
            )
        case .fade:
            return .opacity
        case .zoom:
            return .asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.85)),
                removal: .opacity.combined(with: .scale(scale: 1.1))
            )
        case .flip:
            return .asymmetric(
                insertion: .modifier(active: FlipModifier(angle: forward ? 70 : -70), identity: FlipModifier(angle: 0))
                    .combined(with: .opacity),
                removal: .modifier(active: FlipModifier(angle: forward ? -70 : 70), identity: FlipModifier(angle: 0))
                    .combined(with: .opacity)
            )
        case .blur:
            return AnyTransition(.blurReplace)
        }
    }
}

struct FlipModifier: ViewModifier {
    let angle: Double
    func body(content: Content) -> some View {
        content.rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
    }
}

enum ContentEntrance: String, CaseIterable, Identifiable {
    case materialize, rise, zoom, fade, blur, drop
    var id: Self { self }

    var title: String {
        switch self {
        case .materialize: return "Materialize"
        case .rise: return "Rise"
        case .zoom: return "Zoom"
        case .fade: return "Fade"
        case .blur: return "Blur"
        case .drop: return "Drop"
        }
    }

    /// How the content looks just before it appears.
    var blur: CGFloat {
        switch self {
        case .materialize: return 7
        case .blur: return 14
        default: return 0
        }
    }

    var scale: CGFloat {
        switch self {
        case .materialize: return 0.9
        case .rise: return 0.92
        case .zoom: return 0.7
        case .blur: return 0.97
        default: return 1
        }
    }

    var lift: CGFloat {
        switch self {
        case .materialize: return -12
        case .rise: return -6
        case .drop: return -34
        default: return 0
        }
    }
}

enum TabIndicator: String, CaseIterable, Identifiable {
    case glass, pill, underline, dot
    var id: Self { self }

    var title: String {
        switch self {
        case .glass: return "Liquid Glass"
        case .pill: return "Pill"
        case .underline: return "Underline"
        case .dot: return "Dot"
        }
    }
}

enum LyricsStyle: String, CaseIterable, Identifiable {
    case threeLines, singleLine
    var id: Self { self }
    var title: String { self == .threeLines ? "Three Lines" : "Current Line Only" }
}

enum TimerMode: String, CaseIterable, Identifiable {
    case timer, stopwatch, sounds
    var id: Self { self }

    var title: String {
        switch self {
        case .timer: return "Timer"
        case .stopwatch: return "Stopwatch"
        case .sounds: return "Sounds"
        }
    }

    var symbol: String {
        switch self {
        case .timer: return "timer"
        case .stopwatch: return "stopwatch"
        case .sounds: return "waveform"
        }
    }
}

enum SwipeStyle: String, CaseIterable, Identifiable {
    case single, continuous
    var id: Self { self }
    var title: String { self == .single ? "One Tab per Swipe" : "Continuous (Slider)" }
}

/// Modifier key that makes the island ignore the mouse so menu bar items underneath can be used.
enum PassThroughKey: String, CaseIterable, Identifiable {
    case none, command, option, control
    var id: Self { self }

    var title: String {
        switch self {
        case .none: return "Off"
        case .command: return "⌘ Command"
        case .option: return "⌥ Option"
        case .control: return "⌃ Control"
        }
    }

    var isPressed: Bool {
        let flags = NSEvent.modifierFlags
        switch self {
        case .none: return false
        case .command: return flags.contains(.command)
        case .option: return flags.contains(.option)
        case .control: return flags.contains(.control)
        }
    }
}

// MARK: - Camera capture

enum CameraMode: String, CaseIterable, Identifiable {
    case photo, video
    var id: Self { self }
    var title: String { self == .photo ? "Photo" : "Video" }
}

enum PhotoFormat: String, CaseIterable, Identifiable {
    case jpeg, heic
    var id: Self { self }
    var title: String { self == .jpeg ? "JPEG" : "HEIC" }
    var fileExtension: String { self == .jpeg ? "jpg" : "heic" }
}

enum CameraQuality: String, CaseIterable, Identifiable {
    case hd720, hd1080
    var id: Self { self }
    var title: String { self == .hd720 ? "720p (lighter on battery)" : "1080p" }
}

// MARK: - Weather, shortcuts, live activities

enum TemperatureUnit: String, CaseIterable, Identifiable {
    case celsius, fahrenheit
    var id: Self { self }
    var title: String { self == .celsius ? "°C" : "°F" }
    static var localeDefault: TemperatureUnit {
        Locale.current.measurementSystem == .us ? .fahrenheit : .celsius
    }
}

/// Global keyboard shortcut that opens or closes the island.
enum HotKeyChoice: String, CaseIterable, Identifiable {
    case optionSpace, controlOptionSpace, commandShiftSpace, controlOptionN, off
    var id: Self { self }

    var title: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .controlOptionSpace: return "⌃⌥ Space"
        case .commandShiftSpace: return "⇧⌘ Space"
        case .controlOptionN: return "⌃⌥ N"
        case .off: return "Off"
        }
    }

    /// (virtual key code, Carbon modifier mask)
    var combo: (key: UInt32, modifiers: UInt32)? {
        let option: UInt32 = 0x0800, control: UInt32 = 0x1000, command: UInt32 = 0x0100, shift: UInt32 = 0x0200
        switch self {
        case .optionSpace: return (49, option)
        case .controlOptionSpace: return (49, control | option)
        case .commandShiftSpace: return (49, command | shift)
        case .controlOptionN: return (45, control | option)
        case .off: return nil
        }
    }
}

enum SportsLeague: String, CaseIterable, Identifiable {
    case epl, laliga, seriea, bundesliga, ucl, mls, nba, wnba, nfl, ncaaf, mlb, nhl
    var id: Self { self }

    var title: String {
        switch self {
        case .epl: return "Premier League"
        case .laliga: return "La Liga"
        case .seriea: return "Serie A"
        case .bundesliga: return "Bundesliga"
        case .ucl: return "Champions League"
        case .mls: return "MLS"
        case .nba: return "NBA"
        case .wnba: return "WNBA"
        case .nfl: return "NFL"
        case .ncaaf: return "College Football"
        case .mlb: return "MLB"
        case .nhl: return "NHL"
        }
    }

    /// ESPN scoreboard path.
    var path: String {
        switch self {
        case .epl: return "soccer/eng.1"
        case .laliga: return "soccer/esp.1"
        case .seriea: return "soccer/ita.1"
        case .bundesliga: return "soccer/ger.1"
        case .ucl: return "soccer/uefa.champions"
        case .mls: return "soccer/usa.1"
        case .nba: return "basketball/nba"
        case .wnba: return "basketball/wnba"
        case .nfl: return "football/nfl"
        case .ncaaf: return "football/college-football"
        case .mlb: return "baseball/mlb"
        case .nhl: return "hockey/nhl"
        }
    }
}

/// Page change with depth: slight blur, scale and sideways drift.
struct DepthModifier: ViewModifier {
    let amount: CGFloat
    let dx: CGFloat

    func body(content: Content) -> some View {
        // No blur here: blurring whole pages is costly when you flick through tabs quickly.
        content
            .scaleEffect(1 - 0.04 * amount)
            .offset(x: dx * amount)
            .opacity(1 - Double(amount))
    }
}

/// How much of the lock screen the player takes.
enum LockPlayerSize: String, CaseIterable, Identifiable {
    case compact, large, full
    var id: Self { self }
    var title: String {
        switch self {
        case .compact: return "Compact"
        case .large: return "Player"
        case .full: return "Full Size"
        }
    }
}

/// What's behind the player on the lock screen while something plays.
enum LockBackground: String, CaseIterable, Identifiable {
    case wallpaper, artwork, vinyl
    var id: Self { self }
    var title: String {
        switch self {
        case .wallpaper: return "Wallpaper"
        case .artwork: return "Album Art"
        case .vinyl: return "Vinyl"
        }
    }
}

/// The record's surroundings, wherever Vinyl is shown.
enum RecordScene: String, CaseIterable, Identifiable {
    case day, night, rain, turntable
    var id: Self { self }
    var title: String { [.turntable: "From Above", .day: "Morning Room", .night: "Evening Room", .rain: "Rainy Window"][self] ?? "" }
    /// The name of its pictures.
    var file: String { self == .turntable ? "over" : rawValue }
    var isDark: Bool { self != .day }
}

enum SceneFraming: String, CaseIterable, Identifiable {
    case wide, mid, close
    var id: Self { self }
    var title: String { rawValue.capitalized }
    var zoom: CGFloat { self == .wide ? 1 : (self == .mid ? 1.32 : 1.8) }
}

enum SceneLyrics: String, CaseIterable, Identifiable {
    case off, wall, sleeve, subtitles
    var id: Self { self }
    var title: String { [.off: "Off", .wall: "On the Wall", .sleeve: "On the Sleeve", .subtitles: "Subtitles"][self] ?? "" }
}
