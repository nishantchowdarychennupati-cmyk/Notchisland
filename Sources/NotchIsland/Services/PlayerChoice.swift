import Foundation

/// Which of several players the island shows.
enum PlayerChoice {
    struct Player: Equatable {
        var id: String
        var isPlaying: Bool
        /// When it was last heard, if it has been.
        var heard: Date?
        /// Still open, but macOS now only talks about another player.
        var isAside = false
    }

    /// `players` in order of preference. The one you picked yourself comes first. Then the one on show stays while it
    /// plays, so two don't take turns. With all of them paused it's still the one heard last: another app that merely
    /// happens to be open has no business here, and the play button would start the wrong one.
    static func pick(_ all: [Player], showing: String?, picked: String? = nil) -> String? {
        if let picked, all.contains(where: { $0.id == picked }) { return picked }
        let known = all.filter { !$0.isAside }
        let players = known.isEmpty ? all : known
        if let same = players.first(where: { $0.isPlaying && $0.id == showing }) { return same.id }
        if let other = players.first(where: \.isPlaying) { return other.id }
        let heard = players.filter { $0.heard != nil }
        if let last = heard.max(by: { ($0.heard ?? .distantPast) < ($1.heard ?? .distantPast) }) { return last.id }
        return (players.first { $0.id == showing } ?? players.first)?.id
    }

    /// Whether your own pick still holds. It does until its player has gone, or has been silent for five minutes while
    /// another one plays.
    static func holds(_ picked: String, since: Date, among players: [Player], now: Date = Date()) -> Bool {
        guard let mine = players.first(where: { $0.id == picked }) else { return false }
        if mine.isPlaying || !players.contains(where: { $0.isPlaying && $0.id != picked }) { return true }
        return now.timeIntervalSince(max(since, mine.heard ?? .distantPast)) < 300
    }
}
