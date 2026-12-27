import SwiftUI

enum WidgetSize: String, Codable, CaseIterable, Identifiable {
    case small, medium, large
    var id: Self { self }
    var title: String { rawValue.capitalized }
    /// Columns and rows it covers on a board of 12 by 6.
    var cells: (w: Int, h: Int) { self == .small ? (2, 2) : (self == .medium ? (4, 2) : (4, 4)) }
}

enum DeskWidgetGroup: String, CaseIterable, Identifiable {
    case time = "Time", day = "Your Day", weather = "Weather", music = "Music & Photos", work = "Jobs & Breaks", mac = "Your Mac", desk = "Your Desk"
    var id: Self { self }
}

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    case clock, analog, worldClocks, cityDials, words, dotClock, timers, countdown, dayProgress, yearProgress, sun, moon
    case calendar, date, upNext, agenda, weekAhead, monthDots, brief, reminders
    case weather, temperature, hourly, nextDays, wind
    case nowPlaying, albumArt, miniPlayer, record, photos
    case jobs, jobCounts, breakStreak, nextBreak, screenTime, breakHistory
    case system, cpu, memory, disk, network, battery, batteries, uptime
    case note, status, daysSince, quote, wordOfDay, buddy
    var id: Self { self }

    var group: DeskWidgetGroup {
        switch self {
        case .clock, .analog, .worldClocks, .cityDials, .words, .dotClock, .timers, .countdown, .dayProgress, .yearProgress, .sun, .moon: return .time
        case .calendar, .date, .upNext, .agenda, .weekAhead, .monthDots, .brief, .reminders: return .day
        case .weather, .temperature, .hourly, .nextDays, .wind: return .weather
        case .nowPlaying, .albumArt, .miniPlayer, .record, .photos: return .music
        case .jobs, .jobCounts, .breakStreak, .nextBreak, .screenTime, .breakHistory: return .work
        case .system, .cpu, .memory, .disk, .network, .battery, .batteries, .uptime: return .mac
        case .note, .status, .daysSince, .quote, .wordOfDay, .buddy: return .desk
        }
    }

    var info: (title: String, symbol: String, text: String) {
        switch self {
        case .clock: return ("Clock", "clock.fill", "The time as large as it fits, with the date")
        case .analog: return ("Analog Clock", "clock", "A dial with the date on it")
        case .worldClocks: return ("World Clocks", "globe", "Your cities, and whether it’s day there")
        case .cityDials: return ("City Dials", "circle.grid.2x1", "A small dial for each city")
        case .words: return ("In Words", "textformat", "The time, written out")
        case .dotClock: return ("Dot Clock", "circle.grid.3x3.fill", "The time in lit dots")
        case .timers: return ("Timer", "timer", "What’s left of your timer or focus round")
        case .countdown: return ("Countdown", "calendar.badge.clock", "Days to a date you choose")
        case .dayProgress: return ("Day Progress", "chart.bar.fill", "How much of today, the week, month and year has gone")
        case .yearProgress: return ("Year Progress", "circle.grid.3x3", "A dot for every day of the year")
        case .sun: return ("Sunrise & Sunset", "sunset.fill", "The sun on its way across the day")
        case .moon: return ("Moon", "moonphase.waxing.gibbous", "Tonight’s moon and the next full one")
        case .calendar: return ("Calendar", "calendar", "Today, what’s next, and the month")
        case .date: return ("Date", "calendar.day.timeline.left", "The day and date, large")
        case .upNext: return ("Up Next", "arrow.right.circle.fill", "Counts down to your next event")
        case .agenda: return ("Agenda", "list.bullet", "Your next events, by day")
        case .weekAhead: return ("Week Ahead", "calendar.day.timeline.right", "Five days side by side")
        case .monthDots: return ("Month", "square.grid.3x3.fill", "The month in dots, busy days bright")
        case .brief: return ("Daily Brief", "sun.horizon.fill", "Greeting, weather and next event")
        case .reminders: return ("Reminders", "checklist", "What’s due, with anything late in red")
        case .weather: return ("Weather", "cloud.sun.fill", "Now and the next hours")
        case .temperature: return ("Temperature", "thermometer.medium", "Just the temperature, large")
        case .hourly: return ("Hourly", "chart.xyaxis.line", "The next hours as a curve")
        case .nextDays: return ("Next Days", "calendar.badge.plus", "The week, each day’s low to high")
        case .wind: return ("Wind", "wind", "Speed and direction over the coming hours")
        case .nowPlaying: return ("Now Playing", "music.note", "Cover, song and controls")
        case .albumArt: return ("Album Art", "photo.fill", "The cover, edge to edge")
        case .miniPlayer: return ("Mini Player", "playpause.fill", "The title and three buttons")
        case .record: return ("Record", "opticaldisc.fill", "The cover on a turning record")
        case .photos: return ("Photos", "photo.on.rectangle", "A slideshow from a folder")
        case .jobs: return ("Jobs", "hammer.fill", "Builds and agents, amber when one needs you")
        case .jobCounts: return ("Job Counts", "number", "Running, waiting, done and failed")
        case .breakStreak: return ("Break Streak", "flame.fill", "Today’s balance and your streak")
        case .nextBreak: return ("Next Break", "eye.fill", "Time until your next eye break")
        case .screenTime: return ("Screen Time", "hourglass", "Today beside the rest of the week")
        case .breakHistory: return ("Break History", "square.grid.4x3.fill", "Weeks of screen time, darker on long days")
        case .system: return ("System", "cpu", "Processor, memory, disk and network")
        case .cpu: return ("Processor", "cpu.fill", "Load over the last minutes")
        case .memory: return ("Memory", "memorychip.fill", "How much is in use")
        case .disk: return ("Disk", "internaldrive.fill", "Space left on your Mac")
        case .network: return ("Network", "arrow.up.arrow.down", "Download and upload, live")
        case .battery: return ("Battery", "battery.75", "Level and time remaining")
        case .batteries: return ("Batteries", "airpods", "Your Mac and everything connected to it")
        case .uptime: return ("Uptime", "power", "Since your Mac last restarted")
        case .note: return ("Note", "note.text", "A message as large as it fits")
        case .status: return ("Status", "person.crop.circle.badge.checkmark", "A sign for people walking past")
        case .daysSince: return ("Days Since", "flag.fill", "Counts up from a date you choose")
        case .quote: return ("Quote", "quote.opening", "A new one every day")
        case .wordOfDay: return ("Word of the Day", "character.book.closed.fill", "A new word every day")
        case .buddy: return ("Desk Friend", "cat.fill", "Keeps you company, works when your builds do")
        }
    }
}

