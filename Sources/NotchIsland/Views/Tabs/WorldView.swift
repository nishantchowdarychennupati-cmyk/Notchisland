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
            }
            clocksCard
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .islandCard()
            if prefs.sportsEnabled || !prefs.flightNumber.isEmpty {
                liveCard
                    .frame(width: 170)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                    .islandCard()
            }
        }
    }

    // MARK: Weather

    @ViewBuilder private var weatherCard: some View {
        switch weather.status {
        case .needsLocation:
            VStack(alignment: .leading, spacing: 6) {
                Label("Weather", systemImage: "cloud.sun.fill").font(.system(size: 11, weight: .semibold))
                Text("Allow location, or set a city in Settings → Weather, Clocks & Live.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                Button("Use My Location") { weather.requestLocationAccess() }
                    .buttonStyle(PillButtonStyle())
            }
            .padding(10)
        case .failed(let message) where weather.current == nil:
            VStack(alignment: .leading, spacing: 6) {
                Label("Weather", systemImage: "cloud.sun.fill").font(.system(size: 11, weight: .semibold))
                Text(message).font(.system(size: 11)).foregroundStyle(.orange)
                Button("Try Again") { weather.refresh() }.buttonStyle(PillButtonStyle())
            }
            .padding(10)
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
                            Text(WeatherService.describe(code: now.code))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.7))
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
                                    .font(.system(size: 9, weight: .medium))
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
                .padding(10)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: Clocks

    private var clocksCard: some View {
        TimelineView(.everyMinute) { context in
            ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 5) {
                Label("World Clock", systemImage: "globe")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.cyan)
                if prefs.worldClocks.isEmpty {
                    Text("Add cities in Settings → Weather, Clocks & Live.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                ForEach(prefs.worldClocks.prefix(4), id: \.self) { identifier in
                    if let zone = TimeZone(identifier: identifier) {
                        ClockRow(zone: zone, now: context.date)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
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
                        Text(game.detail).font(.system(size: 9)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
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
                        .font(.system(size: 9)).monospacedDigit().foregroundStyle(.white.opacity(0.65))
                } else {
                    Text(live.flightStatus.isEmpty ? "Looking…" : live.flightStatus)
                        .font(.system(size: 9)).foregroundStyle(.white.opacity(0.5))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        }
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
                .font(.system(size: 9))
                .foregroundStyle((6..<19).contains(hour) ? Color.yellow : Color.indigo)
            Text(Self.city(zone))
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(diffHours == 0 ? "Same" : String(format: "%+gh", diffHours))
                .font(.system(size: 9))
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
