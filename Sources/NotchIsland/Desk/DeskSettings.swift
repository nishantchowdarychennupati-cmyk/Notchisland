import AppKit
import SwiftUI

/// A subject the desk display can show. Most have several looks.
enum DeskFace: String, Codable, CaseIterable, Identifiable {
    case clock, analog, world, music, boardA, boardB, boardC, calendar, weather, photos, timers, streak, note, buddy, jobs
    var id: Self { self }

    var title: String {
        switch self {
        case .clock: return "Clock"
        case .analog: return "Analog Clock"
        case .world: return "World Clocks"
        case .music: return "Now Playing"
        case .boardA: return "Widgets 1"
        case .boardB: return "Widgets 2"
        case .boardC: return "Widgets 3"
        case .calendar: return "Calendar"
        case .weather: return "Weather"
        case .photos: return "Photos"
        case .timers: return "Timers"
        case .streak: return "Break Streak"
        case .note: return "Note"
        case .buddy: return "Desk Friend"
        case .jobs: return "Jobs"
        }
    }

    var looks: [DeskLook] { DeskLook.allCases.filter { $0.face == self } }
    var board: Int? { [.boardA: 0, .boardB: 1, .boardC: 2][self] }
}

/// One way of drawing a face: a page of the display.
enum DeskLook: String, Codable, CaseIterable, Identifiable {
    case flip, digital, glass, editorial, dots, words, solar, stacked, bedside, bubbles
    case classic, station, numerals, edge
    case cities, map, overlap
    case captions, spotlight, stardust, vinyl, disc, cover
    case boardA, boardB, boardC
    case agenda, brief, upNext, bigDate
    case forecast, sky
    case slideshow, depth
    case timer, pomodoro
    case streak, note, buddy
    case jobList, signal
    var id: Self { self }

    var title: String {
        switch self {
        case .flip: return "Flip Clock"
        case .digital: return "Digital"
        case .glass: return "Glass"
        case .editorial: return "Editorial"
        case .dots: return "Dot Matrix"
        case .words: return "In Words"
        case .solar: return "Sun & Moon"
        case .stacked: return "Stacked"
        case .bedside: return "Bedside"
        case .bubbles: return "Bubbles"
        case .classic: return "Classic"
        case .station: return "Station"
        case .numerals: return "Numerals"
        case .edge: return "Edge to Edge"
        case .cities: return "Cities"
        case .map: return "World Map"
        case .overlap: return "Working Hours"
        case .captions: return "Captions"
        case .spotlight: return "Spotlight"
        case .stardust: return "Stardust"
        case .vinyl: return "Vinyl"
        case .disc: return "Compact Disc"
        case .cover: return "Album Cover"
        case .boardA: return "Widgets 1"
        case .boardB: return "Widgets 2"
        case .boardC: return "Widgets 3"
        case .agenda: return "Agenda"
        case .brief: return "Daily Brief"
        case .upNext: return "Up Next"
        case .bigDate: return "Big Date"
        case .forecast: return "Forecast"
        case .sky: return "Living Sky"
        case .slideshow: return "Photos"
        case .depth: return "Photo Depth"
        case .timer: return "Timer"
        case .pomodoro: return "Pomodoro"
        case .streak: return "Break Streak"
        case .note: return "Note"
        case .buddy: return "Desk Friend"
        case .jobList: return "Job List"
        case .signal: return "Signal Clock"
        }
    }

    var face: DeskFace {
        switch self {
        case .flip, .digital, .glass, .editorial, .dots, .words, .solar, .stacked, .bedside, .bubbles: return .clock
        case .classic, .station, .numerals, .edge: return .analog
        case .cities, .map, .overlap: return .world
        case .captions, .spotlight, .stardust, .vinyl, .disc, .cover: return .music
        case .boardA: return .boardA
        case .boardB: return .boardB
        case .boardC: return .boardC
        case .agenda, .brief, .upNext, .bigDate: return .calendar
        case .forecast, .sky: return .weather
        case .slideshow, .depth: return .photos
        case .timer, .pomodoro: return .timers
        case .streak: return .streak
        case .note: return .note
        case .buddy: return .buddy
        case .jobList, .signal: return .jobs
        }
    }
}

