import Foundation

struct LyricLine: Equatable {
    let time: Double
    let text: String
}

/// Fetches lyrics from LRCLIB (lrclib.net), a free, open lyrics database.
/// Looked up when a song starts, only while lyrics are on show, and results are cached.
final class LyricsService: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case synced([LyricLine])
        case plain(String)
        case notFound
    }

    @Published private(set) var state: State = .idle
    /// Seconds this song's words come later (or sooner) than the database says. Remembered for each song.
    @Published private(set) var shift: Double = 0

    private var cache: [String: State] = [:]
    private var currentKey = ""
    private var task: URLSessionDataTask?

    func load(title: String, artist: String, album: String, duration: Double) {
        let key = "\(artist.lowercased())|\(title.lowercased())"
        guard key != currentKey else { return }
        currentKey = key
        shift = Self.shifts[key] ?? 0
        task?.cancel()
        // A film or an episode, not a song: another song of that name has nothing to do with it, and what you
        // watch is nobody's business.
        guard !artist.isEmpty, duration < 1500 else { state = .notFound; return }
        if let cached = cache[key] {
            show(cached)
            return
        }
        state = .loading
        look(key: key, title: title, artist: artist, album: album, duration: duration, tries: 4)
    }

    func clear() {
        task?.cancel()
        currentKey = ""
        state = .idle
    }

    // MARK: Timing

    private static var shifts: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: "lyricShifts") as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "lyricShifts") }
    }

    /// Moves this song's words: positive is later.
    func nudge(by seconds: Double) {
        guard let raw = cache[currentKey], case .synced = raw else { return }
        shift = min(max(((shift + seconds) * 10).rounded() / 10, -15), 15)
        var all = Self.shifts
        all[currentKey] = shift == 0 ? nil : shift
        // Nobody needs hundreds of these.
        while all.count > 300, let any = all.keys.first(where: { $0 != currentKey }) { all[any] = nil }
        Self.shifts = all
        show(raw)
    }

    private func show(_ raw: State) {
        if shift != 0, case .synced(let lines) = raw {
            state = .synced(lines.map { LyricLine(time: $0.time + shift, text: $0.text) })
        } else {
            state = raw
        }
    }

    // MARK: Looking

    /// First the song exactly as the player names it, then the likely names behind that. Without a connection it
    /// tries again a little later instead of remembering that there are no lyrics.
    private func look(key: String, title: String, artist: String, album: String, duration: Double, tries: Int) {
        var exact = [URLQueryItem(name: "artist_name", value: artist), URLQueryItem(name: "track_name", value: title)]
        if !album.isEmpty { exact.append(URLQueryItem(name: "album_name", value: album)) }
        if duration > 0 { exact.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        var steps = [("get", exact)]
        for guess in SongTitle.guesses(title: title, artist: artist) {
            steps.append(("search", [URLQueryItem(name: "artist_name", value: guess.artist), URLQueryItem(name: "track_name", value: guess.title)]))
        }
        run(steps[...], key: key, duration: duration) { [weak self] result in
            guard let self, self.currentKey == key else { return }
            if let result {
                self.cache[key] = result
                return self.show(result)
            }
            self.state = .notFound
            guard tries > 1 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(5 - tries) * 12) { [weak self] in
                guard let self, self.currentKey == key else { return }
                self.look(key: key, title: title, artist: artist, album: album, duration: duration, tries: tries - 1)
            }
        }
    }

    /// Calls back on the main queue: what was found, `.notFound` if nothing was, nil if the database couldn't be reached.
    private func run(_ steps: ArraySlice<(String, [URLQueryItem])>, key: String, duration: Double, then done: @escaping (State?) -> Void) {
        guard let step = steps.first else { return done(.notFound) }
        fetch(path: step.0, items: step.1, duration: duration) { [weak self] result in
            guard let self, self.currentKey == key else { return }
            if result == .notFound { self.run(steps.dropFirst(), key: key, duration: duration, then: done) } else { done(result) }
        }
    }

    private func fetch(path: String, items: [URLQueryItem], duration: Double, completion: @escaping (State?) -> Void) {
        func finish(_ result: State?) { DispatchQueue.main.async { completion(result) } }
        var components = URLComponents(string: "https://lrclib.net/api/\(path)")
        components?.queryItems = items
        guard let url = components?.url else { return finish(.notFound) }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("NotchIsland/" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "12"), forHTTPHeaderField: "User-Agent")

        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if (error as? URLError)?.code == .cancelled { return }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 404 || code == 400 { return finish(.notFound) }
            guard error == nil, code == 200, let data else { return finish(nil) }
            finish(Self.read(data, duration: path == "search" ? duration : 0))
        }
        self.task = task
        task.resume()
    }

    /// Picks the right recording out of an answer. (`duration` 0: any will do.)
    static func read(_ data: Data, duration: Double) -> State {
        let json = try? JSONSerialization.jsonObject(with: data)
        let candidates = (json as? [String: Any]).map { [$0] } ?? json as? [[String: Any]] ?? []
        func with(_ field: String) -> [(words: String, length: Double?)] {
            candidates.compactMap { entry in
                guard let words = entry[field] as? String, !words.isEmpty else { return nil }
                return (words, (entry["duration"] as? NSNumber)?.doubleValue)
            }
        }
        let synced = with("syncedLyrics")
        if let index = SongTitle.closest(synced.map(\.length), to: duration, within: 12) {
            let lines = parse(synced[index].words)
            if !lines.isEmpty { return .synced(lines) }
        }
        let plain = with("plainLyrics")
        if let index = SongTitle.closest(plain.map(\.length), to: duration, within: 90) { return .plain(plain[index].words) }
        return .notFound
    }

    /// Parses LRC text like "[01:23.45] Some words". A tag "[offset:250]" brings the words forward by that many
    /// thousandths of a second.
    static func parse(_ lrc: String) -> [LyricLine] {
        guard let regex = try? NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#) else { return [] }
        var offset = 0.0
        if let range = lrc.range(of: #"\[offset:\s*[+-]?\d+\s*\]"#, options: [.regularExpression, .caseInsensitive]) {
            offset = (Double(lrc[range].filter { $0.isNumber || $0 == "-" }) ?? 0) / 1000
        }
        var lines: [LyricLine] = []
        for raw in lrc.components(separatedBy: .newlines) {
            let ns = raw as NSString
            let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            guard let last = matches.last else { continue }
            let text = ns.substring(from: last.range.location + last.range.length).trimmingCharacters(in: .whitespaces)
            for match in matches {
                let minutes = Double(ns.substring(with: match.range(at: 1))) ?? 0
                let seconds = Double(ns.substring(with: match.range(at: 2)).replacingOccurrences(of: ":", with: ".")) ?? 0
                lines.append(LyricLine(time: max(minutes * 60 + seconds - offset, 0), text: text))
            }
        }
        return lines.sorted { $0.time < $1.time }
    }
}
