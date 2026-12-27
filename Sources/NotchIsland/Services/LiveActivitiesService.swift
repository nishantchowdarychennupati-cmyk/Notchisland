import Foundation

/// Live sports scores (ESPN's public scoreboards) and live flight tracking (adsb.lol, free and open).
/// Battery: checks every minute only while your team is playing or a flight is being tracked,
/// otherwise every 15 minutes, and not at all when switched off.
final class LiveActivitiesService: ObservableObject {
    struct Team: Equatable {
        var abbreviation: String
        var name: String
        var score: String
    }

    struct Game: Equatable, Identifiable {
        var id: String
        var home: Team
        var away: Team
        var detail: String
        var state: String   // "pre", "in", "post"
        var date: Date?

        var isLive: Bool { state == "in" }
    }

    struct Flight: Equatable {
        var callsign: String
        var altitudeFeet: Int?
        var speedKnots: Int?
        var onGround: Bool
        var route: String?
        var latitude: Double
        var longitude: Double
    }

    @Published private(set) var game: Game?
    @Published private(set) var flight: Flight?
    @Published private(set) var flightStatus = ""

    /// (summary text) when your team's score changes.
    var onScoreChange: ((String) -> Void)?

    private let prefs: Preferences
    private var timer: Timer?
    private var lastScore = "", lastGame = ""

    init(prefs: Preferences) {
        self.prefs = prefs
    }

    var isActive: Bool { prefs.sportsEnabled || !prefs.flightNumber.trimmingCharacters(in: .whitespaces).isEmpty }

    func restart() {
        timer?.invalidate()
        timer = nil
        guard isActive else {
            game = nil
            flight = nil
            return
        }
        refresh()
        schedule()
    }

    private var scheduledBusy = false
    private var isBusy: Bool { (game?.isLive ?? false) || flight != nil }

    /// The answer arrives after the next look was planned. If a match turns out to be on (or over), plan again.
    private func pace() {
        if timer != nil, isBusy != scheduledBusy { schedule() }
    }

    private func schedule() {
        timer?.invalidate()
        let busy = isBusy
        scheduledBusy = busy
        let t = Timer(timeInterval: busy ? 60 : 900, repeats: false) { [weak self] _ in
            self?.refresh()
            self?.schedule()
        }
        t.tolerance = busy ? 15 : 120
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        if prefs.sportsEnabled { fetchScores() } else { game = nil }
        let number = prefs.flightNumber.trimmingCharacters(in: .whitespaces)
        if number.isEmpty { flight = nil; flightStatus = "" } else { fetchFlight(number) }
    }

    // MARK: Sports