struct DeskPalette: Identifiable, Equatable {
    let id: String, title: String
    let back: Color, text: Color, accent: Color
    init(_ id: String, _ title: String, _ back: String, _ text: String, _ accent: String) {
        self.id = id
        self.title = title
        self.back = Color(hex: back) ?? .black
        self.text = Color(hex: text) ?? .white
        self.accent = Color(hex: accent) ?? .orange
    }

    static let all = [
        DeskPalette("midnight", "Midnight", "#0B0D14", "#F4F5F8", "#FF9F0A"), DeskPalette("ink", "Pure Black", "#000000", "#FFFFFF", "#FF9F0A"),
        DeskPalette("paper", "Paper", "#F4EFE4", "#24211C", "#C4472B"), DeskPalette("matcha", "Matcha", "#E3EAD5", "#26331F", "#4F7A32"),
        DeskPalette("dusk", "Dusk", "#1E1630", "#F3E9FF", "#FF8FA3"), DeskPalette("ocean", "Ocean", "#071D2B", "#E3F6FF", "#38C6E8"),
        DeskPalette("forest", "Forest", "#0E1D16", "#E8F5EC", "#6FD08C"), DeskPalette("rose", "Rose", "#F8E4E4", "#3A1F26", "#D2496B"),
        DeskPalette("slate", "Slate", "#20262E", "#EDF1F5", "#7FB2FF"), DeskPalette("fjord", "Fjord", "#2B3340", "#E6ECF4", "#8FC7C1"),
        DeskPalette("sand", "Sand", "#E9DCC5", "#3A2E1E", "#B4682A"), DeskPalette("cherry", "Cherry", "#23070D", "#FFE9EC", "#FF4D5E"),
        DeskPalette("lavender", "Lavender", "#E8E4F6", "#2A2440", "#7253D6"), DeskPalette("terminal", "Terminal", "#04100A", "#9CFFB8", "#38F07A"),
        DeskPalette("city", "City Lights", "#14152A", "#D6DBFF", "#FF7AC6"), DeskPalette("mono", "Graphite", "#161616", "#EDEDED", "#BDBDBD")
    ]
}

enum DeskFont: String, Codable, CaseIterable, Identifiable {
    case rounded, plain, compressed, serif, mono, geometric, segments
    var id: Self { self }
    var title: String {
        switch self {
        case .rounded: return "Rounded"
        case .plain: return "San Francisco"
        case .compressed: return "Compressed"
        case .serif: return "New York"
        case .mono: return "Mono"
        case .geometric: return "Geometric"
        case .segments: return "LCD"
        }
    }

    func font(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        switch self {
        case .rounded: return .system(size: size, weight: weight, design: .rounded)
        case .plain: return .system(size: size, weight: weight)
        case .compressed: return .system(size: size, weight: weight).width(.compressed)
        case .serif: return .system(size: size, weight: weight, design: .serif)
        case .mono, .segments: return .system(size: size, weight: weight, design: .monospaced)
        case .geometric: return .custom("Avenir Next", size: size).weight(weight)
        }
    }
}

enum DeskBackdrop: String, Codable, CaseIterable, Identifiable {
    case none, aurora, rain, lights, mesh, grain, photo, video
    var id: Self { self }
    var title: String {
        switch self {
        case .none: return "Plain"
        case .aurora: return "Aurora"
        case .rain: return "Rain on Glass"
        case .lights: return "Soft Lights"
        case .mesh: return "Flowing Colour"
        case .grain: return "Paper Grain"
        case .photo: return "Photo"
        case .video: return "Video"
        }
    }
}

enum WidgetGlass: String, Codable, CaseIterable, Identifiable {
    case liquid, semi, dark, frosted, clear, tinted, black, bare
    var id: Self { self }
    var title: String {
        switch self {
        case .liquid: return "Liquid"
        case .semi: return "Half Dark"
        case .dark: return "Dark Liquid"
        case .frosted: return "Frosted"
        case .clear: return "Clear"
        case .tinted: return "Tinted"
        case .black: return "Black"
        case .bare: return "No Card"
        }
    }
}