struct DeskWidget: Codable, Equatable, Identifiable {
    var id = UUID()
    var kind: WidgetKind
    var size: WidgetSize
    var x: Int
    var y: Int
    /// Its own glass and tint, or the board's.
    var glass: WidgetGlass?
    var tint: String?
}

/// Twelve columns by six rows of widgets.
struct DeskBoard: Codable, Equatable {
    static let columns = 12, rows = 6
    var widgets: [DeskWidget] = []
    var glass = WidgetGlass.liquid
    /// "none", "palette", "cover" or a colour.
    var tint = "none"

    init(_ list: [(WidgetKind, WidgetSize, Int, Int)] = []) { widgets = list.map { DeskWidget(kind: $0.0, size: $0.1, x: $0.2, y: $0.3) } }

    static let fresh = [
        DeskBoard([(.analog, .large, 0, 0), (.worldClocks, .medium, 4, 0), (.breakStreak, .large, 8, 0), (.timers, .small, 4, 2), (.buddy, .small, 6, 2),
                   (.jobs, .medium, 0, 4), (.clock, .medium, 4, 4), (.system, .medium, 8, 4)]),
        DeskBoard([(.calendar, .large, 0, 0), (.weather, .large, 4, 0), (.reminders, .medium, 8, 0), (.countdown, .small, 8, 2), (.moon, .small, 10, 2),
                   (.note, .medium, 0, 4), (.hourly, .medium, 4, 4), (.sun, .medium, 8, 4)]),
        DeskBoard([(.nowPlaying, .large, 0, 0), (.photos, .large, 4, 0), (.batteries, .medium, 8, 0), (.date, .small, 8, 2), (.temperature, .small, 10, 2),
                   (.record, .small, 0, 4), (.uptime, .small, 2, 4), (.wordOfDay, .medium, 4, 4), (.quote, .medium, 8, 4)])
    ]

