import Foundation
var bad = 0, n = 0
func eq<T: Equatable>(_ a: T, _ b: T, _ w: String) { n += 1; if a != b { bad += 1; print("FAIL \(w): got \(a) want \(b)") } }
func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
typealias P = PlayerChoice.Player
let now = Date()
eq(PlayerChoice.pick([P(id: "a", isPlaying: true), P(id: "b", isPlaying: false)], showing: "a", picked: "b"), "b", "your pick wins")
eq(PlayerChoice.pick([P(id: "a", isPlaying: true)], showing: "a", picked: "b"), "a", "pick gone")
eq(PlayerChoice.pick([P(id: "a", isPlaying: false, heard: now, isAside: true), P(id: "b", isPlaying: false)], showing: "a"), "b", "aside not chosen")
eq(PlayerChoice.pick([P(id: "a", isPlaying: false, isAside: true)], showing: nil), "a", "only aside")
eq(PlayerChoice.holds("b", since: now.addingTimeInterval(-400), among: [P(id: "a", isPlaying: true), P(id: "b", isPlaying: false, heard: now.addingTimeInterval(-400))]), false, "let go")
eq(PlayerChoice.holds("b", since: now.addingTimeInterval(-400), among: [P(id: "a", isPlaying: false), P(id: "b", isPlaying: false)]), true, "nobody else")
// A film in Safari…
func film(_ on: Bool) -> SystemNowPlaying.Info { .init(bundleID: "com.apple.Safari", appName: "Safari", title: "Film", artist: "", isPlaying: on, duration: 7000, position: 100, abilities: [0,1,2,24]) }
let m = MediaController(prefs: Preferences()); let sys = SystemNowPlaying.me!
var cards: [String] = []; m.onTrackChange = { t, _ in cards.append(t) }; var troubles = 0; m.onTrouble = { _ in troubles += 1 }
sys.tell(film(true)); spin(0.1)
eq(m.current?.title, "Film", "film"); eq(m.players.count, 0, "alone: no switcher"); eq(m.thumbnail != nil, true, "cover"); eq(m.current?.jumps, true, "a film jumps ten seconds")
do { let k = MediaController(prefs: Preferences()), y = SystemNowPlaying.me!; y.tell(.init(bundleID: "com.apple.Music", appName: "Music", title: "Only one", artist: "Artist", isPlaying: true, duration: 200, position: 10, abilities: [0,1,2,24])); spin(0.1); eq(k.current?.title, "Only one", "one song"); eq(k.current?.jumps, false, "a single song has arrows all the same"); y.tell(nil); spin(0.1); SystemNowPlaying.me = sys }
// …then a song in Spotify. macOS now only talks about Spotify.
running = ["com.spotify.client"]; world["Spotify"] = (true, "Song", 10); m.refreshAll(); spin(0.2)
sys.tell(.init(bundleID: "com.spotify.client", appName: "Spotify", title: "Song", artist: "Artist", isPlaying: true, duration: 200, position: 10)); spin(0.2)
eq(m.current?.title, "Song", "song in front"); eq(m.players.map(\.title), ["Song", "Film"], "both listed"); eq(m.other?.title, "Film", "film in bubble")
m.show(.system); eq(m.current?.title, "Film", "switches at once"); eq(m.thumbnail != nil, true, "its cover at once"); eq(cards.contains("Film"), false, "no card for own choice")
m.refreshAll(); spin(0.3); eq(m.current?.title, "Film", "stays though song plays"); eq(m.other?.title, "Song", "song in bubble")
m.show(.spotify); eq(m.current?.title, "Song", "and back")
// steady playback doesn't redraw
world["Spotify"]!.pos = m.position(at: Date()); m.refreshAll(); spin(0.2); let before = publishes
world["Spotify"]!.pos = m.position(at: Date()) + 0.1; m.refreshAll(); spin(0.2); eq(publishes - before, 0, "nothing new, nothing drawn")
world["Spotify"]!.pos = 90; m.refreshAll(); spin(0.2); eq(Int(m.position(at: Date())), 90, "a real jump is taken")
// Only the film: the song pauses, macOS turns to Safari, which is still playing.
log = []; m.playOnly(.system); spin(0.2); eq(log.contains("Spotify pause"), true, "song paused"); sys.tell(film(true)); spin(1.2)
eq(m.current?.title, "Film", "film alone"); eq(m.current?.isPlaying, true, "film plays"); eq(log.contains { $0.hasPrefix("system") }, false, "left alone, it was playing"); eq(m.other == nil, true, "no bubble")
// Pause works on the chosen one, and only there.
log = []; m.playPause(); spin(0.6); eq(log, ["system pause"], "pause goes to film"); eq(m.current?.isPlaying, false, "paused"); eq(troubles, 0, "no trouble")
// Only the song
log = []; m.playPause(); spin(0.5); m.playOnly(.spotify); spin(1.6); eq(log, ["system play", "system pause", "Spotify play"], "film paused, song plays"); eq(m.current?.title, "Song", "song"); eq(m.current?.isPlaying, true, "on"); eq(troubles, 0, "still none")
log = []; m.seek(to: 12.84); spin(0.2); eq(log, ["Spotify set player position to 12.84"], "exact seek")
// The other order: macOS tells about Spotify before Spotify has answered.
do { running = []; world = [:]; let k = MediaController(prefs: Preferences()); let y = SystemNowPlaying.me!
  y.tell(film(true)); spin(0.1); running = ["com.spotify.client"]; world["Spotify"] = (true, "Early", 1)
  let song = SystemNowPlaying.Info(bundleID: "com.spotify.client", appName: "Spotify", title: "Early", artist: "Artist", isPlaying: true, duration: 200, position: 1)
  y.tell(song); spin(0.05); eq(k.current?.title, "Early", "heard through the system"); k.refreshAll(); spin(0.2); y.tell(song); spin(0.1)
  eq(k.players.map(\.title), ["Early", "Film"], "film kept"); k.show(.system); eq(k.current?.title, "Film", "film chosen")
  y.tell(film(true)); spin(0.1); eq(k.current?.isPlaying, true, "comes back to life"); eq(k.other?.title, "Early", "song beside it") }
