import SwiftUI

/// The material of a card.
struct WidgetCard: View {
    let glass: WidgetGlass
    let tint: Color?
    let night: Bool
    let radius: CGFloat
    var line: Color = .white

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if night && glass != .bare {
                shape.fill(.black)
                shape.strokeBorder(line.opacity(0.25), lineWidth: 1)
            } else {
                switch glass {
                case .bare: Color.clear
                case .black: shape.fill(Color(white: 0.035))
                case .clear: Color.clear.liquidGlass(in: shape, clear: true)
                case .liquid: Color.clear.liquidGlass(in: shape, clear: true); shape.fill(.white.opacity(0.07)); shape.fill(.black.opacity(0.18)); if let tint { shape.fill(tint.opacity(0.16)) }
                case .semi: Color.clear.liquidGlass(in: shape, clear: true); shape.fill(LinearGradient(colors: [.black.opacity(0.62), .black.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                case .dark: Color.clear.liquidGlass(in: shape, clear: true); shape.fill(.black.opacity(0.52))
                case .frosted: shape.fill(.ultraThinMaterial); shape.fill(.black.opacity(0.14)); if let tint { shape.fill(tint.opacity(0.14)) }
                case .tinted: shape.fill((tint ?? .gray).gradient.opacity(0.78)); shape.fill(.black.opacity(0.24))
                }
                if glass != .bare { shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0.05), .white.opacity(0.14)], startPoint: .top, endPoint: .bottom), lineWidth: 0.75) }
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

/// A board of cards filling the display.
struct BoardView: View {
    let c: DeskContext
    let board: DeskBoard
    let now: Date

    static func layout(_ size: CGSize) -> (cell: CGFloat, gap: CGFloat, origin: CGPoint) {
        let gap = min(size.width, size.height) * 0.018, cell = min((size.width * 0.93) / CGFloat(DeskBoard.columns), (size.height * 0.86) / CGFloat(DeskBoard.rows))
        return (cell, gap, CGPoint(x: (size.width - cell * CGFloat(DeskBoard.columns)) / 2, y: (size.height - cell * CGFloat(DeskBoard.rows)) / 2))
    }

    var body: some View {
        let l = Self.layout(c.size)
        ZStack(alignment: .topLeading) {
            ForEach(board.widgets) { widget in
                let cells = widget.size.cells
                WidgetBox(c: c, board: board, widget: widget, now: now, cell: l.cell)
                    .frame(width: CGFloat(cells.w) * l.cell - l.gap, height: CGFloat(cells.h) * l.cell - l.gap)
                    .offset(x: l.origin.x + CGFloat(widget.x) * l.cell + l.gap / 2, y: l.origin.y + CGFloat(widget.y) * l.cell + l.gap / 2)
            }
        }
        .frame(width: c.size.width, height: c.size.height, alignment: .topLeading)
    }
}

struct WidgetBox: View {
    let c: DeskContext
    let board: DeskBoard
    let widget: DeskWidget
    let now: Date
    let cell: CGFloat

    static func color(_ name: String, _ c: DeskContext) -> Color? {
        switch name {
        case "none": return nil
        case "palette": return c.style.accent
        case "cover": return c.model.media.accentColor.map { Color(nsColor: $0) } ?? c.style.accent
        default: return Color(hex: name)
        }
    }

    var body: some View {
        let glass = widget.glass ?? board.glass, tint = Self.color(widget.tint ?? board.tint, c), full = widget.kind == .albumArt || widget.kind == .photos
        ZStack {
            if !full { WidgetCard(glass: glass, tint: tint, night: c.style.night, radius: cell * 0.3, line: c.style.text) }
            WidgetBody(c: c, kind: widget.kind, size: widget.size, now: now, k: cell / 100, ink: ink(glass)).padding(full ? 0 : cell * 0.2)
        }
        .clipShape(RoundedRectangle(cornerRadius: cell * 0.3, style: .continuous))
        .shadow(color: .black.opacity(glass == .bare || c.style.night ? 0 : 0.18), radius: cell * 0.1, y: cell * 0.05)
        .id(widget.id)
    }

    /// On glass the words are white; without a card they take the palette's colour.
    private func ink(_ glass: WidgetGlass) -> Color { c.style.night || glass == .bare ? c.style.text : .white }
}

private struct Shrink: ViewModifier { func body(content: Content) -> some View { content.lineLimit(1).minimumScaleFactor(0.3) } }

private extension Date {
    /// Just the number: "15", or "3" where the clock has twelve hours. (macOS makes that "03".)
    var hourNumber: String {
        let words = formatted(.dateTime.hour(.defaultDigits(amPM: .omitted))), isShort = [.oneToTwelve, .zeroToEleven].contains(Locale.current.hourCycle)
        return isShort && words.count == 2 && words.hasPrefix("0") ? String(words.dropFirst()) : words
    }
}

struct WidgetBody: View {
    let c: DeskContext
    let kind: WidgetKind
    let size: WidgetSize
    let now: Date
    /// A hundredth of a cell.
    let k: CGFloat
    let ink: Color

    private var accent: Color { c.style.accent }
    private var dim: Color { ink.opacity(0.6) }
    private var faint: Color { ink.opacity(0.16) }
    private var big: Bool { size == .large }
    private var wide: Bool { size != .small }
    private var style: DeskStyle { DeskStyle(back: .black, text: ink, accent: accent, font: c.style.font, scale: 1, night: c.style.night, seconds: c.style.seconds, hours: c.style.hours) }
    /// The small print is a little larger: it's read from further away than a phone.
    private func f(_ s: CGFloat, _ w: Font.Weight = .semibold) -> Font { style.font.font((s < 25 ? s * 1.13 : s) * k, w) }
    private func small(_ text: String) -> some View { Text(text).font(f(big ? 20 : 17, .medium)).foregroundStyle(dim).modifier(Shrink()) }
    private func head(_ symbol: String, _ text: String) -> some View { Label(text, systemImage: symbol).font(f(big ? 20 : 16, .bold)).foregroundStyle(accent).modifier(Shrink()) }
    private func value(_ text: String, _ size: CGFloat) -> some View { Text(text).font(f(size, .bold)).monospacedDigit().foregroundStyle(ink).modifier(Shrink()) }
    private func number(_ symbol: String, _ title: String, _ main: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 0) { head(symbol, title); Spacer(minLength: 0); value(main, big ? 110 : 52); small(sub) }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    var body: some View { content.frame(maxWidth: .infinity, maxHeight: .infinity) }

    @ViewBuilder private var content: some View {
        switch kind.group {
        case .time: time
        case .day: DayCards(p: self, calendar: c.model.calendar, weather: c.model.weather)
        case .weather: WeatherCards(p: self, weather: c.model.weather)
        case .music: MusicCards(p: self, media: c.model.media)
        case .work: WorkCards(p: self, jobs: c.model.jobs, breaks: c.model.breaks)
        case .mac: MacCards(p: self, stats: c.model.stats, battery: c.model.battery, watch: c.model.watch, bluetooth: c.model.bluetooth)
        case .desk: desk
        }
    }

