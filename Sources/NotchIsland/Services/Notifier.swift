import Foundation
import UserNotifications

/// Sends real macOS notifications for important moments, so they also reach Notification Center and
/// the lock screen (apps can't draw on the lock screen itself, but their notifications appear there).
final class Notifier: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    enum Kind: String, CaseIterable, Identifiable {
        case timers, agent, calendar, downloads, reviews, battery
        var id: Self { self }
        var title: String {
            switch self {
            case .timers: return "Timer & Focus"
            case .agent: return "Claude Code finished or needs you"
            case .calendar: return "Event starting soon"
            case .downloads: return "Download finished"
            case .reviews: return "GitHub review requested"
            case .battery: return "Low battery"
            }
        }
    }

    @Published private(set) var status: UNAuthorizationStatus = .notDetermined

    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
        refreshStatus()
    }

    func refreshStatus() {
        center.getNotificationSettings { settings in
            DispatchQueue.main.async { self.status = settings.authorizationStatus }
        }
    }

    func requestPermission() {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in self.refreshStatus() }
    }

    /// Posts a notification if this kind is switched on.
    func post(_ kind: Kind, title: String, body: String, prefs: Preferences) {
        guard prefs.systemNotifications, prefs.notifyKinds.contains(kind.rawValue) else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = kind.rawValue
        // Time-sensitive alerts (timer done, Claude needs you) can break through Focus if you allow it.
        if kind == .timers || kind == .agent { content.interruptionLevel = .timeSensitive }
        let request = UNNotificationRequest(identifier: "\(kind.rawValue)-\(UUID().uuidString)", content: content, trigger: nil)
        center.add(request)
    }

    /// Show banners even while NotchIsland is the active app (e.g. its settings window is open).
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }
}
