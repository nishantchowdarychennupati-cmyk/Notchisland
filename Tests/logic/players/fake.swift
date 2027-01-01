import Foundation
import FoundationNetworking
protocol ObservableObject {}
@propertyWrapper struct Published<T> { var wrappedValue: T { didSet { publishes += 1 } }; init(wrappedValue: T) { self.wrappedValue = wrappedValue } }
var publishes = 0
extension NSObjectProtocol {}
final class DistributedNotificationCenter { static let shared = NotificationCenter(); static func `default`() -> NotificationCenter { shared } }
class NSRunningApplication: NSObject { var bundleIdentifier: String? = ""; init(_ s: String) { bundleIdentifier = s }
  static func runningApplications(withBundleIdentifier id: String) -> [NSRunningApplication] { running.contains(id) ? [NSRunningApplication(id)] : [] } }
var running: Set<String> = []
final class NSWorkspace { static let shared = NSWorkspace(); let notificationCenter = NotificationCenter()
  static let didTerminateApplicationNotification = Notification.Name("term"); static let applicationUserInfoKey = "app"
  final class OpenConfiguration { var activates = true }
  func urlForApplication(withBundleIdentifier: String) -> URL? { URL(fileURLWithPath: "/a") }
  func openApplication(at: URL, configuration: OpenConfiguration, completionHandler: ((NSRunningApplication?, Error?) -> Void)?) {} }
final class NSImage { let size: NSSize; init(cgImage: CGImage, size: NSSize) { self.size = size } }
final class NSColor: Equatable { static func == (a: NSColor, b: NSColor) -> Bool { a === b } }
final class CGImage { let width: Int, height: Int; init(_ n: Int) { width = n; height = n }; func prominentColor() -> NSColor? { NSColor() } }
typealias CFString = String; typealias CFDictionary = [String: Any]; typealias CFData = Data
let kCGImageSourceCreateThumbnailFromImageAlways = "a", kCGImageSourceCreateThumbnailWithTransform = "b", kCGImageSourceShouldCacheImmediately = "c", kCGImageSourceThumbnailMaxPixelSize = "d"
func CGImageSourceCreateWithData(_ d: Data, _ o: Any?) -> Int? { d.isEmpty ? nil : 1 }
func CGImageSourceCreateThumbnailAtIndex(_ s: Int, _ i: Int, _ o: [String: Any]) -> CGImage? { CGImage(o["d"] as! Int) }
// Players that behave: scripts change this world.
var world: [String: (playing: Bool, title: String, pos: Double)] = [:]
enum Front { static var guest: String? }
enum WhatsNewView { static var isDue = false }
enum PermissionRepair { static func clear(_ services: [String]) {} }
/// macOS's permission for a player. Asked about one that's open, it waits for an answer, as you'd take your time. And as long as it's
/// asking, whoever only looks waits as well.
final class PermissionCenter { enum State { case allowed, notAsked, denied, unknown }; static let shared = PermissionCenter(); var looks = 0; func refresh() { looks += 1 }
  static let gate = NSCondition(); static var undecided: Set<String> = [], refused: Set<String> = [], isOpen: Set<String> = [], questions = 0
  static func answer(_ yes: Bool, _ app: String) { gate.lock(); undecided.remove(app); isOpen.remove(app); if !yes { refused.insert(app) }; gate.broadcast(); gate.unlock() }
  static func player(_ app: String, asking: Bool) -> State { gate.lock(); defer { gate.unlock() }
    guard running.contains(app) else { return .unknown }
    if asking, undecided.contains(app) { questions += 1; isOpen.insert(app) }
    while isOpen.contains(app) { gate.wait() }
    return undecided.contains(app) ? .notAsked : refused.contains(app) ? .denied : .allowed } }