    // MARK: Time

    @ViewBuilder private var time: some View {
        let cal = Calendar.current
        switch kind {
        case .clock:
            VStack(spacing: 0) {
                Text(style.time(now)).font(f(big ? 150 : (wide ? 104 : 62), .bold)).monospacedDigit().foregroundStyle(ink).modifier(Shrink())
                small(now.formatted(wide ? .dateTime.weekday(.wide).day().month(.wide) : .dateTime.weekday(.abbreviated).day()))
                if big { small("Week \(cal.component(.weekOfYear, from: now))") }
            }
        case .analog:
            HStack(spacing: 20 * k) {
                Dial(look: big ? .numerals : .classic, now: now, style: style, plate: false).aspectRatio(1, contentMode: .fit)
                if size == .medium { VStack(alignment: .leading) { Text(now.formatted(.dateTime.weekday(.wide))).font(f(26, .bold)).foregroundStyle(accent).modifier(Shrink()); value(now.formatted(.dateTime.day()), 70) } }
            }
        case .worldClocks:
            let list = Array(c.model.prefs.worldClocks.prefix(size == .small ? 2 : (big ? 6 : 4)))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16 * k), count: size == .medium ? 2 : 1), alignment: .leading, spacing: (big ? 18 : 8) * k) {
                ForEach(list, id: \.self) { id in
                    let zone = TimeZone(identifier: id) ?? .current
                    HStack(spacing: 6 * k) {
                        Image(systemName: WorldLook.isDay(zone, now) ? "sun.max.fill" : "moon.fill").font(.system(size: 15 * k)).foregroundStyle(accent)
                        VStack(alignment: .leading, spacing: 0) { Text(WorldLook.city(id)).font(f(big ? 23 : 17)).foregroundStyle(ink).modifier(Shrink()); Text(WorldLook.ahead(zone, now)).font(f(big ? 16 : 12.5, .medium)).foregroundStyle(dim).modifier(Shrink()) }.layoutPriority(1)
                        Spacer(minLength: 0)
                        Text(style.time(now, zone: zone)).font(f(big ? 34 : 19)).monospacedDigit().foregroundStyle(ink).modifier(Shrink())
                    }
                }
            }
        case .cityDials:
            let list = Array(c.model.prefs.worldClocks.prefix(size == .small ? 1 : (big ? 4 : 3)))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: size == .small ? 1 : (big ? 2 : 3)), spacing: 10 * k) {
                ForEach(list, id: \.self) { id in
                    VStack(spacing: 4 * k) { Dial(look: .classic, now: now, style: style, zone: TimeZone(identifier: id) ?? .current).frame(width: (big ? 130 : 96) * k, height: (big ? 130 : 96) * k); small(WorldLook.city(id)) }
                }
            }
        case .words: Text(WordClock.sentence(now).capitalizedFirst).font(f(big ? 70 : (wide ? 42 : 30), .bold)).foregroundStyle(ink).lineLimit(4).minimumScaleFactor(0.4).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .dotClock:
            VStack(spacing: 14 * k) { DotText(text: style.time(now), cell: (big ? 11.5 : (wide ? 11 : 5)) * k, color: accent); if big { small(now.formatted(.dateTime.weekday(.wide).day().month(.wide))) } }
        case .timers: TimerCard(p: self, timer: c.model.timer)
        case .countdown:
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: c.store.s.countdownDate)).day ?? 0, close = c.store.s.countdownDate.timeIntervalSince(now)
            number("calendar.badge.clock", c.store.s.countdownTitle, days > 1 ? "\(days)" : (close > 3600 ? "\(Int(close / 3600))" : "\(max(Int(close / 60), 0))"), days > 1 ? "days to go" : (close > 3600 ? "hours to go" : (close > 0 ? "minutes to go" : "It’s here")))
        case .dayProgress:
            let parts: [(String, Calendar.Component)] = big ? [("Day", .day), ("Week", .weekOfYear), ("Month", .month), ("Year", .year)] : (wide ? [("Day", .day), ("Week", .weekOfYear), ("Year", .year)] : [("Day", .day), ("Year", .year)])
            VStack(alignment: .leading, spacing: (big ? 26 : 9) * k) {
                ForEach(parts, id: \.0) { name, unit in
                    let part = cal.dateInterval(of: unit, for: now).map { now.timeIntervalSince($0.start) / $0.duration } ?? 0
                    VStack(spacing: 4 * k) {
                        HStack { Text(name).font(f(big ? 24 : 18)).foregroundStyle(ink); Spacer(); Text("\(Int(part * 100))%").font(f(big ? 24 : 18)).monospacedDigit().foregroundStyle(dim) }
                        Bar(value: part, color: accent, back: faint).frame(height: (big ? 12 : 8) * k)
                    }
                }
            }
        case .yearProgress:
            let total = cal.range(of: .day, in: .year, for: now)?.count ?? 365, today = cal.ordinality(of: .day, in: .year, for: now) ?? 1
            VStack(spacing: 8 * k) {
                Canvas { context, s in
                    let columns = Int((Double(total) * s.width / s.height).squareRoot().rounded(.up)), rows = (total + columns - 1) / columns, step = min(s.width / CGFloat(columns), s.height / CGFloat(rows))
                    for i in 0..<total { let d = step * 0.62; context.fill(Path(ellipseIn: CGRect(x: CGFloat(i % columns) * step + (step - d) / 2, y: CGFloat(i / columns) * step + (step - d) / 2, width: d, height: d)), with: .color(i + 1 == today ? accent : (i + 1 < today ? ink.opacity(0.85) : faint))) }
                }
                if big { small("\(total - today) days left in \(String(cal.component(.year, from: now)))") }
            }
        case .sun: SunCard(p: self, weather: c.model.weather)
        case .moon:
            let phase = SkyMath.moon(at: now), full = now.addingTimeInterval((phase < 0.5 ? 0.5 - phase : 1.5 - phase) * 29.530588 * 86400)
            let words = VStack(alignment: size == .medium ? .leading : .center, spacing: 2 * k) {
                Text(SkyMath.moonName(phase)).font(f(big ? 30 : 17)).foregroundStyle(ink).modifier(Shrink())
                if size != .small { small("\(Int((1 - cos(phase * 2 * .pi)) * 50))% lit · full \(full.formatted(.dateTime.day().month(.abbreviated)))") }
            }
            if size == .medium { HStack(spacing: 20 * k) { MoonDisc(phase: phase, tint: ink).aspectRatio(1, contentMode: .fit); words } } else { VStack(spacing: 8 * k) { MoonDisc(phase: phase, tint: ink); words } }
        default: EmptyView()
        }
    }

    // MARK: The desk

    @ViewBuilder private var desk: some View {
        let cal = Calendar.current, day = cal.ordinality(of: .day, in: .era, for: now) ?? 0
        switch kind {
        case .note: Text(c.store.s.note.isEmpty ? "Your note" : c.store.s.note).font(f(big ? 100 : (wide ? 60 : 40), .bold)).foregroundStyle(ink).multilineTextAlignment(.center).lineLimit(5).minimumScaleFactor(0.15)
        case .status:
            let color = c.style.night ? ink : [Color.green, .orange, .red][min(max(c.store.s.noteColor, 0), 2)]
            VStack(spacing: 12 * k) {
                Circle().fill(color).frame(width: (big ? 90 : 40) * k, height: (big ? 90 : 40) * k).shadow(color: color.opacity(0.8), radius: 14 * k)
                Text(c.store.s.noteStatus).font(f(big ? 56 : (wide ? 36 : 24), .bold)).foregroundStyle(ink).lineLimit(2).minimumScaleFactor(0.4).multilineTextAlignment(.center)
            }
        case .daysSince: number("flag.fill", c.store.s.sinceTitle, "\(max(cal.dateComponents([.day], from: cal.startOfDay(for: c.store.s.sinceDate), to: cal.startOfDay(for: now)).day ?? 0, 0))", "days")
        case .quote:
            let quote = DeskWords.quotes[day % DeskWords.quotes.count]
            VStack(alignment: .leading, spacing: 8 * k) { Text("“" + quote.0 + "”").font(.system(size: (big ? 40 : (wide ? 23 : 17)) * k, weight: .medium, design: .serif)).foregroundStyle(ink).minimumScaleFactor(0.5); small(quote.1) }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .wordOfDay:
            let word = DeskWords.words[day % DeskWords.words.count]
            VStack(alignment: .leading, spacing: 4 * k) {
                if wide { head("character.book.closed.fill", "Word of the Day") }
                Spacer(minLength: 0)
                Text(word.0).font(.system(size: (big ? 60 : (wide ? 42 : 27)) * k, weight: .semibold, design: .serif)).foregroundStyle(ink).modifier(Shrink())
                Text(word.1).font(f(big ? 25 : (wide ? 18 : 14.5), .medium)).foregroundStyle(dim).lineLimit(big ? 5 : 3).minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        default: FriendCard(p: self, jobs: c.model.jobs)
        }
    }

    // MARK: Cards that follow something live

    private struct FriendCard: View {
        let p: WidgetBody
        @ObservedObject var jobs: JobCenter
        var body: some View { DeskFriend(mood: DeskFriend.mood(jobs, night: p.c.style.night), animate: p.c.animate, tint: p.c.style.night ? p.ink : nil) }
    }

    private struct TimerCard: View {
        let p: WidgetBody
        @ObservedObject var timer: QuickTimer
        var body: some View {
            let k = p.k
            DeskRing(value: timer.isRunning ? timer.fractionRemaining : 0, color: p.accent, back: p.faint, line: (p.big ? 20 : 11) * k) {
                VStack(spacing: 0) {
                    p.value(timer.isRunning ? formatTime(timer.remaining.rounded(.up)) : "25:00", p.big ? 70 : 32)
                    p.small(timer.isRunning ? (timer.isPaused ? "Paused" : (timer.name.isEmpty ? timer.kind.label : timer.name)) : "Tap to start")
                }
                .padding(.horizontal, 12 * k)
            }
            .aspectRatio(1, contentMode: .fit).contentShape(Rectangle())
            .onTapGesture { if !timer.isRunning { timer.start(minutes: 25) } else { timer.isPaused ? timer.resume() : timer.pause() } }
        }
    }

    private struct SunCard: View {
        let p: WidgetBody
        @ObservedObject var weather: WeatherService
        var body: some View {
            if let sun = DeskSun.today(p.c.model, p.now) {
                let part = p.now.timeIntervalSince(sun.rise) / max(sun.set.timeIntervalSince(sun.rise), 1), k = p.k
                VStack(spacing: 6 * k) {
                    Canvas { context, s in
                        func y(_ t: Double) -> CGFloat { s.height * (0.74 - 0.62 * CGFloat(sin(t * .pi))) }
                        var arc = Path()
                        for i in 0...60 { let t = -0.12 + 1.24 * Double(i) / 60, q = CGPoint(x: s.width * CGFloat(Double(i) / 60), y: y(t)); i == 0 ? arc.move(to: q) : arc.addLine(to: q) }
                        context.stroke(arc, with: .color(p.faint), style: StrokeStyle(lineWidth: 4 * k, lineCap: .round))
                        context.stroke(Path { $0.move(to: CGPoint(x: 0, y: s.height * 0.74)); $0.addLine(to: CGPoint(x: s.width, y: s.height * 0.74)) }, with: .color(p.dim), lineWidth: 1)
                        let t = min(max(part, -0.12), 1.12), q = CGPoint(x: s.width * CGFloat((t + 0.12) / 1.24), y: y(t)), r = (p.big ? 18 : 10) * k
                        context.fill(Path(ellipseIn: CGRect(x: q.x - r * 2, y: q.y - r * 2, width: r * 4, height: r * 4)), with: .color(p.accent.opacity(0.25)))
                        context.fill(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2)), with: .color(p.accent))
                    }
                    HStack { Label(p.style.time(sun.rise), systemImage: "sunrise.fill"); Spacer(minLength: 0); Label(p.style.time(sun.set), systemImage: "sunset.fill") }.font(p.f(p.big ? 25 : (p.wide ? 19 : 13))).foregroundStyle(p.ink).modifier(Shrink())
                    if p.big { p.small("\(JobCenter.length(sun.set.timeIntervalSince(sun.rise))) of daylight") }
                }
            } else { p.small("Set a place in Weather") }
        }
    }

    private struct DayCards: View {
        let p: WidgetBody
        @ObservedObject var calendar: CalendarService
        @ObservedObject var weather: WeatherService
        private func name(_ e: AgendaEvent) -> String { p.c.store.s.hideEventNames ? "Busy" : e.title }

        private func line(_ e: AgendaEvent) -> some View {
            HStack(spacing: 7 * p.k) {
                Capsule().fill(p.c.style.night ? p.ink : Color(nsColor: e.color)).frame(width: 3.6 * p.k)
                VStack(alignment: .leading, spacing: 0) { Text(name(e)).font(p.f(p.big ? 21 : 17)).foregroundStyle(p.ink).lineLimit(1); Text(p.style.clock(e.start)).font(p.f(p.big ? 16 : 13, .medium)).foregroundStyle(p.dim) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }

        var body: some View {
            let k = p.k, now = p.now, cal = Calendar.current, next = calendar.upcoming.first { $0.end > now }
            switch p.kind {
            case .calendar:
                if p.big {
                    VStack(alignment: .leading, spacing: 10 * k) {
                        DeskMonth(c: DeskContext(model: p.c.model, store: p.c.store, style: p.style, size: p.c.size), now: now, cell: 46 * k)
                        ForEach(calendar.upcoming.prefix(1)) { line($0) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 16 * k) {
                        VStack(alignment: .leading, spacing: 0) { Text(now.formatted(.dateTime.weekday(.wide))).font(p.f(17, .bold)).foregroundStyle(p.accent).modifier(Shrink()); p.value(now.formatted(.dateTime.day()), 66); if p.size == .small { p.small(next.map(name) ?? "Nothing planned") } }
                        if p.wide { VStack(alignment: .leading, spacing: 8 * k) { ForEach(calendar.upcoming.prefix(3)) { line($0) }; if calendar.upcoming.isEmpty { p.small("Nothing planned") } }.frame(maxWidth: .infinity, alignment: .leading) }
                    }
                }
            case .date:
                VStack(spacing: 0) { Text(now.formatted(p.wide ? .dateTime.weekday(.wide) : .dateTime.weekday(.abbreviated))).font(p.f(p.big ? 44 : 24, .bold)).foregroundStyle(p.accent).modifier(Shrink()); p.value(now.formatted(.dateTime.day()), p.big ? 190 : 84); if p.big { p.small(now.formatted(.dateTime.month(.wide).year())) } }
            case .upNext:
                VStack(alignment: .leading, spacing: 2 * k) {
                    p.head("arrow.right.circle.fill", "Up Next")
                    Spacer(minLength: 0)
                    if let next {
                        let live = next.isNow(at: now), left = (live ? next.end : next.start).timeIntervalSince(now)
                        p.value(JobCenter.length(max(left, 0) + 59).components(separatedBy: "m").first.map { $0 + "m" } ?? "", p.big ? 90 : 46)
                        Text(name(next)).font(p.f(p.big ? 30 : 19)).foregroundStyle(p.ink).lineLimit(p.big ? 2 : 1)
                        p.small(live ? "ends at \(p.style.clock(next.end))" : "at \(p.style.clock(next.start))")
                    } else { p.value("Free", 46); p.small("Nothing planned") }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            case .agenda:
                let list = Array(calendar.week.prefix(p.big ? 6 : (p.wide ? 3 : 2)))
                VStack(alignment: .leading, spacing: (p.big ? 14 : 7) * k) {
                    if p.big { p.head("list.bullet", "Agenda") }
                    ForEach(Array(list.enumerated()), id: \.offset) { i, event in
                        if p.big, i == 0 || !cal.isDate(event.start, inSameDayAs: list[i - 1].start) { Text(cal.isDateInToday(event.start) ? "Today" : event.start.formatted(.dateTime.weekday(.wide).day())).font(p.f(15, .bold)).foregroundStyle(p.dim) }
                        line(event)
                    }
                    if list.isEmpty { p.small("Nothing planned") }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            case .weekAhead:
                HStack(alignment: .top, spacing: 8 * k) {
                    ForEach(0..<(p.size == .small ? 2 : 5), id: \.self) { i in
                        let day = cal.date(byAdding: .day, value: i, to: now) ?? now, list = calendar.week.filter { cal.isDate($0.start, inSameDayAs: day) }
                        VStack(alignment: .leading, spacing: 5 * k) {
                            Text(day.formatted(.dateTime.weekday(.abbreviated))).font(p.f(14, .bold)).foregroundStyle(i == 0 ? p.accent : p.dim).modifier(Shrink())
                            Text(day.formatted(.dateTime.day())).font(p.f(p.big ? 32 : 23, .bold)).foregroundStyle(p.ink)
                            ForEach(list.prefix(p.big ? 7 : 2)) { e in Text(name(e)).font(p.f(p.big ? 14 : 11.5)).foregroundStyle(p.ink).lineLimit(p.big ? 2 : 1).padding(4 * k).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 5 * k).fill((p.c.style.night ? p.ink : Color(nsColor: e.color)).opacity(0.35))) }
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            case .monthDots:
                let first = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now, lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7, count = cal.range(of: .day, in: .month, for: now)?.count ?? 30, today = cal.component(.day, from: now)
                HStack(spacing: 18 * k) {
                    Canvas { context, s in
                        let step = min(s.width / 7, s.height / 6), d = step * 0.66
                        for day in 1...count { let i = day - 1 + lead, date = cal.date(byAdding: .day, value: day - 1, to: first) ?? now; context.fill(Path(ellipseIn: CGRect(x: (s.width - step * 7) / 2 + CGFloat(i % 7) * step + (step - d) / 2, y: CGFloat(i / 7) * step + (step - d) / 2, width: d, height: d)), with: .color(day == today ? p.accent : (calendar.busyDays.contains(cal.startOfDay(for: date)) ? p.ink : p.ink.opacity(day < today ? 0.14 : 0.3)))) }
                    }
                    if p.size == .medium { VStack(alignment: .leading) { Text(now.formatted(.dateTime.month(.wide))).font(p.f(24, .bold)).foregroundStyle(p.accent).modifier(Shrink()); p.value("\(today)", 60) } }
                }
            case .brief:
                let hour = cal.component(.hour, from: now)
                VStack(alignment: .leading, spacing: (p.big ? 12 : 4) * k) {
                    Text(hour < 12 ? "Good morning" : (hour < 18 ? "Good afternoon" : "Good evening")).font(p.f(p.big ? 44 : (p.wide ? 30 : 19), .bold)).foregroundStyle(p.ink).modifier(Shrink())
                    if let w = weather.current { Label("\(weather.formatted(w.temperature)) \(WeatherService.describe(code: w.code))", systemImage: WeatherService.symbol(code: w.code, isDay: w.isDay)).font(p.f(p.big ? 28 : 18)).foregroundStyle(p.ink).modifier(Shrink()) }
                    p.small(next.map { "\(name($0)) at \(p.style.clock($0.start))" } ?? "Nothing planned")
                    if p.big { ForEach(calendar.upcoming.dropFirst().prefix(3)) { line($0) } }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: (p.big ? 13 : 6) * k) {
                    p.head("checklist", "Reminders")
                    ForEach(calendar.reminders.prefix(p.big ? 8 : 3)) { item in
                        let late = (item.due ?? .distantFuture) < now && !p.c.style.night
                        HStack(spacing: 8 * k) { Circle().strokeBorder(late ? .red : p.accent, lineWidth: 2 * k).frame(width: 14 * k, height: 14 * k); Text(item.title).font(p.f(p.big ? 22 : 17)).foregroundStyle(late ? Color(red: 1, green: 0.45, blue: 0.42) : p.ink).lineLimit(1) }
                    }
                    if calendar.reminders.isEmpty { p.small(calendar.hasReminderAccess ? "All done" : "Allow Reminders in Settings") }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private struct WeatherCards: View {
        let p: WidgetBody
        @ObservedObject var weather: WeatherService
        private func icon(_ code: Int, _ day: Bool, _ size: CGFloat) -> some View { Image(systemName: WeatherService.symbol(code: code, isDay: day)).symbolRenderingMode(p.c.style.night ? .monochrome : .multicolor).font(.system(size: size * p.k)).foregroundStyle(p.ink) }

        var body: some View {
            let k = p.k, unit = p.c.model.prefs.weatherUnit == .fahrenheit ? "mph" : "km/h"
            if let w = weather.current {
                switch p.kind {
                case .weather:
                    VStack(alignment: .leading, spacing: (p.big ? 16 : 6) * k) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 0) { p.small(weather.place); p.value(weather.formatted(w.temperature), p.big ? 88 : 48) }
                            Spacer(minLength: 0)
                            VStack(alignment: .trailing, spacing: 2 * k) { icon(w.code, w.isDay, p.big ? 50 : 27); if p.wide { p.small("H \(weather.formatted(w.high)) L \(weather.formatted(w.low))") } }
                        }
                        if p.wide {
                            HStack(spacing: 0) { ForEach(weather.hours.prefix(6)) { h in VStack(spacing: 4 * k) { Text(h.date.formatted(.dateTime.hour())).font(p.f(13, .medium)).foregroundStyle(p.dim); icon(h.code, h.isDay, 18).frame(height: 21 * k); Text(weather.formatted(h.temperature)).font(p.f(17)).foregroundStyle(p.ink) }.frame(maxWidth: .infinity) } }
                        } else { p.small(WeatherService.describe(code: w.code)) }
                        if p.big { days(4) }
                    }
                case .temperature: VStack(spacing: 0) { p.value(weather.formatted(w.temperature), p.big ? 170 : 92); p.small(weather.place) }
                case .hourly:
                    let list = Array(weather.hours.prefix(p.size == .small ? 4 : 8)), low = list.map(\.temperature).min() ?? 0, high = max(list.map(\.temperature).max() ?? 1, low + 1)
                    VStack(spacing: 5 * k) {
                        if p.big { p.head("chart.xyaxis.line", "Next Hours").frame(maxWidth: .infinity, alignment: .leading) }
                        GeometryReader { geo in
                            let points = list.enumerated().map { CGPoint(x: geo.size.width * (CGFloat($0.offset) + 0.5) / CGFloat(max(list.count, 1)), y: geo.size.height * (0.86 - 0.52 * CGFloat(($0.element.temperature - low) / (high - low)))) }
                            Curve(points: points).stroke(p.accent, style: StrokeStyle(lineWidth: 4 * k, lineCap: .round))
                            ForEach(Array(list.enumerated()), id: \.offset) { i, h in Text(weather.formatted(h.temperature)).font(p.f(p.big ? 22 : 16)).foregroundStyle(p.ink).position(x: points[i].x, y: points[i].y - 15 * k) }
                        }
                        HStack(spacing: 0) { ForEach(list) { h in VStack(spacing: 3 * k) { icon(h.code, h.isDay, p.big ? 22 : 15).frame(height: 18 * k); Text(h.date.hourNumber).font(p.f(12.5, .medium)).foregroundStyle(p.dim) }.frame(maxWidth: .infinity) } }
                    }
                case .nextDays: days(p.big ? 7 : 3)
                default:
                    let from = weather.hours.first?.windFrom ?? 0
                    VStack(alignment: .leading, spacing: 6 * k) {
                        p.head("wind", "Wind")
                        HStack(spacing: 12 * k) { Image(systemName: "location.north.fill").font(.system(size: (p.big ? 50 : 28) * k)).foregroundStyle(p.accent).rotationEffect(.degrees(from + 180)); p.value("\(Int(w.wind.rounded()))", p.big ? 90 : 46); p.small(unit) }
                        if p.wide { HStack(alignment: .bottom, spacing: 6 * k) { ForEach(weather.hours.prefix(8)) { h in VStack(spacing: 3 * k) { Capsule().fill(p.accent.opacity(0.8)).frame(width: 9 * k, height: max(CGFloat(h.wind) * (p.big ? 3 : 0.9) * k, 4 * k)); Text(h.date.hourNumber).font(p.f(12, .medium)).foregroundStyle(p.dim) }.frame(maxWidth: .infinity) } } }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            } else { VStack(spacing: 6 * k) { Image(systemName: "cloud.sun.fill").font(.system(size: 34 * k)).foregroundStyle(p.dim); p.small(p.c.model.prefs.weatherEnabled ? "Waiting for the forecast" : "Weather is off") } }
        }

        private func days(_ count: Int) -> some View {
            let list = Array(weather.days.prefix(count)), low = weather.days.map(\.low).min() ?? 0, high = max(weather.days.map(\.high).max() ?? 1, low + 1), k = p.k
            return VStack(spacing: (p.big ? 12 : 8) * k) {
                ForEach(list) { d in
                    HStack(spacing: 8 * k) {
                        Text(Calendar.current.isDateInToday(d.date) ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated))).font(p.f(p.big ? 19 : 16)).foregroundStyle(p.ink).lineLimit(1).fixedSize().frame(width: 58 * k, alignment: .leading)
                        icon(d.code, true, p.big ? 20 : 15).frame(width: 26 * k)
                        if p.wide {
                            Text(weather.formatted(d.low)).font(p.f(16, .medium)).foregroundStyle(p.dim).frame(width: 34 * k)
                            GeometryReader { g in Capsule().fill(p.faint).overlay(alignment: .leading) { Capsule().fill(LinearGradient(colors: [.cyan, .yellow, .orange].map { p.c.style.night ? p.ink : $0 }, startPoint: .leading, endPoint: .trailing)).frame(width: max(g.size.width * (d.high - d.low) / (high - low), 5 * k)).offset(x: g.size.width * (d.low - low) / (high - low)) } }.frame(height: 7 * k)
                        }
                        Text(weather.formatted(d.high)).font(p.f(17)).foregroundStyle(p.ink).frame(width: 34 * k)
                    }
                }
            }
        }
    }

    private struct MusicCards: View {
        let p: WidgetBody
        @ObservedObject var media: MediaController
        @ObservedObject private var photos = PhotoShow.shared
        private func button(_ symbol: String, _ s: CGFloat, _ act: @escaping () -> Void) -> some View { Button(action: act) { Image(systemName: symbol).font(.system(size: s * p.k, weight: .semibold)).foregroundStyle(p.ink).frame(width: s * 1.6 * p.k, height: s * 1.5 * p.k).contentShape(Rectangle()) }.buttonStyle(PressableStyle()) }
        private func buttons(_ s: CGFloat) -> some View { HStack(spacing: s * 0.7 * p.k) { button(media.skipSymbol(false), s * 0.8) { media.previousTrack() }; button(media.isPlaying ? "pause.fill" : "play.fill", s) { media.playPause() }; button(media.skipSymbol(true), s * 0.8) { media.nextTrack() } } }
        private func words(_ s: CGFloat, centred: Bool = false) -> some View {
            VStack(alignment: centred ? .center : .leading, spacing: 1) { Text(media.current?.title ?? "Nothing playing").font(p.f(s, .bold)).foregroundStyle(p.ink).lineLimit(1); Text(media.current?.artist ?? "").font(p.f(s * 0.76, .medium)).foregroundStyle(p.dim).lineLimit(1) }
        }
        private var part: Double { media.current.map { $0.duration > 0 ? media.position(at: p.now) / $0.duration : 0 } ?? 0 }
        private func art(_ radius: CGFloat) -> some View { ArtworkView(image: media.artwork, cornerRadius: radius * p.k).saturation(p.c.style.night ? 0 : 1).colorMultiply(p.c.style.night ? p.ink : .white) }

        var body: some View {
            let k = p.k
            switch p.kind {
            case .nowPlaying:
                if p.big { VStack(spacing: 12 * k) { art(16).aspectRatio(1, contentMode: .fit); words(25, centred: true); Bar(value: part, color: p.ink, back: p.faint).frame(height: 6 * k); buttons(30) } }
                else if p.wide { HStack(spacing: 16 * k) { art(14).aspectRatio(1, contentMode: .fit); VStack(alignment: .leading, spacing: 9 * k) { words(22); Bar(value: part, color: p.ink, back: p.faint).frame(height: 5 * k); buttons(23) } } }
                else { VStack(alignment: .leading, spacing: 6 * k) { HStack { art(9).frame(width: 74 * k, height: 74 * k); Spacer(minLength: 0); button(media.isPlaying ? "pause.fill" : "play.fill", 24) { media.playPause() } }; words(17) } }
            case .albumArt: art(0)
            case .miniPlayer: VStack(spacing: 10 * k) { words(p.big ? 34 : 19, centred: true); buttons(p.big ? 44 : (p.wide ? 32 : 20)) }
            case .record: RecordView(image: media.artwork, playing: media.isPlaying && p.c.animate, restsWhenHidden: false).aspectRatio(1, contentMode: .fit).padding(2 * k).saturation(p.c.style.night ? 0 : 1).colorMultiply(p.c.style.night ? p.ink : .white)
            default:
                ZStack {
                    if let picture = photos.picture { Color.clear.overlay { Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill) }.clipped().id(ObjectIdentifier(picture)).transition(.opacity) }
                    else { LinearGradient(colors: [Color(hex: "#355C7D")!, Color(hex: "#C06C84")!], startPoint: .top, endPoint: .bottom); VStack(spacing: 6 * k) { Image(systemName: "photo.on.rectangle").font(.system(size: 34 * k)); Text("Choose a folder in Settings").font(p.f(14)).multilineTextAlignment(.center) }.foregroundStyle(.white.opacity(0.8)) }
                }
                .saturation(p.c.style.night ? 0 : 1).colorMultiply(p.c.style.night ? p.ink : .white)
                .animation(.easeInOut(duration: 1), value: photos.picture.map { ObjectIdentifier($0) })
                .onAppear { if !p.c.isStill { photos.start(depth: false) } }.onDisappear { if !p.c.isStill { photos.stop(depth: false) } }
            }
        }
    }

    private struct WorkCards: View {
        let p: WidgetBody
        @ObservedObject var jobs: JobCenter
        @ObservedObject var breaks: BreakKeeper
        var body: some View {
            let k = p.k, today = breaks.day()
            switch p.kind {
            case .jobs:
                let needs = jobs.jobs.contains { $0.state == .needs }
                VStack(alignment: .leading, spacing: (p.big ? 14 : 7) * k) {
                    HStack { p.head("hammer.fill", "Jobs"); Spacer(minLength: 0); if !jobs.running.isEmpty { p.small("\(jobs.running.count)") } }
                    ForEach(jobs.jobs.prefix(p.big ? 6 : (p.wide ? 2 : 2))) { job in
                        Button { jobs.open(job) } label: {
                            HStack(spacing: 8 * k) {
                                Image(systemName: job.state.symbol).font(.system(size: 17 * k)).foregroundStyle(p.c.style.night ? p.ink : Color(nsColor: job.state.color))
                                VStack(alignment: .leading, spacing: 2 * k) { Text(job.title).font(p.f(p.big ? 20 : 16)).foregroundStyle(p.ink).lineLimit(1); if p.wide { Text(job.state == .running ? job.detail : job.state.title).font(p.f(13, .medium)).foregroundStyle(p.dim).lineLimit(1) }; if let part = job.progress, job.state == .running { Bar(value: part, color: p.ink, back: p.faint).frame(height: 4 * k) } }
                                Spacer(minLength: 0)
                                if p.wide { Text(job.length(at: p.now)).font(p.f(14, .medium)).monospacedDigit().foregroundStyle(p.dim) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if jobs.jobs.isEmpty { p.small("Nothing running") }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { if needs { RadialGradient(colors: [(p.c.style.night ? p.ink : Color(nsColor: DeskJob.State.needs.color)).opacity(0.5), .clear], center: .top, startRadius: 0, endRadius: 260 * k).padding(-22 * k) } }
            case .jobCounts:
                let parts: [(DeskJob.State, Int)] = [(.running, jobs.jobs.filter { $0.state == .running }.count), (.needs, jobs.jobs.filter { $0.state == .needs }.count), (.done, jobs.jobs.filter { $0.state == .done || $0.state == .finished }.count), (.failed, jobs.jobs.filter { $0.state == .failed }.count)]
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: p.size == .medium ? 4 : 2), spacing: 8 * k) { ForEach(parts, id: \.0) { state, count in VStack(spacing: 0) { Text("\(count)").font(p.f(p.big ? 80 : 36, .bold)).foregroundStyle(p.c.style.night ? p.ink : Color(nsColor: state.color).opacity(count == 0 ? 0.4 : 1)); Text(state == .needs ? "Waiting" : state.title).font(p.f(p.big ? 19 : 13, .medium)).foregroundStyle(p.dim).modifier(Shrink()) } } }
            case .breakStreak:
                let ring = DeskRing(value: Double(today.balance) / 100, color: p.accent, back: p.faint, line: (p.big ? 17 : 10) * k) { VStack(spacing: 0) { p.value("\(today.balance)", p.big ? 60 : 32); if p.big { p.small("Balance") } } }.aspectRatio(1, contentMode: .fit)
                if p.big { VStack(spacing: 14 * k) { p.head("flame.fill", "\(breaks.streak)-day streak"); HStack(spacing: 16 * k) { ring; VStack(alignment: .leading, spacing: 8 * k) { p.small("Screen time"); p.value(formatDuration(today.seconds), 26); p.small("Breaks"); p.value("\(today.taken) of \(today.due)", 26) } }; WeekDots(c: DeskContext(model: p.c.model, store: p.c.store, style: p.style, size: p.c.size), breaks: breaks, size: 30 * k) } }
                else if p.wide { HStack(spacing: 18 * k) { ring; VStack(alignment: .leading, spacing: 5 * k) { p.head("flame.fill", "\(breaks.streak)-day streak"); p.small("\(today.taken) of \(today.due) breaks"); p.small(formatDuration(today.seconds)) } } } else { ring }
            case .nextBreak:
                let left = breaks.next.map { max($0.timeIntervalSince(p.now), 0) }
                p.number("eye.fill", "Next Break", left.map { JobCenter.length($0) } ?? "Off", breaks.isWaiting ? "Waiting for a good moment" : (left == nil ? "Turn on in Settings" : "at the screen"))
            case .screenTime:
                let week = (0..<7).reversed().map { breaks.day($0).seconds }, most = max(week.max() ?? 1, 3600)
                VStack(alignment: .leading, spacing: 5 * k) {
                    p.head("hourglass", "Screen Time"); p.value(formatDuration(today.seconds), p.big ? 64 : 36)
                    HStack(alignment: .bottom, spacing: 5 * k) { ForEach(Array(week.enumerated()), id: \.offset) { i, s in RoundedRectangle(cornerRadius: 4 * k).fill(i == 6 ? p.accent : p.ink.opacity(0.35)).frame(maxWidth: .infinity).frame(height: max((p.big ? 170 : 42) * k * s / most, 4 * k)) } }.frame(maxHeight: .infinity, alignment: .bottom)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                let weeks = p.size == .small ? 7 : 16
                VStack(alignment: .leading, spacing: 6 * k) {
                    if p.big { p.head("square.grid.4x3.fill", "Break History") }
                    Canvas { context, s in
                        let step = min(s.width / CGFloat(weeks), s.height / 7), d = step * 0.8, today = (Calendar.current.component(.weekday, from: p.now) - Calendar.current.firstWeekday + 7) % 7
                        for w in 0..<weeks { for day in 0..<7 { let back = (weeks - 1 - w) * 7 + today - day; guard back >= 0 else { continue }; let a = min(breaks.day(back).seconds / 28800, 1); context.fill(Path(roundedRect: CGRect(x: CGFloat(w) * step, y: CGFloat(day) * step, width: d, height: d), cornerRadius: d * 0.25), with: .color(a > 0.02 ? p.accent.opacity(0.2 + 0.8 * a) : p.faint)) } }
                    }
                }
            }
        }
    }

    private struct MacCards: View {
        let p: WidgetBody
        @ObservedObject var stats: SystemStats
        @ObservedObject var battery: BatteryMonitor
        @ObservedObject var watch: SystemWatch
        @ObservedObject var bluetooth: BluetoothService

        private func spark(_ list: [Double]) -> some View {
            GeometryReader { g in
                let v = list.suffix(40), points = v.enumerated().map { CGPoint(x: g.size.width * CGFloat($0.offset) / CGFloat(max(v.count - 1, 1)), y: g.size.height * (1 - 0.94 * CGFloat(min(max($0.element, 0), 1)))) }
                Path { path in guard let a = points.first, let b = points.last else { return }; path.move(to: CGPoint(x: a.x, y: g.size.height)); path.addLines([a] + points); path.addLine(to: CGPoint(x: b.x, y: g.size.height)); path.closeSubpath() }.fill(LinearGradient(colors: [p.accent.opacity(0.5), p.accent.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                Path { $0.addLines(points) }.stroke(p.accent, lineWidth: 3 * p.k)
            }
        }
        private func meter(_ name: String, _ v: Double, _ text: String) -> some View { VStack(spacing: 4 * p.k) { HStack { Text(name).foregroundStyle(p.ink); Spacer(minLength: 2); Text(text).monospacedDigit().foregroundStyle(p.dim) }.font(p.f(p.big ? 22 : 16)).modifier(Shrink()); Bar(value: v, color: v > 0.9 && !p.c.style.night ? .red : p.accent, back: p.faint).frame(height: (p.big ? 11 : 7) * p.k) } }

        var body: some View {
            let k = p.k, disk = stats.diskTotal > 0 ? 1 - stats.diskFree / stats.diskTotal : 0, down = formatBytes(stats.downBytesPerSec) + "/s", up = formatBytes(stats.upBytesPerSec) + "/s"
            switch p.kind {
            case .system:
                VStack(spacing: (p.big ? 22 : 7) * k) {
                    meter("CPU", stats.cpu, "\(Int(stats.cpu * 100))%"); meter("Memory", stats.memoryFraction, "\(Int(stats.memoryFraction * 100))%")
                    if p.wide { meter("Disk", disk, formatBytes(stats.diskFree) + " free") }
                    if p.wide { HStack { Label(down, systemImage: "arrow.down"); Spacer(minLength: 0); Label(up, systemImage: "arrow.up") }.font(p.f(p.big ? 20 : 14, .medium)).foregroundStyle(p.dim).modifier(Shrink()) }
                    if p.big { spark(stats.cpuHistory) }
                }
            case .cpu: VStack(alignment: .leading, spacing: 4 * k) { p.head("cpu.fill", "Processor"); p.value("\(Int(stats.cpu * 100))%", p.big ? 80 : 44); spark(stats.cpuHistory) }.frame(maxWidth: .infinity, alignment: .leading)
            case .memory: VStack(alignment: .leading, spacing: 8 * k) { p.number("memorychip.fill", "Memory", "\(Int(stats.memoryFraction * 100))%", "\(formatBytes(stats.memoryUsed)) of \(formatBytes(stats.memoryTotal))"); Bar(value: stats.memoryFraction, color: p.accent, back: p.faint).frame(height: 9 * k) }
            case .disk: VStack(alignment: .leading, spacing: 8 * k) { p.number("internaldrive.fill", "Disk", formatBytes(stats.diskFree), "free of \(formatBytes(stats.diskTotal))"); Bar(value: disk, color: p.accent, back: p.faint).frame(height: 9 * k) }
            case .network: VStack(alignment: .leading, spacing: 5 * k) { p.head("arrow.up.arrow.down", "Network"); Spacer(minLength: 0); Label(down, systemImage: "arrow.down").font(p.f(p.big ? 44 : 25)).foregroundStyle(p.ink).modifier(Shrink()); Label(up, systemImage: "arrow.up").font(p.f(p.big ? 44 : 25)).foregroundStyle(p.dim).modifier(Shrink()); Spacer(minLength: 0) }.frame(maxWidth: .infinity, alignment: .leading)
            case .battery:
                let level = Double(battery.level) / 100
                DeskRing(value: battery.hasBattery ? level : 1, color: level <= 0.2 && !p.c.style.night ? .red : (p.c.style.night ? p.ink : .green), back: p.faint, line: (p.big ? 20 : 11) * k) { VStack(spacing: 0) { if battery.isCharging { Image(systemName: "bolt.fill").font(.system(size: 16 * k)).foregroundStyle(p.accent) }; p.value(battery.hasBattery ? "\(battery.level)" : "—", p.big ? 80 : 40); p.small(battery.minutesRemaining.map { JobCenter.length(Double($0 * 60)).components(separatedBy: " ").first ?? "" } ?? (battery.isPluggedIn ? "Plugged in" : "Battery")) } }.aspectRatio(1, contentMode: .fit)
            case .batteries:
                let list = devices, columns = p.size == .medium ? 4 : 2
                if list.isEmpty { p.small("No batteries here") }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8 * k), count: columns), spacing: 8 * k) {
                    ForEach(list.prefix(p.size == .medium ? 4 : (p.big ? 6 : 4)), id: \.0) { name, symbol, level in
                        VStack(spacing: 3 * k) {
                            DeskRing(value: Double(level) / 100, color: level <= 20 && !p.c.style.night ? .red : (p.c.style.night ? p.ink : .green), back: p.faint, line: 6 * k) { Image(systemName: symbol).font(.system(size: (p.size == .small ? 15 : 22) * k)).foregroundStyle(p.ink) }.frame(width: (p.size == .small ? 52 : 76) * k, height: (p.size == .small ? 52 : 76) * k)
                            Text("\(level)%").font(p.f(p.size == .small ? 13 : 17)).foregroundStyle(p.ink)
                            if p.big { Text(name).font(p.f(13, .medium)).foregroundStyle(p.dim).modifier(Shrink()) }
                        }
                    }
                }
            default:
                let up = ProcessInfo.processInfo.systemUptime, days = Int(up / 86400)
                p.number("power", "Uptime", days > 0 ? "\(days)d \(Int(up / 3600) % 24)h" : "\(Int(up / 3600))h \(Int(up / 60) % 60)m", "since a restart")
            }
        }

        private var devices: [(String, String, Int)] {
            var list: [(String, String, Int)] = battery.hasBattery ? [("This Mac", "laptopcomputer", battery.level)] : []
            for d in bluetooth.devices where d.connected { if let n = d.battery?.split(whereSeparator: { !$0.isNumber }).compactMap({ Int($0) }).min() { list.append((d.name, d.symbol, n)) } }
            for a in watch.accessories where !list.contains(where: { $0.0 == a.name }) { list.append((a.name, a.symbol, a.level)) }
            return list
        }
    }
}

private extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

struct Bar: View {
    let value: Double
    let color: Color, back: Color
    var body: some View { GeometryReader { g in Capsule().fill(back).overlay(alignment: .leading) { Capsule().fill(color).frame(width: max(g.size.width * min(max(value, 0), 1), g.size.height)) } } }
}

/// A soft line through some points.
struct Curve: Shape {
    let points: [CGPoint]
    func path(in rect: CGRect) -> Path {
        Path { p in
            guard let first = points.first else { return }
            p.move(to: first)
            for (a, b) in zip(points, points.dropFirst()) { let m = (a.x + b.x) / 2; p.addCurve(to: b, control1: CGPoint(x: m, y: a.y), control2: CGPoint(x: m, y: b.y)) }
        }
    }
}

/// Old lines whose authors are long out of copyright, and good words.
enum DeskWords {
    static let quotes: [(String, String)] = [
        ("The journey of a thousand miles begins with a single step.", "Lao Tzu"), ("Well begun is half done.", "Aristotle"), ("While we are postponing, life speeds by.", "Seneca"),
        ("The impediment to action advances action.", "Marcus Aurelius"), ("Nothing in life is to be feared, it is only to be understood.", "Marie Curie"), ("I am not afraid of storms, for I am learning how to sail my ship.", "Louisa May Alcott"),
        ("Hope is the thing with feathers that perches in the soul.", "Emily Dickinson"), ("To be great is to be misunderstood.", "Ralph Waldo Emerson"), ("Our life is frittered away by detail. Simplify, simplify.", "Henry David Thoreau"),
        ("Little by little, one travels far.", "Proverb"), ("What we know is a drop, what we don’t know is an ocean.", "Isaac Newton"), ("He who has a why to live can bear almost any how.", "Friedrich Nietzsche"),
        ("No great thing is created suddenly.", "Epictetus"), ("There is no charm equal to tenderness of heart.", "Jane Austen"), ("Fortune favours the prepared mind.", "Louis Pasteur"), ("Fall seven times, stand up eight.", "Japanese proverb"),
        ("The best way out is always through.", "Robert Frost"), ("Patience is bitter, but its fruit is sweet.", "Proverb"), ("Do what you can, with what you have, where you are.", "Theodore Roosevelt"), ("Not all those who hurry arrive.", "Proverb"),
        ("If you wish to be a writer, write.", "Epictetus"), ("The sun is new each day.", "Heraclitus"), ("A smooth sea never made a skilled sailor.", "Proverb"), ("Begin at once to live.", "Seneca"),
        ("Where the mind is without fear and the head is held high.", "Rabindranath Tagore"), ("Be yourself no matter what; the rest will follow.", "Proverb"), ("The only journey is the one within.", "Rainer Maria Rilke"), ("Even the darkest night will end and the sun will rise.", "Victor Hugo")
    ]
    static let words: [(String, String)] = [
        ("Petrichor", "The smell of rain on dry ground"), ("Sonder", "Seeing that every passer-by has a life as full as yours"), ("Halcyon", "Calm and peaceful, usually of days gone by"), ("Limerence", "The state of being infatuated"), ("Susurrus", "A soft whispering or rustling"),
        ("Apricity", "The warmth of the sun in winter"), ("Ebullient", "Overflowing with energy"), ("Lacuna", "A gap, or a missing part"), ("Mellifluous", "Sweet and smooth to hear"), ("Quixotic", "Hopeful in a way that isn’t practical"),
        ("Serendipity", "Finding good things without looking for them"), ("Vellichor", "The wistfulness of old bookshops"), ("Zephyr", "A gentle breeze"), ("Aplomb", "Calm confidence when it’s hard"), ("Crepuscular", "Of or active at twilight"),
        ("Dulcet", "Pleasing to the ear"), ("Effervescent", "Bubbly, lively"), ("Fernweh", "Longing for places you haven’t been"), ("Gossamer", "Something very light and thin"), ("Hiraeth", "Homesickness for a place that’s gone"),
        ("Ineffable", "Too great for words"), ("Komorebi", "Sunlight coming through leaves"), ("Luminous", "Giving off light"), ("Meraki", "Putting some of yourself into your work"), ("Nascent", "Just coming into being"),
        ("Opulent", "Rich and lavish"), ("Perspicacious", "Quick to understand"), ("Reverie", "A pleasant daydream"), ("Sanguine", "Hopeful, especially when things are hard"), ("Tenacious", "Not letting go easily"), ("Umbra", "The darkest part of a shadow")
    ]
}