running = ["com.spotify.client"]
// Safari quits while aside
sys.tell(.init(bundleID: "com.spotify.client", appName: "Spotify", title: "Song", artist: "Artist", isPlaying: true, duration: 200, position: 10)); spin(0.1); eq(m.players.count, 2, "aside again")
NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didTerminateApplicationNotification, object: nil, userInfo: ["app": NSRunningApplication("com.apple.Safari")]); spin(0.2)
eq(m.players.count, 0, "film gone with Safari"); eq(m.current?.title, "Early", "song remains")
// Headphones unplugged with a film and a song both on: both stop, whichever is in front.
for front in [NowPlaying.Source.system, .spotify] {
  running = ["com.spotify.client"]; world = ["Spotify": (true, "Duo", 5)]; let k = MediaController(prefs: Preferences()); let y = SystemNowPlaying.me!
  k.refreshAll(); spin(0.2); y.tell(film(true)); spin(0.2); k.show(front); spin(0.1)
  eq(Set(k.players.filter(\.isPlaying).map(\.title)), ["Film", "Duo"], "both on"); log = []; k.pauseAll(); spin(0.7)
  eq(log.contains("Spotify pause"), true, "song told to stop (\(front))"); eq(log.contains("system pause"), true, "film told to stop (\(front))"); eq(k.current?.isPlaying, false, "shown as paused (\(front))")
  eq(log.contains { $0.hasSuffix(" play") }, false, "nothing starts instead") }
// A player that says it has stopped may be quitting. Nobody asks it anything then, because that would start it again.
do { running = ["com.apple.Music"]; world = ["Music": (true, "Tune", 40)]; let k = MediaController(prefs: Preferences()), all = DistributedNotificationCenter.default()
  func says(_ state: String?) { all.post(name: Notification.Name("com.apple.Music.playerInfo"), object: nil, userInfo: state.map { ["Player State": $0] }) }
  k.refreshAll(); spin(0.3); eq(k.current?.title, "Tune", "tune"); eq(k.current?.isPlaying, true, "tune plays")
  asked = 0; started = []; says("Stopped"); k.refreshAll(); spin(0.1); eq(k.current?.isPlaying, true, "not taken at its word at once")
  spin(0.4); eq(k.current?.isPlaying, false, "paused"); eq(k.position(at: Date()), 0, "at the start"); k.refreshAll(); spin(0.2); eq(asked, 0, "left alone while it may be quitting")
  running = []; NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didTerminateApplicationNotification, object: nil, userInfo: ["app": NSRunningApplication("com.apple.Music")]); spin(0.1)
  eq(k.current == nil, true, "gone with Music"); spin(2.4); eq(asked, 0, "never asked"); eq(started, [], "and never started")
  // Between two songs it says so too, and goes on at once.
  running = ["com.apple.Music"]; world["Music"] = (true, "First", 100); says("Playing"); spin(0.3); eq(k.current?.title, "First", "first song")
  says("Stopped"); world["Music"] = (true, "Second", 0); spin(0.1); says("Playing"); spin(0.5); eq(k.current?.title, "Second", "second song"); eq(k.current?.isPlaying, true, "without a pause")
  // At the end of a list it stays open: the last song is still there to be played again, also once it has been asked.
  says("Stopped"); world["Music"] = nil; spin(3); eq(k.current?.title, "Second", "last song stays"); eq(k.current?.isPlaying, false, "paused at the end"); eq(asked > 0, true, "asked again later")
  // (Without a word about its state it's asked at once, as ever.)
  world["Music"] = (true, "Third", 0); says(nil); spin(0.3); eq(k.current?.title, "Third", "asked at once")
  // It quits just before the script gets there: nothing starts it.
  k.refreshAll(); running = []; spin(0.3); eq(started, [], "too late for the script"); k.refreshAll(); spin(0.1); eq(k.current == nil, true, "and gone")
  // Started only so that macOS can ask about it: nobody speaks to it, until it's yours.
  running = ["com.apple.Music"]; Front.guest = "com.apple.Music"; asked = 0; k.refreshAll(); says("Playing"); spin(0.3); eq(asked, 0, "a guest is left alone"); eq(k.current == nil, true, "and not shown")
  k.start(.music); spin(0.3); eq(Front.guest, nil, "play makes it yours"); eq(k.current?.isPlaying, true, "and it plays") }
