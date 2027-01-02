import AppKit

extension MediaController {
    /// Your playlists in Music, if it's running. (Spotify doesn't tell anyone.)
    func readPlaylists() {
        guard current?.source == .music else { return }
        queue.async { [weak self] in
            let (answer, _) = Self.say("get name of every user playlist whose special kind is none", to: .music)
            guard let answer, answer.numberOfItems > 0 else { return }
            let names = (1...answer.numberOfItems).compactMap { answer.atIndex($0)?.stringValue }
            DispatchQueue.main.async { if let self, self.playlists != names { self.playlists = names } }
        }
    }
    func play(playlist name: String) {
        let safe = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        queue.async { _ = Self.say("play user playlist \"\(safe)\"", to: .music) }
    }
    /// The song that's on goes into one of them.
    func add(to playlist: String) {
        let safe = playlist.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        queue.async {
            let (_, error) = Self.say("duplicate current track to user playlist \"\(safe)\"", to: .music)
            Toolbox.shared.say(error == nil ? "text.badge.plus" : "exclamationmark.triangle.fill", error == nil ? "Added to \(playlist)" : "Music didn’t take it. Add the song to your library first", for: error == nil ? 2.4 : 4)
        }
    }
}
