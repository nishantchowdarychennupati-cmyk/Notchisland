import Foundation

/// Finds the song behind what a player calls it. Videos say "Artist - Song (Official Video) [4K]" by "ArtistVEVO";
/// lyrics are filed under the plain names.
enum SongTitle {
    struct Guess: Equatable {
        var title: String
        var artist: String
    }

    private static let noise = ["official", "video", "audio", "lyric", "visuali", "remaster", "hd", "4k", "hq", "mv", "m/v", "explicit", "feat", "ft", "with lyrics", "full song", "music video"]

    private static func isNoise(_ text: String) -> Bool {
        let words = text.lowercased().split { !($0.isLetter || $0.isNumber || $0 == "/") }.map(String.init)
        return noise.contains { sign in
            // Short signs only as whole words: "hd" isn't in "birthday".
            if sign.contains(" ") { return text.lowercased().contains(sign) }
            return sign.count <= 4 ? words.contains(sign) : words.contains { $0.hasPrefix(sign) }
        }
    }

    static func clean(title: String) -> String {
        var text = title
        for pattern in [#"\([^()]*\)"#, #"\[[^\[\]]*\]"#, #"【[^】]*】"#] {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
                if let range = Range(match.range, in: text), isNoise(String(text[range])) { text.removeSubrange(range) }
            }
        }
        // "Song - Remastered 2011", "Song | Official Video"
        for divider in [" - ", " – ", " | "] {
            let parts = text.components(separatedBy: divider)
            if parts.count > 1, let last = parts.last, isNoise(last) { text = parts.dropLast().joined(separator: divider) }
        }
        // "Song ft. Someone"
        if let range = text.range(of: #"\s(feat\.?|ft\.?)\s.*$"#, options: [.regularExpression, .caseInsensitive]) { text.removeSubrange(range) }
        text = text.split(separator: " ").joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " -–|\"“”"))
        return text.isEmpty ? title : text
    }

    static func clean(artist: String) -> String {
        var text = artist
        for tail in [" - Topic", "VEVO", " Official"] where text.count > tail.count && text.lowercased().hasSuffix(tail.lowercased()) { text = String(text.dropLast(tail.count)) }
        text = text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? artist : text
    }

    /// The names to look under, the likeliest first.
    static func guesses(title: String, artist: String) -> [Guess] {
        let song = clean(title: title), by = clean(artist: artist)
        var list: [Guess] = []
        func add(_ title: String, _ artist: String) {
            let guess = Guess(title: title.trimmingCharacters(in: .whitespaces), artist: artist.trimmingCharacters(in: .whitespaces))
            if !guess.title.isEmpty, !guess.artist.isEmpty, !list.contains(guess) { list.append(guess) }
        }
        for divider in [" - ", " – "] {
            let parts = song.components(separatedBy: divider)
            if parts.count == 2 { add(parts[1], parts[0]) }
        }
        add(song, by)
        return Array(list.prefix(3))
    }

    /// The recording that is this one: the words of a longer or shorter version run away from the music.
    /// `lengths` in the order found; nil for a length that isn't known.
    static func closest(_ lengths: [Double?], to duration: Double, within tolerance: Double) -> Int? {
        guard duration > 0 else { return lengths.isEmpty ? nil : 0 }
        let near = lengths.enumerated().compactMap { index, length in length.map { (index, abs($0 - duration)) } }.filter { $0.1 <= tolerance }
        return near.min { $0.1 < $1.1 }?.0
    }
}
