import Foundation

/// A stretch of time spent on a project.
struct WorkSpan: Codable, Equatable, Identifiable {
    var id = UUID()
    var project: String
    var start: Date
    var end: Date
    var seconds: TimeInterval { max(end.timeIntervalSince(start), 0) }
}

struct Expense: Codable, Equatable, Identifiable {
    var id = UUID()
    var project: String
    var what: String
    var amount: Double
    var date: Date
}

enum HoursLog {
    static func total(_ spans: [WorkSpan], _ project: String? = nil, since: Date = .distantPast) -> TimeInterval {
        spans.reduce(0) { $1.end > since && (project == nil || $1.project == project) ? $0 + $1.end.timeIntervalSince(max($1.start, since)) : $0 }
    }

    /// 1:05
    static func clock(_ seconds: TimeInterval) -> String { String(format: "%d:%02d", Int(seconds) / 3600, Int(seconds) / 60 % 60) }

    /// One line for each stretch, and each expense, ready for Numbers or Excel.
    static func csv(_ spans: [WorkSpan], _ expenses: [Expense], rate: [String: Double], calendar: Calendar = .current) -> String {
        func field(_ text: String) -> String {
            // (A name that starts like a formula would be worked out by Excel.)
            let safe = text.first.map { "=+-@".contains($0) } == true ? "'" + text : text
            return safe.contains(where: { ",\"\n\r".contains($0) }) ? "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : safe
        }
        let day = DateFormatter(), time = DateFormatter()
        for format in [day, time] { format.locale = Locale(identifier: "en_US_POSIX"); format.timeZone = calendar.timeZone }
        day.dateFormat = "yyyy-MM-dd"
        time.dateFormat = "HH:mm"
        func number(_ value: Double) -> String { String(format: "%.2f", value) }
        var lines = ["Date,Project,From,To,Hours,Amount,Note"]
        let rows = spans.map { span in (span.start, [day.string(from: span.start), field(span.project), time.string(from: span.start), time.string(from: span.end), number(span.seconds / 3600),
                                                     (rate[span.project] ?? 0) > 0 ? number(span.seconds / 3600 * rate[span.project]!) : "", ""]) }
            + expenses.map { ($0.date, [day.string(from: $0.date), field($0.project), "", "", "", number($0.amount), field($0.what)]) }
        lines += rows.sorted { $0.0 < $1.0 }.map { $0.1.joined(separator: ",") }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// "12.50 train to Leeds" or "coffee 3,80"
    static func expense(_ typed: String) -> (amount: Double, what: String)? {
        let words = typed.split(separator: " ").map(String.init)
        for (i, word) in words.enumerated() where i == 0 || i == words.count - 1 {
            let bare = word.trimmingCharacters(in: CharacterSet(charactersIn: "$€£¥₹")).replacingOccurrences(of: ",", with: ".")
            if let amount = Double(bare), amount > 0, amount < 1e9 { return (amount, words.enumerated().filter { $0.offset != i }.map(\.element).joined(separator: " ")) }
        }
        return nil
    }
}

/// Something you want to do every day: eight glasses of water, one walk.
struct Habit: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var symbol: String
    var goal: Int
    /// How often, by day ("2027-01-02").
    var days: [String: Int] = [:]

    static func key(_ date: Date, _ calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
    func count(_ date: Date) -> Int { days[Self.key(date)] ?? 0 }
    func isDone(_ date: Date) -> Bool { count(date) >= max(goal, 1) }

    /// Days in a row up to today. Today only counts once it's done, but doesn't break the row before that.
    func streak(_ today: Date, _ calendar: Calendar = .current) -> Int {
        var day = today, count = isDone(today) ? 1 : 0
        while let before = calendar.date(byAdding: .day, value: -1, to: day), count < 4000 {
            day = before
            guard isDone(day) else { break }
            count += 1
        }
        return count
    }

    mutating func add(_ amount: Int, _ date: Date) {
        let key = Self.key(date), new = max((days[key] ?? 0) + amount, 0)
        days[key] = new == 0 ? nil : new
        // (Two years are plenty.)
        if days.count > 800, let first = days.keys.min() { days[first] = nil }
    }
}
