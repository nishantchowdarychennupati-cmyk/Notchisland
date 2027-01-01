import SwiftUI

/// A month at a glance, what's coming up, and today's reminders.
struct AgendaView: View {
    @ObservedObject var calendar: CalendarService
    @ObservedObject var prefs: Preferences
    /// Opens the line to type on.
    var onAdd: ((SearchPanel.Purpose) -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            MonthGrid(calendar: calendar)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(width: 184)
                .frame(maxHeight: .infinity)
                .islandCard()
                .staggerIn(0)
            events
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(12)
                .islandCard()
                .staggerIn(1)
            if prefs.showReminders {
                reminders
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(12)
                    .islandCard()
                    .staggerIn(2)
            }
        }
    }

    private var events: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                CardTitle(eventsTitle, symbol: "calendar", color: .red)
                Spacer(minLength: 0)
                if calendar.selectedDay != nil {
                    Button("Next") { withAnimation(islandSpring) { calendar.select(day: nil) } }
                        .buttonStyle(PillButtonStyle())
                        .help("Back to what's coming up")
                }
                if calendar.hasAccess, let onAdd {
                    Button { onAdd(.event) } label: { Image(systemName: "plus") }
                        .buttonStyle(IconButtonStyle(size: 20))
                        .hint("New event: just type “Lunch with Sam tomorrow 1pm”")
                }
            }
            if !calendar.hasAccess {
                accessButton("See your day here", denied: calendar.isDenied, .calendars)
            } else {
                let list = calendar.selectedDay == nil ? calendar.upcoming : calendar.dayEvents
                if list.isEmpty {
                    EmptyHint(symbol: "calendar.badge.checkmark", text: calendar.selectedDay == nil ? "Nothing else coming up" : "Nothing planned", button: onAdd == nil ? "" : "New Event…") { onAdd?(.event) }
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        Rows(count: list.count, spacing: 8) {
                            ForEach(list) { EventRow(event: $0) }
                        }
                    }
                }
            }
        }
    }

    private var eventsTitle: String {
        guard let day = calendar.selectedDay else {
            return calendar.allDay.first.map { "Today · \($0.title)" } ?? "Up Next"
        }
        return day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    private var reminders: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                CardTitle("Reminders", symbol: "checklist", color: .orange)
                Spacer(minLength: 0)
                if calendar.hasReminderAccess, let onAdd {
                    Button { onAdd(.reminder) } label: { Image(systemName: "plus") }
                        .buttonStyle(IconButtonStyle(size: 20))
                        .hint("New reminder: just type “Call mum at six”")
                }
            }
            if !calendar.hasReminderAccess {
                accessButton("Tick things off from here", denied: calendar.reminderDenied, .reminders)
            } else if calendar.reminders.isEmpty {
                EmptyHint(symbol: "checkmark.circle", text: "All done", button: onAdd == nil ? "" : "New Reminder…") { onAdd?(.reminder) }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    Rows(count: calendar.reminders.count, spacing: 2) {
                        ForEach(calendar.reminders) { reminder in
                            ReminderRow(reminder: reminder) {
                                withAnimation(islandSpring) { calendar.complete(reminder) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func accessButton(_ text: String, denied: Bool, _ permission: Permission) -> some View {
        EmptyHint(symbol: permission == .calendars ? "calendar" : "checklist", text: denied ? "Turned off in System Settings" : text, button: denied ? "Open Settings…" : "Allow…") {
            PermissionCenter.shared.ask(permission)
        }
    }
}

/// The small heading every card uses.
struct CardTitle: View {
    let text: String
    let symbol: String
    let color: Color

    init(_ text: String, symbol: String, color: Color) {
        self.text = text
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11.5, weight: .bold)).foregroundStyle(color)
            // White: small coloured letters are hard to read on glass. The icon has the colour.
            Text(text).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).foregroundStyle(.white.opacity(0.92))
        }
        // As high as the small buttons beside it, so titles stand in one line whether a card has any or not.
        .frame(minHeight: 20)
    }
}

/// This month as small days, today ringed in red. Click one to see its events.
struct MonthGrid: View {
    @ObservedObject var calendar: CalendarService
    @State private var offset = 0
    @State private var forward = true

    private var month: DateInterval {
        let cal = Calendar.current
        let date = cal.date(byAdding: .month, value: offset, to: Date()) ?? Date()
        return cal.dateInterval(of: .month, for: date) ?? DateInterval(start: date, duration: 86_400 * 30)
    }

