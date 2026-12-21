import Foundation

/// A widget that can sit in one of the Dashboard's four slots.
enum DashboardWidget: String, CaseIterable, Identifiable, Codable {
    case clock, weather, nextEvent, todos, dayProgress, focus, battery, cpu, memory, network, storage, screenTime, apps, media, quickTimer, worldClock, empty
    var id: Self { self }

    var title: String {
        switch self {
        case .clock: return "Clock & Date"
        case .weather: return "Weather"
        case .nextEvent: return "Next Event"
        case .todos: return "To-Dos"
        case .dayProgress: return "Day Progress"
        case .focus: return "Focus Today"
        case .battery: return "Battery"
        case .cpu: return "CPU"
        case .memory: return "Memory"
        case .screenTime: return "Screen Time"
        case .apps: return "App Shortcuts"
        case .media: return "Music"
        case .quickTimer: return "Quick Timer"
        case .worldClock: return "World Clock"
        case .network: return "Network"
        case .storage: return "Storage"
        case .empty: return "Empty"
        }
    }

    var symbol: String {
        switch self {
        case .clock: return "clock.fill"
        case .weather: return "cloud.sun.fill"
        case .nextEvent: return "calendar"
        case .todos: return "checklist"
        case .dayProgress: return "chart.bar.fill"
        case .focus: return "brain.head.profile"
        case .battery: return "battery.75"
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .screenTime: return "hourglass"
        case .apps: return "square.grid.2x2"
        case .media: return "music.note"
        case .quickTimer: return "timer"
        case .worldClock: return "globe"
        case .network: return "arrow.up.arrow.down"
        case .storage: return "internaldrive"
        case .empty: return "square.dashed"
        }
    }
}

/// A named set of four widgets, optionally switched on automatically at certain times.
struct DashboardProfile: Codable, Identifiable, Equatable {
    enum Days: String, Codable, CaseIterable, Identifiable {
        case everyDay, weekdays, weekends
        var id: Self { self }
        var title: String {
            switch self {
            case .everyDay: return "Every Day"
            case .weekdays: return "Weekdays"
            case .weekends: return "Weekends"
            }
        }
    }

    var id = UUID()
    var name: String
    var slots: [DashboardWidget]
    /// Automatic switching: active from `startHour` to `endHour` (24-hour clock) on `days`. nil = manual only.
    var startHour: Int?
    var endHour: Int?
    var days: Days = .everyDay

    var isScheduled: Bool { startHour != nil && endHour != nil }

    func isActive(at date: Date) -> Bool {
        guard let startHour, let endHour else { return false }
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: date)  // 1 = Sunday
        let weekend = weekday == 1 || weekday == 7
        switch days {
        case .weekdays where weekend, .weekends where !weekend: return false
        default: break
        }
        let hour = calendar.component(.hour, from: date)
        return startHour <= endHour ? (hour >= startHour && hour < endHour) : (hour >= startHour || hour < endHour)
    }

    static let defaults: [DashboardProfile] = [
        DashboardProfile(name: "Work", slots: [.nextEvent, .todos, .dayProgress, .focus], startHour: 9, endHour: 18, days: .weekdays),
        DashboardProfile(name: "Personal", slots: [.clock, .weather, .media, .apps]),
        DashboardProfile(name: "Night", slots: [.clock, .battery, .screenTime, .worldClock], startHour: 21, endHour: 6)
    ]
}

extension Preferences {
    var dashboardProfiles: [DashboardProfile] {
        get {
            guard !dashboardProfilesData.isEmpty,
                  let list = try? JSONDecoder().decode([DashboardProfile].self, from: dashboardProfilesData),
                  !list.isEmpty else { return DashboardProfile.defaults }
            return list
        }
        set {
            dashboardProfilesData = (try? JSONEncoder().encode(newValue)) ?? Data()
        }
    }

    /// The profile in use now: a scheduled one whose time it is (when automatic switching is on),
    /// otherwise the one you picked.
    func activeDashboardProfile(at date: Date = Date()) -> DashboardProfile {
        let profiles = dashboardProfiles
        if dashboardAutoSwitch, let scheduled = profiles.first(where: { $0.isActive(at: date) }) {
            return scheduled
        }
        return profiles.first { $0.name == dashboardProfile } ?? profiles[0]
    }
}