enum NightChoice: String, Codable, CaseIterable, Identifiable {
    case off, sun, hours, always
    var id: Self { self }
    var title: String {
        switch self {
        case .off: return "Off"
        case .sun: return "Sunset to Sunrise"
        case .hours: return "Between Set Times"
        case .always: return "Always"
        }
    }
}

/// Everything about the desk display, the breaks and the jobs, in one value that can be saved and shared.
struct DeskSettings: Codable, Equatable {
    struct Face: Codable, Equatable, Identifiable {
        var face: DeskFace
        var on: Bool
        var look: DeskLook
        /// Other looks of the same face with a page of their own beside it.
        var stars: [DeskLook] = []
        var id: DeskFace { face }
    }

    var faces: [Face] = DeskFace.allCases.map { face in
        Face(face: face, on: [.clock, .analog, .music, .boardA, .boardB, .weather, .jobs].contains(face), look: face == .music ? .vinyl : face.looks[0])
    }
    var palette = "midnight"
    var accentHex = ""
    var font = DeskFont.rounded
    var scale = 1.0
    var backdrop = DeskBackdrop.none
    var backdropPath = ""
    var backdropBlur = 0.0
    var backdropDim = 0.35
    var seconds = true
    /// 0 as in System Settings, 12 or 24.
    var hours = 0
    var flipTick = false
    var buddyCorner = 0
    var note = "Back at 3"
    var noteStatus = "Free to talk"
    var noteColor = 0
    var photoFolder = ""
    var photoSeconds = 30
    var countdownTitle = "Holiday"
    var countdownDate = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
    var sinceTitle = "New start"
    var sinceDate = Date()
    var hideEventNames = false
    var lyricsShift = 0.0

    var night = NightChoice.sun
    var nightFrom = 22 * 60
    var nightUntil = 7 * 60
    var shiftPicture = true
    var offAfterHours = 0

    // Showing
    var idleStart = false
    var idleMinutes = 5
    var onBattery = false
    var lidStart = false
    var lidAngle = 130.0
    var hotKey = true
    var display = 0
    var stays = false
    var lockAfter = 5
    var lockWhile = 0

    // Jobs
    var watchCommands = true
    var commandSeconds = 30
    var watchXcode = true
    var watchRenders = true
    var watchBackups = true
    var watchCharging = true
    var watchDownloads = true
    /// Fills the screen with colour, or only its edges.
    var fullColor = true
    var chimeDone = true
    var chimeNeeds = true
    var chimeFailed = true
    var chimeVolume = 0.6

    // Breaks
    var breaks = false
    var eyeMinutes = 20
    var eyeSeconds = 20
    var stretch = true
    var stretchMinutes = 60
    var stretchLength = 5
    var strict = false
    var smartPause = true
    var officeHours = false
    var officeDays: [Int] = [2, 3, 4, 5, 6]
    var officeFrom = 9 * 60
    var officeUntil = 18 * 60
    var breakMessage = ""
    var eyeExercise = false
    var buddyInBreak = true
    var bowl = true
    var posture = false
    var uprightY = 0.0
    var uprightSize = 0.0

    var boards: [DeskBoard] = DeskBoard.fresh

    /// What a picture of a look depends on: everything but which faces are on, and their order.
    var drawing: DeskSettings {
        var all = self
        all.faces = []
        return all
    }

    /// The pages of the display, in order.
    var pages: [DeskLook] {
        let list = faces.filter(\.on).flatMap { face in [face.look] + face.stars.filter { $0 != face.look } }
        return list.isEmpty ? [.flip] : list
    }
}

/// The settings, kept in step with the disk.
final class DeskStore: ObservableObject {
    static let shared = DeskStore()
    @Published var s: DeskSettings { didSet { if s != oldValue { save() } } }
    private static let key = "deskSettings"
    private var pending: DispatchWorkItem?

    private init() {
        s = Self.read(UserDefaults.standard.data(forKey: Self.key)) ?? DeskSettings()
        // The simpler reminder of earlier versions becomes the first setting of the new breaks.
        if UserDefaults.standard.data(forKey: Self.key) == nil {
            let d = UserDefaults.standard
            s.breaks = d.bool(forKey: "breakReminders")
            if let minutes = d.object(forKey: "breakMinutes") as? Int { s.eyeMinutes = min(max(minutes, 10), 60) }
            s.idleStart = d.bool(forKey: "standbyEnabled")
            if let minutes = d.object(forKey: "standbyMinutes") as? Int { s.idleMinutes = min(max(minutes, 1), 30) }
            if let only = d.object(forKey: "standbyOnlyCharging") as? Bool { s.onBattery = !only }
        }
    }

