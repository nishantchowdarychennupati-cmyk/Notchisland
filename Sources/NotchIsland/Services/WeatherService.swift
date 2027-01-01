import CoreLocation
import Foundation
import SwiftUI

/// Current conditions and an hourly forecast from Open-Meteo (free, no account or key).
/// Uses your location if you allow it, otherwise a city you type in Settings.
/// Battery: refreshes every 30 minutes (with generous timer tolerance), not continuously.
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    struct Current: Equatable {
        var temperature: Double
        var code: Int
        var isDay: Bool
        var high: Double
        var low: Double
        var wind: Double
        var humidity: Int?
    }

    struct Hour: Identifiable, Equatable {
        var date: Date
        var temperature: Double
        var code: Int
        var isDay: Bool
        var wind = 0.0
        var windFrom = 0.0
        var id: Date { date }
    }

    struct Day: Identifiable, Equatable {
        var date: Date
        var code: Int
        var high: Double
        var low: Double
        var id: Date { date }
    }

    enum Status: Equatable {
        case idle, loading, ready, needsLocation, failed(String)
    }

    @Published private(set) var current: Current?
    @Published private(set) var hours: [Hour] = []
    @Published private(set) var days: [Day] = []
    @Published private(set) var place = ""
    @Published private(set) var status: Status = .idle
    @Published private(set) var updated: Date?
    /// Rain (mm) for each quarter of an hour ahead.
    @Published private(set) var rainAhead: [(start: Date, amount: Double)] = []
    /// It's dry now and about to rain: minutes until it starts.
    var onRainSoon: ((Int) -> Void)?
    private var rainWarnedAt = Date.distantPast

    /// "Rain in about 25 min", or nil if it's dry for the next two hours (or raining already).
    var rainText: String? { minutesToRain.map { "Rain in about \($0) min" } }

    private var minutesToRain: Int? {
        let ahead = rainAhead.filter { $0.start.timeIntervalSinceNow > -900 }
        guard let now = ahead.first, now.amount < 0.1, let wet = ahead.first(where: { $0.amount >= 0.2 }) else { return nil }
        let minutes = Int(wet.start.timeIntervalSinceNow / 60)
        return minutes > 2 && minutes <= 120 ? max(minutes / 5 * 5, 5) : nil
    }

    private let prefs: Preferences
    private let location = CLLocationManager()
    private var timer: Timer?
    /// Where the forecast is for.
    private(set) var coordinate: CLLocationCoordinate2D?
    private var isActive = false
    private var retry: DispatchWorkItem?
    private var failures = 0

    /// Just after waking up there's often no network yet. Tries again soon instead of in half an hour.
    private func tryLater() {
        failures += 1
        retry?.cancel()
        guard failures <= 6 else { return }
        let work = DispatchWorkItem { [weak self] in if self?.isActive == true { self?.refresh() } }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + min(Double(failures * failures) * 10, 180), execute: work)
    }

    init(prefs: Preferences) {
        self.prefs = prefs
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// Turns periodic updates on or off (off when no weather is shown anywhere).
    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        timer?.invalidate()
        timer = nil
        guard active else { return }
        refresh()
        let t = Timer(timeInterval: 30 * 60, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 5 * 60
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Re-reads location/city and fetches fresh weather.
    func refresh() {
        if prefs.weatherUseLocation {
            let auth = location.authorizationStatus
            if auth == .notDetermined {
                location.requestWhenInUseAuthorization()
            } else if auth == .denied || auth == .restricted {
                if prefs.weatherCity.isEmpty { status = .needsLocation } else { lookUpCity() }
            } else {
                location.requestLocation()
            }
        } else if !prefs.weatherCity.isEmpty {
            lookUpCity()
        } else {
            status = .needsLocation
        }
    }

    /// "Use My Location": from now on, not just this once. (Said no before? Then macOS won't ask again, and the way
    /// there is System Settings.)
    func requestLocationAccess() {
        if !prefs.weatherUseLocation { prefs.weatherUseLocation = true }
        switch location.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: refresh()
        default: PermissionCenter.shared.ask(.location)
        }
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if prefs.weatherUseLocation && isActive { refresh() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        coordinate = loc.coordinate
        fetch(loc.coordinate)
        CLGeocoder().reverseGeocodeLocation(loc) { [weak self] marks, _ in
            let name = marks?.first?.locality ?? marks?.first?.name ?? ""
            DispatchQueue.main.async { self?.place = name }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if !prefs.weatherCity.isEmpty { lookUpCity() } else if current == nil { status = .needsLocation }
    }

    // MARK: Networking

    private func lookUpCity() {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        components?.queryItems = [URLQueryItem(name: "name", value: prefs.weatherCity), URLQueryItem(name: "count", value: "1")]
        guard let url = components?.url else { return }
        if current == nil { status = .loading }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, error in
            guard let self else { return }
            if error != nil {
                return DispatchQueue.main.async {
                    if self.current == nil { self.status = .failed("No connection right now.") }
                    self.tryLater()
                }
            }
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let first = (json["results"] as? [[String: Any]])?.first,
                  let lat = first["latitude"] as? Double, let lon = first["longitude"] as? Double
            else {
                DispatchQueue.main.async { self.status = .failed("Couldn't find “\(self.prefs.weatherCity)”.") }
                return
            }
            let name = first["name"] as? String ?? self.prefs.weatherCity
            DispatchQueue.main.async {
                self.place = name
                self.fetch(CLLocationCoordinate2D(latitude: lat, longitude: lon))
            }
        }.resume()
    }

    private func fetch(_ coordinate: CLLocationCoordinate2D) {
        self.coordinate = coordinate
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.3f", coordinate.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.3f", coordinate.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day,relative_humidity_2m,wind_speed_10m"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day,wind_speed_10m,wind_direction_10m"),
            URLQueryItem(name: "minutely_15", value: "precipitation"),
            URLQueryItem(name: "forecast_minutely_15", value: "9"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,weather_code"),
            URLQueryItem(name: "forecast_days", value: "7"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "temperature_unit", value: prefs.weatherUnit == .fahrenheit ? "fahrenheit" : "celsius"),
            URLQueryItem(name: "wind_speed_unit", value: prefs.weatherUnit == .fahrenheit ? "mph" : "kmh")
        ]
        guard let url = components?.url else { return }
        if current == nil { status = .loading }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, error in
            guard let self else { return }
            guard let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let cur = json["current"] as? [String: Any]
            else {
                DispatchQueue.main.async {
                    if self.current == nil { self.status = .failed(error?.localizedDescription ?? "Weather is unavailable.") }
                    self.tryLater()
                }
                return
            }
            let offset = json["utc_offset_seconds"] as? Int ?? 0
            let daily = json["daily"] as? [String: Any]
            let current = Current(
                temperature: Self.number(cur["temperature_2m"]),
                code: Int(Self.number(cur["weather_code"])),
                isDay: Self.number(cur["is_day"]) == 1,
                high: Self.number((daily?["temperature_2m_max"] as? [Any])?.first),
                low: Self.number((daily?["temperature_2m_min"] as? [Any])?.first),
                wind: Self.number(cur["wind_speed_10m"]),
                humidity: (cur["relative_humidity_2m"] as? NSNumber)?.intValue
            )
            var hours: [Hour] = []
            if let hourly = json["hourly"] as? [String: Any],
               let times = hourly["time"] as? [String],
               let temps = hourly["temperature_2m"] as? [Any],
               let codes = hourly["weather_code"] as? [Any],
               let days = hourly["is_day"] as? [Any] {
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.timeZone = TimeZone(secondsFromGMT: offset)
                let now = Date().addingTimeInterval(-3600)
                for i in times.indices where i < temps.count && i < codes.count && i < days.count {
                    guard let date = formatter.date(from: times[i]), date >= now else { continue }
                    hours.append(Hour(date: date, temperature: Self.number(temps[i]), code: Int(Self.number(codes[i])),
                                      isDay: Self.number(days[i]) == 1, wind: Self.number((hourly["wind_speed_10m"] as? [Any])?.dropFirst(i).first),
                                      windFrom: Self.number((hourly["wind_direction_10m"] as? [Any])?.dropFirst(i).first)))
                    if hours.count >= 8 { break }
                }
            }
            var week: [Day] = []
            if let daily, let dates = daily["time"] as? [String], let highs = daily["temperature_2m_max"] as? [Any],
               let lows = daily["temperature_2m_min"] as? [Any], let codes = daily["weather_code"] as? [Any] {
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyy-MM-dd"
                formatter.locale = Locale(identifier: "en_US_POSIX")
                for i in dates.indices where i < highs.count && i < lows.count && i < codes.count {
                    if let date = formatter.date(from: dates[i]) { week.append(Day(date: date, code: Int(Self.number(codes[i])), high: Self.number(highs[i]), low: Self.number(lows[i]))) }
                }
            }
            var rain: [(start: Date, amount: Double)] = []
            if let quarters = json["minutely_15"] as? [String: Any], let times = quarters["time"] as? [String],
               let amounts = quarters["precipitation"] as? [Any] {
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.timeZone = TimeZone(secondsFromGMT: offset)
                for (time, amount) in zip(times, amounts) {
                    if let date = formatter.date(from: time) { rain.append((date, Self.number(amount))) }
                }
            }
            DispatchQueue.main.async {
                self.failures = 0
                self.rainAhead = rain
                if let minutes = self.minutesToRain, minutes <= 45, Date().timeIntervalSince(self.rainWarnedAt) > 3 * 3600 {
                    self.rainWarnedAt = Date()
                    self.onRainSoon?(minutes)
                }
                self.current = current
                self.hours = hours
                self.days = week
                self.updated = Date()
                self.status = .ready
            }
        }.resume()
    }

    private static func number(_ value: Any?) -> Double {
        (value as? NSNumber)?.doubleValue ?? 0
    }

    // MARK: Presentation

    func formatted(_ value: Double) -> String { "\(Int(value.rounded()))°" }

    /// All the pictures there are for the weather.
    static let symbols = ["sun.max.fill", "moon.stars.fill", "cloud.sun.fill", "cloud.moon.fill", "cloud.fill", "cloud.fog.fill", "cloud.drizzle.fill",
                          "cloud.rain.fill", "cloud.heavyrain.fill", "cloud.snow.fill", "cloud.bolt.rain.fill"]

    /// SF Symbol for a WMO weather code.
    static func symbol(code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 66, 80, 81: return "cloud.rain.fill"
        case 65, 67, 82: return "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func describe(code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly Clear"
        case 2: return "Partly Cloudy"
        case 3: return "Cloudy"
        case 45, 48: return "Fog"
        case 51, 53, 55: return "Drizzle"
        case 56, 57: return "Freezing Drizzle"
        case 61, 63: return "Rain"
        case 65: return "Heavy Rain"
        case 66, 67: return "Freezing Rain"
        case 71, 73, 75, 77: return "Snow"
        case 80, 81, 82: return "Showers"
        case 85, 86: return "Snow Showers"
        case 95, 96, 99: return "Thunderstorm"
        default: return "—"
        }
    }
}

