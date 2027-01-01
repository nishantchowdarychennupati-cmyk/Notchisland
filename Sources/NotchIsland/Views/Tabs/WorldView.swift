import SwiftUI

/// World tab: weather with an hourly forecast, world clocks, and live scores or a tracked flight.
struct WorldView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var weather: WeatherService
    @ObservedObject var live: LiveActivitiesService
    @ObservedObject var prefs: Preferences

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        weather = model.weather
        live = model.live
        self.prefs = prefs
    }

    var body: some View {
        HStack(spacing: 10) {
            if prefs.weatherEnabled {
                weatherCard
                    .frame(width: 232)
                    .frame(maxHeight: .infinity)
                    .islandCard()
                    .staggerIn(0)
            }
            clocksCard
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .islandCard()
                .staggerIn(1)
            if prefs.sportsEnabled || !prefs.flightNumber.isEmpty {
                liveCard
                    .frame(width: 170)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                    .islandCard()
                    .staggerIn(2)
            }
        }
    }

    // MARK: Weather

    @ViewBuilder private var weatherCard: some View {
        switch weather.status {
        case .needsLocation:
            VStack(alignment: .leading, spacing: 6) {
                CardTitle("Weather", symbol: "cloud.sun.fill", color: .cyan)
                Text("Where are you?").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                Button("Use My Location") { weather.requestLocationAccess() }.buttonStyle(PillButtonStyle(tint: .white, prominent: true))
                Button("Choose a City…") { model.openSettings(at: .world) }.buttonStyle(PillButtonStyle())
            }
            .padding(12)
        case .failed(let message) where weather.current == nil:
            VStack(alignment: .leading, spacing: 6) {
                CardTitle("Weather", symbol: "cloud.sun.fill", color: .cyan)
                Text(message).font(.system(size: 11)).foregroundStyle(.orange)
                Button("Try Again") { weather.refresh() }.buttonStyle(PillButtonStyle())
            }
            .padding(12)
        default:
            if let now = weather.current {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: WeatherService.symbol(code: now.code, isDay: now.isDay))
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 30))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(weather.formatted(now.temperature))
                                .font(.system(size: 28, weight: .semibold))
                                .monospacedDigit()
                            if let rain = weather.rainText {
                                Label(rain, systemImage: "umbrella.fill")
                                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.cyan).lineLimit(1)
                            } else {
                                Text(WeatherService.describe(code: now.code))
                                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                            }
                        }
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(weather.place.isEmpty ? " " : weather.place)
                                .font(.system(size: 10, weight: .semibold)).lineLimit(1)
                            Text("H \(weather.formatted(now.high))  L \(weather.formatted(now.low))")
                                .font(.system(size: 10)).monospacedDigit()
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    HStack(spacing: 0) {
                        ForEach(weather.hours.prefix(6)) { hour in
                            VStack(spacing: 3) {
                                Text(hour.date, format: .dateTime.hour())
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.55))
                                Image(systemName: WeatherService.symbol(code: hour.code, isDay: hour.isDay))
                                    .symbolRenderingMode(.multicolor)
                                    .font(.system(size: 12))
                                    .frame(height: 14)
                                Text(weather.formatted(hour.temperature))
                                    .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(12)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: Clocks

    private var clocksCard: some View {
        TimelineView(.everyMinute) { context in
            if prefs.worldClocks.isEmpty {
                EmptyHint(symbol: "globe", text: "The time in other cities", button: "Add Cities…") { model.openSettings(at: .world) }
            } else {
                HStack(spacing: 0) {
                    ForEach(Array(prefs.worldClocks.prefix(prefs.weatherEnabled || prefs.sportsEnabled ? 4 : 6)), id: \.self) { identifier in
                        if let zone = TimeZone(identifier: identifier) {
                            WorldClockFace(zone: zone, now: context.date).frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: Live

    private var liveCard: some View {
        ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 6) {
            if prefs.sportsEnabled {
                Label(prefs.sportsLeague.title, systemImage: "sportscourt.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.green)
                    .lineLimit(1)
                if let game = live.game {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(game.away.abbreviation).font(.system(size: 12, weight: .bold))
                            Text(game.home.abbreviation).font(.system(size: 12, weight: .bold))
                        }
                        Spacer()
                        if game.state != "pre" {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(game.away.score).font(.system(size: 12, weight: .bold)).monospacedDigit()
                                Text(game.home.score).font(.system(size: 12, weight: .bold)).monospacedDigit()
                            }
                        }
                    }
                    HStack(spacing: 4) {
                        if game.isLive { Circle().fill(Color.red).frame(width: 5, height: 5) }
                        Text(game.detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                } else {
                    Text("No game found").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                }
            }
            if !prefs.flightNumber.isEmpty {
                Label(LiveActivitiesService.callsign(for: prefs.flightNumber), systemImage: "airplane")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.cyan)
                if let flight = live.flight {
                    if let route = flight.route { Text(route).font(.system(size: 11, weight: .bold)) }
                    Text(flight.onGround ? "On the ground" :
                            "\(flight.altitudeFeet.map { "\($0.formatted()) ft" } ?? "—") · \(flight.speedKnots.map { "\($0) kt" } ?? "—")")
                        .font(.system(size: 10)).monospacedDigit().foregroundStyle(.white.opacity(0.65))
                } else {
                    Text(live.flightStatus.isEmpty ? "Looking…" : live.flightStatus)
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        }
    }
}

/// An analogue clock for one city: a light face by day, a dark one by night.
struct WorldClockFace: View {
    let zone: TimeZone
    let now: Date
    var size: CGFloat = 74

    var body: some View {
        let parts = Calendar.current.dateComponents(in: zone, from: now)
        let hour = parts.hour ?? 12, minute = parts.minute ?? 0
        let day = (6..<19).contains(hour)
        VStack(spacing: 5) {
            ClockDial(hour: hour, minute: minute, day: day)
                .frame(width: size, height: size)
            VStack(spacing: 0) {
                Text(ClockRow.city(zone)).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Text("\(now.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone))) · \(offsetText)")
                    .font(.system(size: 10, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
        }
    }

    private var offsetText: String {
        let hours = Double(zone.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)) / 3600
        return hours == 0 ? "here" : String(format: "%+gh", hours).replacingOccurrences(of: "-", with: "−")
    }
}

private struct ClockDial: View {
    let hour: Int
    let minute: Int
    let day: Bool

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let ink: Color = day ? .black : .white
            context.fill(Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)),
                         with: .color(day ? Color(white: 0.97) : Color(white: 0.11)))
            for i in 1...12 {
                let angle = Double(i) / 12 * 2 * Double.pi - Double.pi / 2
                let spot = CGPoint(x: centre.x + CGFloat(cos(angle)) * radius * 0.78, y: centre.y + CGFloat(sin(angle)) * radius * 0.78)
                context.draw(Text("\(i)").font(.system(size: radius * 0.24, weight: .semibold, design: .rounded)).foregroundStyle(ink.opacity(0.85)), at: spot)
            }
            func hand(_ turn: Double, length: CGFloat, width: CGFloat, color: Color) {
                let angle = turn * 2 * Double.pi - Double.pi / 2
                var path = Path()
                path.move(to: centre)
                path.addLine(to: CGPoint(x: centre.x + CGFloat(cos(angle)) * radius * length, y: centre.y + CGFloat(sin(angle)) * radius * length))
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            let minutes = Double(minute) / 60
            hand((Double(hour % 12) + minutes) / 12, length: 0.46, width: 3, color: ink)
            hand(minutes, length: 0.7, width: 2, color: ink)
            let dot: CGFloat = 2.6
            context.fill(Path(ellipseIn: CGRect(x: centre.x - dot, y: centre.y - dot, width: dot * 2, height: dot * 2)), with: .color(.orange))
        }
        .overlay(Circle().strokeBorder(.white.opacity(day ? 0 : 0.18), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.3), radius: 5, y: 2)
    }
}

struct ClockRow: View {
    let zone: TimeZone
    let now: Date

    var body: some View {
        let local = TimeZone.current
        let diffHours = Double(zone.secondsFromGMT(for: now) - local.secondsFromGMT(for: now)) / 3600
        let hour = Calendar.current.dateComponents(in: zone, from: now).hour ?? 12
        HStack(spacing: 6) {
            Image(systemName: (6..<19).contains(hour) ? "sun.max.fill" : "moon.fill")
                .font(.system(size: 10))
                .foregroundStyle((6..<19).contains(hour) ? Color.yellow : Color.indigo)
            Text(Self.city(zone))
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(diffHours == 0 ? "Same" : String(format: "%+gh", diffHours))
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.45))
            Text(now.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone)))
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
        }
    }

    static func city(_ zone: TimeZone) -> String {
        zone.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? zone.identifier
    }
}