    var body: some View {
        let month = self.month
        VStack(spacing: 3) {
            HStack(spacing: 2) {
                Text(offset == 0 ? month.start.formatted(.dateTime.month(.wide)) : month.start.formatted(.dateTime.month(.wide).year()))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.red)
                    .id(offset)
                    .transition(.blurReplace)
                Spacer(minLength: 0)
                arrow("chevron.left", -1)
                arrow("chevron.right", 1)
            }
            .contentShape(Rectangle())
            .onTapGesture { go(-offset) }
            HStack(spacing: 0) {
                ForEach(Array(Self.weekdays.enumerated()), id: \.offset) { _, letter in
                    Text(letter)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.45))
                        .frame(maxWidth: .infinity)
                }
            }
            // (The weeks share the height there is: six of them move together a little, and on a high island they spread out.)
            VStack(spacing: 0) {
                ForEach(Array(Self.weeks(in: month).enumerated()), id: \.offset) { _, week in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { i in
                            DayCell(day: week[i], busy: week[i].map { calendar.busyDays.contains($0) } ?? false,
                                    selected: week[i] != nil && week[i] == calendar.selectedDay) {
                                withAnimation(islandSpring) { calendar.select(day: calendar.selectedDay == week[i] ? nil : week[i]) }
                            }
                        }
                    }
                    .frame(minHeight: 12.5, maxHeight: 24)
                }
            }
            .id(offset)
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: forward ? 18 : -18)),
                                    removal: .opacity.animation(.easeOut(duration: 0.1))))
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .wheelTarget(.month) { steps in go(steps > 0 ? -1 : 1) }
        .onAppear { calendar.show(month: month) }
        .onChange(of: offset) { _, _ in calendar.show(month: self.month) }
    }

    private func arrow(_ symbol: String, _ step: Int) -> some View {
        Button { go(step) } label: { Image(systemName: symbol) }
            .buttonStyle(IconButtonStyle(size: 17))
            .hint(step < 0 ? "Month before" : "Month after")
    }

    private func go(_ step: Int) {
        guard step != 0 else { return }
        forward = step > 0
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { offset += step }
    }

    private static var weekdays: [String] {
        let cal = Calendar.current
        let letters = cal.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { letters[($0 + cal.firstWeekday - 1) % 7] }
    }

    private static func weeks(in month: DateInterval) -> [[Date?]] {
        let cal = Calendar.current
        let lead = (cal.component(.weekday, from: month.start) - cal.firstWeekday + 7) % 7
        let count = cal.range(of: .day, in: .month, for: month.start)?.count ?? 30
        let dates: [Date?] = (0..<count).map { cal.date(byAdding: .day, value: $0, to: month.start) }
        let all = Array(repeating: nil, count: lead) + dates
        return stride(from: 0, to: all.count, by: 7).map { i in (i..<i + 7).map { all.indices.contains($0) ? all[$0] : nil } }
    }
}

private struct DayCell: View {
    let day: Date?
    let busy: Bool
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        if let day {
            let today = Calendar.current.isDateInToday(day)
            Button(action: action) {
                Text("\(Calendar.current.component(.day, from: day))")
                    .font(.system(size: 10, weight: today || selected ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(today || selected ? Color.white : Color.white.opacity(Calendar.current.isDateInWeekend(day) ? 0.5 : 0.85))
                    .frame(width: 15, height: 15)
                    .background(Circle().fill(today ? Color.red : Color.white.opacity(selected ? 0.3 : (hovering ? 0.14 : 0))))
                    .overlay(alignment: .bottom) {
                        if busy && !today { Circle().fill(.red.opacity(0.9)).frame(width: 2.5, height: 2.5).offset(y: 0.5) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
        } else {
            Color.clear
        }
    }
}

struct ReminderRow: View {
    let reminder: AgendaReminder
    let onComplete: () -> Void
    @State private var checked = false

    var body: some View {
        Button {
            withAnimation(Motion.quick) { checked = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: onComplete)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(checked ? Color.orange : Color(nsColor: reminder.color))
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 0) {
                    Text(reminder.title)
                        .font(.system(size: 12, weight: .medium))
                        .strikethrough(checked)
                        .lineLimit(2)
                    if let due = reminder.due {
                        Text(due.formatted(date: Calendar.current.isDateInToday(due) ? .omitted : .abbreviated, time: .shortened))
                            .font(.system(size: 10))
                            .foregroundStyle(due < Date() ? Color.red : Color.white.opacity(0.55))
                    }
                }
            }
            .opacity(checked ? 0.6 : 1)
        }
        .buttonStyle(RowButtonStyle())
    }
}

struct EventRow: View {
    let event: AgendaEvent

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Capsule()
                .fill(Color(nsColor: event.color))
                .frame(width: 3.5)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                TimelineView(.everyMinute) { context in
                    HStack(spacing: 6) {
                        Text(Self.timeText(for: event, now: context.date))
                            .font(.system(size: 11))
                            .foregroundStyle(event.isNow(at: context.date) ? Color.green : Color.white.opacity(0.6))
                            .lineLimit(1)
                        // Join the call straight from the island, from 30 minutes before until it ends.
                        if let link = event.link,
                           event.start.timeIntervalSince(context.date) < 30 * 60, event.end > context.date {
                            Button {
                                Front.open(link)
                            } label: {
                                Label("Join", systemImage: "video.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.green))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(PressableStyle())
                            .help("Join \(link.host ?? "the call")")
                        }
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .help(event.location.isEmpty ? event.title : "\(event.title) · \(event.location)")
    }

    static func timeText(for event: AgendaEvent, now: Date) -> String {
        let time = event.start.formatted(date: .omitted, time: .shortened)
        if event.isNow(at: now) {
            return event.end.timeIntervalSince(event.start) > 86_000 ? "All day" : "Now, until \(event.end.formatted(date: .omitted, time: .shortened))"
        }
        if event.start < now { return time }
        let minutes = Int(event.start.timeIntervalSince(now) / 60)
        if minutes < 60 { return "In \(max(minutes, 1)) min · \(time)" }
        if Calendar.current.isDateInToday(event.start) { return time }
        if Calendar.current.isDateInTomorrow(event.start) { return "Tomorrow · \(time)" }
        return event.start.formatted(date: .abbreviated, time: .shortened)
    }
}