    private func covers(_ widget: DeskWidget, _ x: Int, _ y: Int, _ size: WidgetSize) -> Bool {
        let a = widget.size.cells, b = size.cells
        return widget.x < x + b.w && x < widget.x + a.w && widget.y < y + b.h && y < widget.y + a.h
    }

    func fits(_ size: WidgetSize, x: Int, y: Int, except id: UUID? = nil) -> Bool {
        let c = size.cells
        guard x >= 0, y >= 0, x + c.w <= Self.columns, y + c.h <= Self.rows else { return false }
        return !widgets.contains { $0.id != id && covers($0, x, y, size) }
    }

    /// The free place nearest to a wish, or the first one.
    func place(for size: WidgetSize, near wish: (x: Int, y: Int)? = nil, except id: UUID? = nil) -> (x: Int, y: Int)? {
        var best: (x: Int, y: Int)?, distance = Int.max
        for y in 0..<Self.rows {
            for x in 0..<Self.columns where fits(size, x: x, y: y, except: id) {
                let d = wish.map { ($0.x - x) * ($0.x - x) + ($0.y - y) * ($0.y - y) } ?? (y * Self.columns + x)
                if d < distance { best = (x, y); distance = d }
            }
        }
        return best
    }

    /// Adds a widget. On a full board the largest ones are made smaller until there's room; returns what changed,
    /// or nil if it can't be done.
    mutating func add(_ kind: WidgetKind, _ size: WidgetSize, near wish: (x: Int, y: Int)? = nil) -> [WidgetKind]? {
        var trial = self, shrunk: [WidgetKind] = []
        while true {
            if let spot = trial.place(for: size, near: wish) {
                trial.widgets.append(DeskWidget(kind: kind, size: size, x: spot.x, y: spot.y))
                self = trial
                return shrunk
            }
            guard let index = trial.widgets.indices.filter({ trial.widgets[$0].size != .small })
                .max(by: { trial.widgets[$0].size.cells.w * trial.widgets[$0].size.cells.h < trial.widgets[$1].size.cells.w * trial.widgets[$1].size.cells.h }) else { return nil }
            trial.widgets[index].size = trial.widgets[index].size == .large ? .medium : .small
            shrunk.append(trial.widgets[index].kind)
        }
    }

    /// Moves a widget, or swaps it with the one that's there if both then fit.
    @discardableResult mutating func move(_ id: UUID, to x: Int, _ y: Int) -> Bool {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return false }
        let widget = widgets[index], c = widget.size.cells
        let x = min(max(x, 0), Self.columns - c.w), y = min(max(y, 0), Self.rows - c.h)
        if fits(widget.size, x: x, y: y, except: id) {
            widgets[index].x = x
            widgets[index].y = y
            return true
        }
        let there = widgets.indices.filter { $0 != index && covers(widgets[$0], x, y, widget.size) }
        if there.count == 1 {
            var trial = self
            let other = there[0]
            (trial.widgets[index].x, trial.widgets[index].y, trial.widgets[other].x, trial.widgets[other].y) = (widgets[other].x, widgets[other].y, widget.x, widget.y)
            let a = trial.widgets[index], b = trial.widgets[other]
            if trial.fits(a.size, x: a.x, y: a.y, except: a.id), trial.fits(b.size, x: b.x, y: b.y, except: b.id) {
                self = trial
                return true
            }
        }
        if let near = place(for: widget.size, near: (x, y), except: id) {
            widgets[index].x = near.x
            widgets[index].y = near.y
            return true
        }
        return false
    }

    mutating func resize(_ id: UUID, to size: WidgetSize) -> Bool {
        guard let index = widgets.firstIndex(where: { $0.id == id }), let spot = place(for: size, near: (widgets[index].x, widgets[index].y), except: id) else { return false }
        widgets[index].size = size
        widgets[index].x = spot.x
        widgets[index].y = spot.y
        return true
    }
}
