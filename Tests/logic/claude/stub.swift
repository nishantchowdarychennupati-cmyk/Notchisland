import Foundation
protocol ObservableObject: AnyObject {}
@propertyWrapper struct Published<T> { var wrappedValue: T }
enum BrowserBridge { static let port: UInt16 = 52741 }
enum AgentTool: String { case codex; var title: String { "Codex" } }
final class Preferences { static let shared = Preferences(); var agentAnswers = true }
final class NSRunningApplication { let bundleIdentifier: String?; init(_ id: String?) { bundleIdentifier = id }; func activate() {}; static func runningApplications(withBundleIdentifier: String) -> [NSRunningApplication] { [] } }
enum Front { static func bring(_ app: NSRunningApplication) { app.activate() }; static func open(_ url: URL) { NSWorkspace.shared.open(url) } }
final class NSWorkspace { static let shared = NSWorkspace(); let notificationCenter = NotificationCenter(); var frontmostApplication: NSRunningApplication? = .init("com.apple.Safari"); func open(_ url: URL) {}
  static let didActivateApplicationNotification = Notification.Name("activated"), applicationUserInfoKey = "app" }
