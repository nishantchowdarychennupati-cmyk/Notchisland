import Foundation

/// What was said, by whom, with a line for everything somebody promised to do.
struct MeetingNotes {
    struct Line: Equatable { var mine: Bool; var at: TimeInterval; var text: String }
    var lines: [Line] = []

    /// Both sides in the order they were spoken; one person's sentences stay together.
    var merged: [Line] {
        lines.sorted { $0.at < $1.at }.reduce(into: []) { list, line in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            if let last = list.last, last.mine == line.mine { list[list.count - 1].text += " " + text } else { list.append(Line(mine: line.mine, at: line.at, text: text)) }
        }
    }

    /// Sentences that sound like a task.
    static func tasks(_ text: String) -> [String] {
        let signs = ["i'll ", "i will ", "we'll ", "we will ", "let's ", "can you ", "could you ", "please ", "need to ", "needs to ", "have to ", "has to ", "should ", "action item", "follow up", "by monday", "by tuesday", "by wednesday", "by thursday", "by friday", "by tomorrow", "by next week", "deadline", "don't forget", "make sure"]
        var found: [String] = []
        for sentence in text.replacingOccurrences(of: "’", with: "'").split(whereSeparator: { ".!?\n".contains($0) }) {
            let clean = sentence.trimmingCharacters(in: .whitespacesAndNewlines), low = clean.lowercased() + " "
            guard clean.split(separator: " ").count >= 4, signs.contains(where: { low.contains($0) }), !found.contains(clean) else { continue }
            found.append(clean.prefix(1).uppercased() + clean.dropFirst())
        }
        return Array(found.prefix(12))
    }

    func markdown(title: String, date: String, summary: String? = nil) -> String {
        let lines = merged
        var text = "# \(title)\n\n\(date)\n"
        if let summary, !summary.isEmpty { text += "\n## Summary\n\n\(summary)\n" }
        let tasks = Self.tasks(lines.map(\.text).joined(separator: "\n"))
        if !tasks.isEmpty { text += "\n## To do\n\n" + tasks.map { "- [ ] \($0)" }.joined(separator: "\n") + "\n" }
        text += "\n## What was said\n"
        for line in lines { text += "\n**\(line.mine ? "You" : "Others")** (\(String(format: "%d:%02d", Int(line.at) / 60, Int(line.at) % 60))): \(line.text)\n" }
        return text
    }
}

/// A call about to begin: from the links people put into invitations.
enum MeetingLink {
    static let hosts = ["zoom.us", "zoom.com", "meet.google.com", "teams.microsoft.com", "teams.live.com", "facetime.apple.com", "webex.com", "whereby.com", "meet.jit.si", "gotomeeting.com", "chime.aws", "around.co", "discord.gg", "app.slack.com"]
    static func isMeeting(_ url: URL) -> Bool { url.host.map { host in hosts.contains { host == $0 || host.hasSuffix("." + $0) } } ?? false }
    static func name(_ url: URL) -> String {
        let host = url.host ?? ""
        for (part, name) in [("zoom", "Zoom"), ("meet.google", "Google Meet"), ("teams", "Teams"), ("facetime", "FaceTime"), ("webex", "Webex"), ("slack", "Slack"), ("discord", "Discord"), ("jit.si", "Jitsi")] where host.contains(part) { return name }
        return "the call"
    }
}