    /// A copy that stays as it is, for a picture that isn't drawn anew with every step of a slider. (It's never saved.)
    init(asOf settings: DeskSettings) { s = settings }

    private func save() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let data = try? JSONEncoder().encode(self.s) else { return }
            UserDefaults.standard.set(data, forKey: Self.key)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    func saveNow() {
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// Settings saved by another version may lack some keys (or have ones that are gone): those keep their defaults.
    static func read(_ data: Data?, over base: DeskSettings = DeskSettings()) -> DeskSettings? {
        guard let data, let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let start = try? JSONEncoder().encode(base), var all = (try? JSONSerialization.jsonObject(with: start)) as? [String: Any] else { return nil }
        func decode(_ all: [String: Any]) -> DeskSettings? {
            (try? JSONSerialization.data(withJSONObject: all)).flatMap { try? JSONDecoder().decode(DeskSettings.self, from: $0) }
        }
        for (key, value) in saved where all[key] != nil {
            let before = all[key]
            all[key] = value
            if decode(all) == nil { all[key] = before }
        }
        guard var result = decode(all) else { return nil }
        for face in DeskFace.allCases where !result.faces.contains(where: { $0.face == face }) {
            result.faces.append(DeskSettings.Face(face: face, on: false, look: face.looks[0]))
        }
        while result.boards.count < 3 { result.boards.append(DeskBoard.fresh[result.boards.count]) }
        return result
    }

    // MARK: Theme packs

    /// What a theme pack never carries: things about you and this Mac.
    private static let personal = ["note", "noteStatus", "photoFolder", "backdropPath", "countdownTitle", "countdownDate", "sinceTitle", "sinceDate", "idleStart",
                                   "idleMinutes", "onBattery", "lidStart", "lidAngle", "hotKey", "display", "stays", "lockAfter", "lockWhile", "watchCommands",
                                   "commandSeconds", "watchXcode", "watchRenders", "watchBackups", "watchCharging", "watchDownloads", "breaks", "eyeMinutes",
                                   "eyeSeconds", "stretch", "stretchMinutes", "stretchLength", "strict", "smartPause", "officeHours", "officeDays", "officeFrom",
                                   "officeUntil", "breakMessage", "posture", "uprightY", "uprightSize", "hideEventNames"]

    func themePack() -> Data? {
        guard let data = try? JSONEncoder().encode(s), var all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        for key in Self.personal { all[key] = nil }
        if s.backdrop == .photo || s.backdrop == .video { all["backdrop"] = DeskBackdrop.none.rawValue }
        all["notchislandTheme"] = 1
        return try? JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys])
    }

    func apply(themePack data: Data) -> Bool {
        guard var all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], all["notchislandTheme"] != nil else { return false }
        for key in Self.personal { all[key] = nil }
        guard let clean = try? JSONSerialization.data(withJSONObject: all), let new = Self.read(clean, over: s) else { return false }
        s = new
        return true
    }

    var paletteColors: DeskPalette { DeskPalette.all.first { $0.id == s.palette } ?? DeskPalette.all[0] }
}