// macOS has yet to ask about Music, and a song is on already: the island shows it with its cover, and the buttons work, while the question waits.
do { let id = "com.apple.Music", centre = PermissionCenter.shared; typealias C = PermissionCenter
  running = [id]; world = ["Music": (true, "Waiting", 20)]; C.undecided = [id]; C.questions = 0; asked = 0; WhatsNewView.isDue = true
  let k = MediaController(prefs: Preferences()), y = SystemNowPlaying.me!
  func song(_ on: Bool, _ title: String = "Waiting") -> SystemNowPlaying.Info { .init(bundleID: id, appName: "Music", title: title, artist: "Artist", isPlaying: on, duration: 200, position: 20, abilities: [0,1,2,4,5]) }
  y.tell(song(true)); k.refreshAll(); spin(0.3); eq(C.questions, 0, "no question over the welcome guide"); eq(k.current?.title, "Waiting", "song without permission"); eq(k.thumbnail != nil, true, "and its cover"); eq(k.current?.jumps, false, "with arrows")
  let looks = centre.looks; k.isGuiding = false; spin(0.3); eq(C.questions, 1, "asked once the guide has closed"); eq(k.current?.source, .system, "still heard through the system")
  y.tell(song(true, "Next")); spin(0.2); eq(k.current?.title, "Next", "next song"); eq(k.thumbnail != nil, true, "its cover, with the question open")
  log = []; k.playPause(); spin(0.6); eq(log, ["system pause"], "pause works, with the question open"); eq(k.current?.isPlaying, false, "paused")
  for _ in 0..<5 { k.refreshAll() }; spin(0.2); eq(C.questions, 1, "asked once, however often it wants to know"); eq(asked, 0, "not spoken to before the answer")
  world["Music"] = (false, "Next", 21); C.answer(true, id); spin(0.3); eq(asked > 0 && asked <= 3, true, "then once, and for its cover: \(asked)"); eq(k.current?.source, .music, "now from Music itself"); eq(centre.looks > looks, true, "the settings hear of it")
  // "Don't Allow": it goes on through the system.
  C.undecided = [id]; asked = 0; C.questions = 0; WhatsNewView.isDue = false; let l = MediaController(prefs: Preferences()), z = SystemNowPlaying.me!; z.tell(song(true)); spin(0.3); eq(C.questions, 1, "asked at once on any other day")
  C.answer(false, id); spin(0.3); eq(asked, 0, "refused"); eq(l.current?.title, "Waiting", "still there"); eq(l.thumbnail != nil, true, "with its cover"); log = []; l.playPause(); spin(0.6); eq(log, ["system pause"], "and its buttons"); C.refused = []
  // Play pressed while nothing is known yet: the question first, then it plays.
  running = [id]; world = ["Music": (false, "Pressed", 0)]; C.undecided = [id]; C.questions = 0; log = []; WhatsNewView.isDue = true; let p = MediaController(prefs: Preferences()); spin(0.1); p.start(.music); spin(0.3); eq(C.questions, 1, "a press asks, guide or not"); eq(log, [], "nothing yet")
  C.answer(true, id); spin(0.4); eq(log, ["Music play"], "it plays after the answer"); eq(p.current?.isPlaying, true, "and shows it"); WhatsNewView.isDue = false }
// While macOS is asking about one player, the other goes on answering.
do { let id = "com.apple.Music", other = "com.spotify.client"; typealias C = PermissionCenter
  running = [id, other]; world = ["Music": (false, "Asked about", 0), "Spotify": (false, "Free", 0)]; C.undecided = [id]; C.questions = 0; log = []; let k = MediaController(prefs: Preferences()); spin(0.1); k.start(.music); spin(0.3); eq(C.questions, 1, "the question is open")
  k.refreshAll(); spin(0.2); k.start(.spotify); spin(0.4); eq(log, ["Spotify play"], "Spotify plays, with the question about Music open"); eq(k.current?.source, .spotify, "and is shown")
  C.answer(true, id); spin(0.4); eq(log.contains("Music play"), true, "and Music, once you've answered") }
print(bad == 0 ? "ALL \(n) PASS" : "\(bad) of \(n) failed")