    private func fetchScores() {
        guard let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/\(prefs.sportsLeague.path)/scoreboard") else { return }
        let wanted = prefs.sportsTeam.trimmingCharacters(in: .whitespaces).lowercased()
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self, let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let events = json["events"] as? [[String: Any]] else { return }
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            var games: [Game] = []
            for event in events {
                guard let competition = (event["competitions"] as? [[String: Any]])?.first,
                      let competitors = competition["competitors"] as? [[String: Any]] else { continue }
                func side(_ side: String) -> Team? {
                    guard let c = competitors.first(where: { ($0["homeAway"] as? String) == side }),
                          let t = c["team"] as? [String: Any] else { return nil }
                    return Team(abbreviation: t["abbreviation"] as? String ?? "?",
                                name: t["displayName"] as? String ?? "",
                                score: c["score"] as? String ?? "")
                }
                guard let home = side("home"), let away = side("away") else { continue }
                let status = (event["status"] as? [String: Any])?["type"] as? [String: Any]
                let dateString = (event["date"] as? String ?? "").replacingOccurrences(of: "Z", with: ":00Z")
                games.append(Game(id: event["id"] as? String ?? UUID().uuidString, home: home, away: away,
                                  detail: status?["shortDetail"] as? String ?? "",
                                  state: status?["state"] as? String ?? "pre",
                                  date: iso.date(from: dateString) ?? iso.date(from: event["date"] as? String ?? "")))
            }
            let mine = games.filter { g in
                wanted.isEmpty || [g.home.abbreviation, g.home.name, g.away.abbreviation, g.away.name]
                    .contains { $0.lowercased().contains(wanted) }
            }
            let pick = mine.first(where: \.isLive) ?? mine.first(where: { $0.state == "pre" }) ?? mine.first
            DispatchQueue.main.async {
                guard self.prefs.sportsEnabled else { return }
                if self.game != pick { self.game = pick }
                self.pace()
                if let pick, pick.isLive {
                    let summary = "\(pick.away.abbreviation) \(pick.away.score) – \(pick.home.score) \(pick.home.abbreviation)"
                    if self.lastGame == pick.id, summary != self.lastScore { self.onScoreChange?(summary) }
                    (self.lastScore, self.lastGame) = (summary, pick.id)
                }
            }
        }.resume()
    }

    // MARK: Flights

    /// "AA100" → "AAL100" for common airlines (live tracking uses ICAO callsigns).
    static func callsign(for flightNumber: String) -> String {
        let raw = flightNumber.uppercased().replacingOccurrences(of: " ", with: "")
        let map = ["AA": "AAL", "UA": "UAL", "DL": "DAL", "WN": "SWA", "B6": "JBU", "AS": "ASA", "F9": "FFT", "NK": "NKS",
                   "BA": "BAW", "VS": "VIR", "LH": "DLH", "AF": "AFR", "KL": "KLM", "IB": "IBE", "EK": "UAE", "QR": "QTR",
                   "EY": "ETD", "TK": "THY", "SQ": "SIA", "CX": "CPA", "QF": "QFA", "NH": "ANA", "JL": "JAL", "AC": "ACA",
                   "AI": "AIC", "6E": "IGO", "UK": "VTI", "SG": "SEJ", "IX": "AXB", "QP": "AKJ", "LX": "SWR", "OS": "AUA",
                   "SK": "SAS", "AY": "FIN", "EI": "EIN", "FR": "RYR", "U2": "EZY", "W6": "WZZ", "KE": "KAL", "OZ": "AAR",
                   "CA": "CCA", "MU": "CES", "CZ": "CSN", "MH": "MAS", "TG": "THA", "GA": "GIA", "PR": "PAL", "NZ": "ANZ",
                   "VA": "VOZ", "LA": "LAN", "AV": "AVA", "CM": "CMP", "AM": "AMX", "ET": "ETH", "SA": "SAA", "MS": "MSR"]
        for (iata, icao) in map where raw.hasPrefix(iata) {
            let rest = raw.dropFirst(iata.count)
            if let first = rest.first, first.isNumber { return icao + rest }
        }
        return raw
    }

    private func fetchFlight(_ number: String) {
        let callsign = Self.callsign(for: number)
        guard let url = URL(string: "https://api.adsb.lol/v2/callsign/\(callsign)") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self else { return }
            guard let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let aircraft = (json["ac"] as? [[String: Any]])?.first,
                  let lat = (aircraft["lat"] as? NSNumber)?.doubleValue,
                  let lon = (aircraft["lon"] as? NSNumber)?.doubleValue
            else {
                // (Without an answer at all, what was known still stands.)
                guard data != nil else { return }
                DispatchQueue.main.async {
                    if self.flight != nil { self.flight = nil }
                    self.flightStatus = "\(callsign) isn't in the air right now."
                    self.pace()
                }
                return
            }
            let onGround = (aircraft["alt_baro"] as? String) == "ground"
            let flight = Flight(
                callsign: callsign,
                altitudeFeet: (aircraft["alt_baro"] as? NSNumber)?.intValue,
                speedKnots: (aircraft["gs"] as? NSNumber).map { Int($0.doubleValue.rounded()) },
                onGround: onGround, route: nil, latitude: lat, longitude: lon
            )
            DispatchQueue.main.async {
                // The route of this flight, not of the one followed before it.
                var flight = flight
                if self.flight?.callsign == callsign { flight.route = self.flight?.route }
                self.flight = flight
                self.flightStatus = ""
                self.pace()
                if flight.route == nil { self.fetchRoute(callsign: callsign, lat: lat, lon: lon) }
            }
        }.resume()
    }

    private func fetchRoute(callsign: String, lat: Double, lon: Double) {
        guard let url = URL(string: "https://api.adsb.lol/api/0/routeset") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["planes": [["callsign": callsign, "lat": lat, "lng": lon]]])
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let data, let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let codes = list.first?["_airport_codes_iata"] as? String, !codes.isEmpty, codes != "unknown"
            else { return }
            DispatchQueue.main.async { self?.flight?.route = codes.replacingOccurrences(of: "-", with: " → ") }
        }.resume()
    }
}