/// Sunrise, sunset and the moon, worked out on this Mac.
enum SkyMath {
    static func sun(on date: Date, latitude: Double, longitude: Double, zone: TimeZone = .current) -> (rise: Date, set: Date)? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let noon = calendar.startOfDay(for: date).addingTimeInterval(43200)
        let rad = Double.pi / 180
        let n = (noon.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545.0 + 0.0008).rounded()
        let j = n - longitude / 360
        let m = (357.5291 + 0.98560028 * j).truncatingRemainder(dividingBy: 360)
        let c = 1.9148 * sin(m * rad) + 0.02 * sin(2 * m * rad) + 0.0003 * sin(3 * m * rad)
        let l = (m + c + 180 + 102.9372).truncatingRemainder(dividingBy: 360)
        let transit = 2451545.0 + j + 0.0053 * sin(m * rad) - 0.0069 * sin(2 * l * rad)
        let declination = asin(sin(l * rad) * sin(23.44 * rad))
        let cosine = (sin(-0.833 * rad) - sin(latitude * rad) * sin(declination)) / (cos(latitude * rad) * cos(declination))
        guard abs(cosine) <= 1 else { return nil }
        let half = acos(cosine) / rad / 360
        func day(_ julian: Double) -> Date { Date(timeIntervalSince1970: (julian - 2440587.5) * 86400) }
        return (day(transit - half), day(transit + half))
    }

    /// 0 new, 0.5 full, back to 1 new.
    static func moon(at date: Date) -> Double {
        let days = date.timeIntervalSince1970 / 86400 - 10962.7597
        let phase = (days / 29.530588853).truncatingRemainder(dividingBy: 1)
        return phase < 0 ? phase + 1 : phase
    }

    static func moonName(_ phase: Double) -> String {
        switch phase {
        case ..<0.03, 0.97...: return "New Moon"
        case ..<0.22: return "Waxing Crescent"
        case ..<0.28: return "First Quarter"
        case ..<0.47: return "Waxing Gibbous"
        case ..<0.53: return "Full Moon"
        case ..<0.72: return "Waning Gibbous"
        case ..<0.78: return "Last Quarter"
        default: return "Waning Crescent"
        }
    }

    /// Where the sun is straight overhead.
    static func subsolar(at date: Date) -> (latitude: Double, longitude: Double) {
        let days = date.timeIntervalSince1970 / 86400 - 10957.5, rad = Double.pi / 180
        let g = (357.529 + 0.98560028 * days) * rad, q = 280.459 + 0.98564736 * days
        let l = (q + 1.915 * sin(g) + 0.02 * sin(2 * g)) * rad, e = 23.439 * rad
        let declination = asin(sin(e) * sin(l)) / rad
        var right = atan2(cos(e) * sin(l), cos(l)) / rad
        let sidereal = (280.46061837 + 360.98564736629 * days).truncatingRemainder(dividingBy: 360)
        right = (right - sidereal).truncatingRemainder(dividingBy: 360)
        if right < -180 { right += 360 } else if right > 180 { right -= 360 }
        return (declination, right)
    }
}

/// The colours and type a face is drawn with. At night everything is dim red on black.
struct DeskStyle {
    let back: Color, text: Color, accent: Color
    let font: DeskFont
    let scale: CGFloat
    let night: Bool
    let seconds: Bool
    let hours: Int
    var dim: Color { text.opacity(0.55) }
    var faint: Color { text.opacity(0.14) }

    static func current(_ store: DeskStore, night: Bool) -> DeskStyle {
        let p = store.paletteColors, s = store.s
        let red = Color(red: 0.72, green: 0.07, blue: 0.05)
        return DeskStyle(back: night ? .black : p.back, text: night ? red : p.text, accent: night ? red : (Color(hex: s.accentHex) ?? p.accent),
                         font: s.font, scale: s.scale, night: night, seconds: s.seconds, hours: s.hours)
    }

    func big(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { font.font(size * scale, weight) }

    var uses24: Bool {
        if hours != 0 { return hours == 24 }
        return !(DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")
    }

    func hour(_ date: Date, zone: TimeZone = .current) -> Int {
        var calendar = Calendar.current
        calendar.timeZone = zone
        let h = calendar.component(.hour, from: date)
        return uses24 ? h : (h % 12 == 0 ? 12 : h % 12)
    }

    func hourText(_ date: Date, zone: TimeZone = .current) -> String { uses24 ? String(format: "%02d", hour(date, zone: zone)) : "\(hour(date, zone: zone))" }

    func minuteText(_ date: Date, zone: TimeZone = .current) -> String {
        var calendar = Calendar.current
        calendar.timeZone = zone
        return String(format: "%02d", calendar.component(.minute, from: date))
    }

    func time(_ date: Date, zone: TimeZone = .current) -> String { hourText(date, zone: zone) + ":" + minuteText(date, zone: zone) }

    /// A short time with AM or PM where that's used.
    func clock(_ date: Date) -> String {
        uses24 ? time(date) : time(date) + (Calendar.current.component(.hour, from: date) < 12 ? " AM" : " PM")
    }
}
