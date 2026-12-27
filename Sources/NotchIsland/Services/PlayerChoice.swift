import Foundation

/// Which of several players the island shows.
enum PlayerChoice {
    struct Player: Equatable {
        var id: String
        var isPlaying: Bool
        /// When it was last heard, if it has been.
        var heard: Date?
    }

    /// `players` in order of preference. The one on show stays while it plays, so two don't take turns. With all of
    /// them paused it's still the one heard last: another app that merely happens to be open has no business here,
    /// and the play button would start the wrong one.
    static func pick(_ players: [Player], showing: String?) -> String? {
        if let same = players.first(where: { $0.isPlaying && $0.id == showing }) { return same.id }
        if let other = players.first(where: \.isPlaying) { return other.id }
        let heard = players.filter { $0.heard != nil }
        if let last = heard.max(by: { ($0.heard ?? .distantPast) < ($1.heard ?? .distantPast) }) { return last.id }
        return (players.first { $0.id == showing } ?? players.first)?.id
    }
}
