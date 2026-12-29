import Foundation

struct TodoItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    var done = false
    var created = Date()
}

/// Quick notes and to-dos, saved in Application Support.
final class NotesStore: ObservableObject {
    @Published var scratchpad: String = "" { didSet { pieces = nil; scheduleSave() } }
    @Published var todos: [TodoItem] = [] { didSet { scheduleSave() } }

    private var pieces: TextPieces?
    /// The scratchpad in blocks, for showing it.
    var scratchpadPieces: TextPieces {
        if let pieces { return pieces }
        let new = TextPieces(scratchpad)
        pieces = new
        return new
    }

    private var saveWork: DispatchWorkItem?
    private var loading = false

    private var url: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("NotchIsland", isDirectory: true)
            .appendingPathComponent("notes.json")
    }

    private struct Saved: Codable {
        var scratchpad: String
        var todos: [TodoItem]
    }

    init() {
        loading = true
        if let url, let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            scratchpad = saved.scratchpad
            todos = saved.todos
        }
        loading = false
    }

    var openTodos: [TodoItem] { todos.filter { !$0.done } }

    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        todos.insert(TodoItem(text: trimmed), at: 0)
    }

    func toggle(_ item: TodoItem) {
        guard let index = todos.firstIndex(where: { $0.id == item.id }) else { return }
        todos[index].done.toggle()
    }

    func remove(_ item: TodoItem) {
        todos.removeAll { $0.id == item.id }
    }

    func clearDone() {
        todos.removeAll(where: \.done)
    }

    /// Writes at most once every half second while typing.
    private func scheduleSave() {
        guard !loading else { return }
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// Writes immediately (used when the app quits, so the last few keystrokes aren't lost).
    func saveNow() {
        saveWork?.cancel()
        saveWork = nil
        save()
    }

    private func save() {
        guard let url else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Saved(scratchpad: scratchpad, todos: todos)) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

/// Minutes of completed Focus sessions per day, and the current streak.
final class FocusStats: ObservableObject {
    @Published private(set) var log: [String: Double] = UserDefaults.standard.dictionary(forKey: "focusLog") as? [String: Double] ?? [:]

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    func record(minutes: Double, on date: Date = Date()) {
        let key = Self.formatter.string(from: date)
        log[key, default: 0] += minutes
        UserDefaults.standard.set(log, forKey: "focusLog")
    }

    var todayMinutes: Int { Int(log[Self.formatter.string(from: Date())] ?? 0) }

    var weekMinutes: Int {
        (0..<7).reduce(0) { total, back in
            let day = Calendar.current.date(byAdding: .day, value: -back, to: Date()) ?? Date()
            return total + Int(log[Self.formatter.string(from: day)] ?? 0)
        }
    }

    /// Consecutive days with focus time, counting back from today (or yesterday).
    var streak: Int {
        var day = Date()
        if (log[Self.formatter.string(from: day)] ?? 0) == 0 {
            day = Calendar.current.date(byAdding: .day, value: -1, to: day) ?? day
        }
        var count = 0
        while (log[Self.formatter.string(from: day)] ?? 0) > 0 {
            count += 1
            day = Calendar.current.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return count
    }
}