/// How many scripts reached a player, and which players one of them has started. (On a Mac any script to a closed one does.)
var asked = 0, started: [String] = []
private let logLock = NSLock(); private var logged: [String] = []
/// (Written from two queues at once: Spotify is told on its own.)
var log: [String] { get { logLock.lock(); defer { logLock.unlock() }; return logged } set { logLock.lock(); logged = newValue; logLock.unlock() } }
func note(_ line: String) { logLock.lock(); logged.append(line); logLock.unlock() }
let lock = NSLock()
final class Descriptor { let stringValue: String?; let data: Data; init(_ s: String?, _ d: Data = Data([1])) { stringValue = s; data = d } }
typealias NSAppleEventDescriptor = Descriptor
final class NSAppleScript { static let errorNumber = "n"; let s: String; init?(source: String) { s = source }
  @discardableResult func executeAndReturnError(_ e: UnsafeMutablePointer<NSDictionary?>) -> Descriptor { lock.lock(); defer { lock.unlock() }
    let app = s.contains("\"Spotify\"") ? "Spotify" : "Music", id = app == "Spotify" ? "com.spotify.client" : "com.apple.Music"
    if !running.contains(id) { if s.hasPrefix("if application \"\(app)\" is running then\n") { return Descriptor(nil) }; started.append(app); running.insert(id) }
    if PermissionCenter.player(id, asking: true) == .denied { e.pointee = [NSAppleScript.errorNumber: -1743]; return Descriptor(nil) }
    asked += 1
    if s.contains("raw data") { return Descriptor(nil) }
    if s.contains("\npause\n") { world[app]?.playing = false; note("\(app) pause"); return Descriptor(nil) }
    if s.contains("\nplay\n") { world[app]?.playing = true; note("\(app) play"); return Descriptor(nil) }
    if s.contains("set player position") { note(app + " " + s.components(separatedBy: "\n")[3]); return Descriptor(nil) }
    guard let w = world[app] else { return Descriptor("stopped") }
    return Descriptor([w.playing ? "playing" : "paused", w.title, "Artist", "", "200", "\(w.pos)", "Al", "false", "off", "false"].joined(separator: "||")) } }
final class Preferences { enum P { case auto, music, spotify, system }; var preferredPlayer = P.auto; var systemMedia = true }
final class BrowserBridge { struct State { var title = "", artist = "", artwork = "", site = "", isPlaying = false, position = 0.0, duration = 0.0, updated = Date() }; func send(_ c: String, value: Double = 0) { note("browser \(c)") } }
final class PageModes { struct State { var app = "", shuffle: Bool?, repeatMode: NowPlaying.RepeatMode?, hasShuffle = false, hasRepeat = false, needsPermission = false }; enum Button { case shuffle, again }
  var onChange: ((State?) -> Void)?; var state: State?; func look(in: String?) {}; func press(_ b: Button, in: String, then: @escaping (Bool) -> Void) { then(true) } }
final class SystemNowPlaying { 
  struct Info { var bundleID: String; var appName: String; var title: String; var artist: String; var album = ""; var isPlaying: Bool; var duration: Double; var position: Double; var artwork: Data? = Data([1,2]); var shuffle = false; var repeatMode = NowPlaying.RepeatMode.off; var abilities: Set<Int>? }
  enum Command: Int { case play = 0, pause = 1, toggle = 2, next = 4, previous = 5, seek = 24, shuffle = 26, like = 0x6A }
  static var me: SystemNowPlaying!; static let isBundled = true; init() { Self.me = self }
  var onUpdate: ((Info?) -> Void)?; var last: Info?
  func tell(_ i: Info?) { last = i; onUpdate?(i) }
  func start() {}; func stop() {}; func refresh() { onUpdate?(last) }
  func send(_ c: Command, force: Bool = false, then: ((Bool) -> Void)? = nil) { note("system \(c)"); if c == .play || c == .pause || c == .toggle, var l = last { l.isPlaying = c == .toggle ? !l.isPlaying : c == .play; DispatchQueue.main.async { self.tell(l) } }; then?(true) }
  func send(_ c: Command, elseForced: Bool) { send(c) }
  func seek(to: Double) { note("system seek \(to)") }; func setShuffle(_ b: Bool) {}; func setRepeat(_ m: NowPlaying.RepeatMode) {} }
