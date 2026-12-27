import AppKit
import EventKit

/// One calendar event, copied out of EventKit so views can redraw without touching the calendar database.
struct AgendaEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let color: NSColor
    /// A video-call link found in the event.
    let link: URL?
    let location: String

    func isNow(at date: Date) -> Bool { start <= date && end > date }
}

struct AgendaReminder: Identifiable, Equatable {
    let id: String
    let title: String
    let due: Date?
    let color: NSColor
}

/// Upcoming events and reminders. Refreshes on EventKit change notifications plus a relaxed minute timer.
///
/// Searching the calendar can take a while with a few accounts set up, so it happens on its own queue.
/// (On the main thread it made the island hesitate as the Agenda opened, and hiccup once a minute.)
final class CalendarService: ObservableObject {
    @Published private(set) var upcoming: [AgendaEvent] = []
    /// Today's all-day events (birthdays, holidays, trips).
    @Published private(set) var allDay: [AgendaEvent] = []
    /// The coming week, for the desk display.
    @Published private(set) var week: [AgendaEvent] = []
    @Published private(set) var reminders: [AgendaReminder] = []
    @Published private(set) var eventStatus: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var reminderStatus: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .reminder)

    /// The day picked in the month view (nil: whatever comes next).
    @Published private(set) var selectedDay: Date?
    @Published private(set) var dayEvents: [AgendaEvent] = []
    /// Days with something in them, for the dots in the month view.
    @Published private(set) var busyDays: Set<Date> = []
    private var shownMonth: DateInterval?

    /// (event, minutes until start)
    var onEventSoon: ((AgendaEvent, Int) -> Void)?

    private let prefs: Preferences
    private let store = EKEventStore()
    private let queue = DispatchQueue(label: "notchisland.calendar", qos: .userInitiated)
    private var reminderObjects: [String: EKReminder] = [:]
    private var notified = Set<String>()
    private var timer: Timer?

    var hasAccess: Bool { eventStatus == .fullAccess }
    var needsPermission: Bool { eventStatus == .notDetermined }
    var isDenied: Bool { eventStatus == .denied || eventStatus == .restricted || eventStatus == .writeOnly }
    var hasReminderAccess: Bool { reminderStatus == .fullAccess }
    var reminderDenied: Bool { reminderStatus == .denied || reminderStatus == .restricted || reminderStatus == .writeOnly }

    init(prefs: Preferences) {
        self.prefs = prefs
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.reload()
        }
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.reload() }
        t.tolerance = 15
        RunLoop.main.add(t, forMode: .common)
        timer = t
        reload()
    }

    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async { self?.reload() }
        }
    }

    func requestReminderAccess() {
        store.requestFullAccessToReminders { [weak self] _, _ in
            DispatchQueue.main.async { self?.reload() }
        }
    }

    func reload() {
        let newEvent = EKEventStore.authorizationStatus(for: .event)
        if newEvent != eventStatus {
            eventStatus = newEvent
            // A store opened before access was given stays empty until it's reset.
            if newEvent == .fullAccess { store.reset() }
        }
        let newReminder = EKEventStore.authorizationStatus(for: .reminder)
        if newReminder != reminderStatus {
            reminderStatus = newReminder
            if newReminder == .fullAccess { store.reset() }
        }

        let now = Date()
        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: 7, to: startOfToday) ?? now.addingTimeInterval(86_400)

        if hasAccess {
            queue.async { [weak self] in
                guard let self else { return }
                let predicate = self.store.predicateForEvents(withStart: startOfToday, end: end, calendars: nil)
                let found = self.store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
                let soon = cal.date(byAdding: .day, value: 2, to: startOfToday) ?? end
                let timed = found.filter { !$0.isAllDay && $0.endDate > now && $0.startDate < soon }.prefix(8).map(Self.copy)
                let week = found.filter { !$0.isAllDay && $0.endDate > now }.prefix(40).map(Self.copy)
                let whole = found.filter { $0.isAllDay && $0.startDate <= now && $0.endDate > now }.prefix(4).map(Self.copy)
                DispatchQueue.main.async {
                    if self.upcoming != timed { self.upcoming = timed }
                    if self.week != week { self.week = week }
                    if self.allDay != whole { self.allDay = whole }
                    self.checkAlerts()
                    if let month = self.shownMonth { self.show(month: month) }
                }
            }
        } else {
            if !upcoming.isEmpty { upcoming = [] }
            if !allDay.isEmpty { allDay = [] }
            if !week.isEmpty { week = [] }
        }

        if hasReminderAccess && prefs.showReminders {
            let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: cal.date(byAdding: .day, value: 2, to: startOfToday) ?? end, calendars: nil)
            store.fetchReminders(matching: predicate) { [weak self] result in
                let sorted = (result ?? []).sorted {
                    ($0.dueDateComponents?.date ?? .distantFuture) < ($1.dueDateComponents?.date ?? .distantFuture)
                }.prefix(8)
                let items = sorted.map {
                    AgendaReminder(id: $0.calendarItemIdentifier, title: $0.title ?? "Reminder", due: $0.dueDateComponents?.date,
                                   color: $0.calendar?.color ?? .systemOrange)
                }
                let objects = Dictionary(sorted.map { ($0.calendarItemIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.reminderObjects = objects
                    if self.reminders != items { self.reminders = items }
                }
            }
        } else if !reminders.isEmpty {
            reminders = []
        }
    }

    /// Shows one day's events (or goes back to what's next).
    func select(day: Date?) {
        selectedDay = day
        dayEvents = []
        guard let day, hasAccess else { return }
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        queue.async { [weak self] in
            guard let self else { return }
            let found = self.store.events(matching: self.store.predicateForEvents(withStart: start, end: end, calendars: nil))
                .sorted { $0.startDate < $1.startDate }
            // All-day events first.
            let list = (found.filter(\.isAllDay) + found.filter { !$0.isAllDay }).prefix(12).map(Self.copy)
            DispatchQueue.main.async { if self.selectedDay == day { self.dayEvents = list } }
        }
    }

    /// Finds the days with events in a month.
    func show(month: DateInterval) {
        shownMonth = month
        guard hasAccess else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let cal = Calendar.current
            var days = Set<Date>()
            for event in self.store.events(matching: self.store.predicateForEvents(withStart: month.start, end: month.end, calendars: nil)) {
                days.insert(cal.startOfDay(for: max(event.startDate, month.start)))
            }
            DispatchQueue.main.async { if self.shownMonth == month, self.busyDays != days { self.busyDays = days } }
        }
    }

    /// Adds to your default list. Calls back with what went wrong, or nil.
    func addReminder(title: String, due: Date?, done: @escaping (String?) -> Void) {
        store.requestFullAccessToReminders { [weak self] granted, _ in
            guard let self else { return }
            guard granted, let list = self.store.defaultCalendarForNewReminders() else {
                return DispatchQueue.main.async { done("NotchIsland can’t add reminders yet") }
            }
            let reminder = EKReminder(eventStore: self.store)
            reminder.title = title
            reminder.calendar = list
            if let due {
                reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
                reminder.addAlarm(EKAlarm(absoluteDate: due))
            }
            let worked = (try? self.store.save(reminder, commit: true)) != nil
            DispatchQueue.main.async {
                self.reload()
                done(worked ? nil : "The reminder couldn’t be saved")
            }
        }
    }

    func addEvent(title: String, start: Date, minutes: Int, done: @escaping (String?) -> Void) {
        store.requestFullAccessToEvents { [weak self] granted, _ in
            guard let self else { return }
            guard granted, let calendar = self.store.defaultCalendarForNewEvents else {
                return DispatchQueue.main.async { done("NotchIsland can’t add events yet") }
            }
            let event = EKEvent(eventStore: self.store)
            event.title = title
            event.calendar = calendar
            event.startDate = start
            event.endDate = start.addingTimeInterval(Double(max(minutes, 15)) * 60)
            event.addAlarm(EKAlarm(relativeOffset: -600))
            let worked = (try? self.store.save(event, span: .thisEvent, commit: true)) != nil
            DispatchQueue.main.async {
                self.reload()
                done(worked ? nil : "The event couldn’t be saved")
            }
        }
    }

    func complete(_ reminder: AgendaReminder) {
        reminders.removeAll { $0.id == reminder.id }
        guard let object = reminderObjects.removeValue(forKey: reminder.id) else { return }
        queue.async { [store] in
            object.isCompleted = true
            do {
                try store.save(object, commit: true)
            } catch {
                NSLog("NotchIsland: could not complete reminder: \(error)")
            }
        }
    }

    private func checkAlerts() {
        let window = Double(prefs.calendarAlertMinutes) * 60
        for event in upcoming {
            let seconds = event.start.timeIntervalSinceNow
            let id = event.id + "\(event.start.timeIntervalSince1970)"
            guard seconds > 0, seconds <= window, !notified.contains(id) else { continue }
            notified.insert(id)
            onEventSoon?(event, Int((seconds / 60).rounded(.up)))
        }
    }

    private static func copy(_ event: EKEvent) -> AgendaEvent {
        AgendaEvent(id: "\(event.calendarItemIdentifier)-\(event.startDate.timeIntervalSince1970)",
                    title: event.title ?? "Event", start: event.startDate, end: event.endDate,
                    color: event.calendar?.color ?? .systemBlue, link: event.meetingURL,
                    location: event.location?.components(separatedBy: .newlines).first ?? "")
    }
}

private extension EKEvent {
    /// A video-call link found in the event (Zoom, Google Meet, Teams, Webex, Whereby, FaceTime).
    var meetingURL: URL? {
        var texts: [String] = []
        if let url { texts.append(url.absoluteString) }
        if let location { texts.append(location) }
        if let notes { texts.append(notes) }
        let pattern = #"https?://[^\s<>"']*(zoom\.us/(j|my)/|meet\.google\.com/|teams\.microsoft\.com/l/meetup-join|teams\.live\.com/meet|webex\.com/|whereby\.com/|facetime\.apple\.com/join)[^\s<>"']*"#
        for text in texts {
            if let range = text.range(of: pattern, options: .regularExpression),
               let url = URL(string: String(text[range])) {
                return url
            }
        }
        return nil
    }
}
