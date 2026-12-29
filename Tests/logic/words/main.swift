import Foundation
var bad = 0, n = 0
func eq<T: Equatable>(_ a: T, _ b: T, _ w: String) { n += 1; if a != b { bad += 1; print("FAIL \(w): got \(a) want \(b)") } }
typealias G = SongTitle.Guess
eq(SongTitle.clean(title: "Shape of You (Official Music Video) [4K]"), "Shape of You", "vid")
eq(SongTitle.clean(title: "Bohemian Rhapsody - Remastered 2011"), "Bohemian Rhapsody", "remaster")
eq(SongTitle.clean(title: "Birthday (Live)"), "Birthday (Live)", "keep live")
eq(SongTitle.clean(title: "Happy Birthday (Shahdaroba)"), "Happy Birthday (Shahdaroba)", "hd in word")
eq(SongTitle.clean(title: "Video Games"), "Video Games", "title with noise word")
eq(SongTitle.clean(title: "Umbrella ft. JAY-Z"), "Umbrella", "ft")
eq(SongTitle.clean(title: "(Official Video)"), "(Official Video)", "never empty")
eq(SongTitle.clean(artist: "EdSheeranVEVO"), "EdSheeran", "vevo")
eq(SongTitle.clean(artist: "Queen - Topic"), "Queen", "topic")
eq(SongTitle.guesses(title: "Adele - Hello (Official Music Video)", artist: "AdeleVEVO"), [G(title: "Hello", artist: "Adele"), G(title: "Adele - Hello", artist: "Adele")], "split")
eq(SongTitle.guesses(title: "Hello", artist: "Adele"), [G(title: "Hello", artist: "Adele")], "plain")
eq(SongTitle.closest([300, 201, nil], to: 200, within: 12), 1, "closest")
eq(SongTitle.closest([300], to: 200, within: 12), nil, "none near")
eq(SongTitle.closest([nil], to: 0, within: 12), 0, "unknown")
let L = LinkCleaner.clean
eq(L("https://a.com/x?utm_source=q&id=5&fbclid=z"), "https://a.com/x?id=5", "utm")
eq(L("https://youtu.be/abc?si=XYZ&t=43"), "https://youtu.be/abc?t=43", "yt keeps time")
eq(L("https://x.com/a/status/1?s=20&t=abc"), "https://x.com/a/status/1", "x")
eq(L("https://netflix.com/w?t=9&s=2"), "https://netflix.com/w?t=9&s=2", "x.com isn't netflix")
eq(L("https://a.com/s?q=a%20b%2Bc&gclid=1#top"), "https://a.com/s?q=a%20b%2Bc#top", "encoding")
eq(L("https://www.amazon.co.uk/dp/B0?pd_rd_w=1&th=1&qid=3"), "https://www.amazon.co.uk/dp/B0?th=1", "amazon")
eq(L("not a link ?utm_source=1"), "not a link ?utm_source=1", "text")
eq(L("https://a.com/x"), "https://a.com/x", "same")
eq(TextShape.oneLine.apply(to: " a\n\n b\tc "), "a b c", "oneline")
eq(TextShape.title.apply(to: "don't stop-me NOW"), "Don't Stop-Me Now", "title")
eq(TextShape.sentence.apply(to: "HELLO THERE. how ARE you? ok"), "Hello there. How are you? Ok", "sentence")
eq(LyricsService.parse("[offset:500]\n[00:01.50]a\n[00:10.00][01:02.5]b\nno"), [LyricLine(time: 1, text: "a"), LyricLine(time: 9.5, text: "b"), LyricLine(time: 62, text: "b")], "lrc")
let js = #"[{"duration":300,"syncedLyrics":"[00:01.00]wrong"},{"duration":201.0,"syncedLyrics":"[00:02.00]right"},{"duration":null,"plainLyrics":"p"}]"#
eq(LyricsService.read(Data(js.utf8), duration: 200), .synced([LyricLine(time: 2, text: "right")]), "picks recording")
eq(LyricsService.read(Data("[]".utf8), duration: 200), .notFound, "empty")
eq(QuickTimer.words(60), "1:00", "w60"); eq(QuickTimer.words(59.99), "1:00", "w59.99"); eq(QuickTimer.words(9.001), "0:09", "early tick"); eq(QuickTimer.words(0), "0:00", "w0")
func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
// No second is skipped, polled as a view would see it.
do { let t = QuickTimer(); var seen: [String] = []; var ended = 0; t.onFinish = { _ in ended += 1 }
  t.start(minutes: 4.37/60); let end = Date().addingTimeInterval(5.2)
  while Date() < end { spin(0.02); if t.isRunning, seen.last != t.formatted { seen.append(t.formatted) } }
  eq(seen.filter{$0 != "0:00"}, ["0:05","0:04","0:03","0:02","0:01"], "every second"); eq(ended, 1, "ends once") }
// Side by side
do { let t = QuickTimer(); var done: [String] = []; t.onFinish = { done.append($0) }
  t.startPomodoro(.init(focus: 25, shortBreak: 5, longBreak: 15, rounds: 4))
  let id = t.start(minutes: 1.5/60, name: "Pasta"); eq(id != nil, true, "side id"); eq(t.kind, .focus(round: 1), "focus stays")
  t.pause(); spin(3); eq(done, ["Pasta"], "side ends while front paused"); eq(t.isPaused, true, "front still paused"); t.resume(); eq(t.isPaused, false, "resume"); t.cancel(); eq(t.isRunning, false, "stop") }
do { let t = QuickTimer(); t.start(minutes: 30, name: "Laundry"); eq(t.start(minutes: 3, name: "Tea"), nil, "sooner goes in front")
  eq(t.name, "Tea", "tea"); eq(t.others.map(\.name), ["Laundry"], "laundry aside"); t.start(minutes: 60, name: "Cake"); eq(t.others.map(\.name), ["Laundry", "Cake"], "order")
  t.bringForward(t.others[1].id); eq(t.name, "Cake", "forward"); eq(t.others.map(\.name), ["Tea", "Laundry"], "back"); eq(t.total, 3600, "total")
  t.pause(); t.bringForward(t.others[0].id); eq(t.name, "Tea", "f2"); eq(t.others.first{$0.name=="Cake"}?.paused != nil, true, "keeps pause")
  t.cancel(); eq(t.name, "Laundry", "next"); t.cancelOther(t.others[0].id); t.cancel(); eq(t.isRunning, false, "empty") }
do { let t = QuickTimer(); t.start(minutes: 1.2/60, name: "A"); t.start(minutes: 1.2/60, name: "B"); var d: [String] = []; t.onFinish = { d.append($0) }; spin(4); eq(d.sorted(), ["A","B"], "both ring"); eq(t.isRunning, false, "done") }
// Paste in order: keys at these times, and an app that reads the clipboard a while after each
func pasted(at keys: [Double], reads late: Double, _ things: [String] = ["one", "two", "three"]) -> [String] {
  var order = PasteOrder(count: things.count), board = things[0], out: [String] = [], events: [(Double, String)] = []
  for (i, t) in keys.enumerated() { events += [(t, "key"), (t + late, "read")]; if i + 1 == keys.count || keys[i + 1] > t + 1.5 { events.append((t + 1.5, "rest")) } }
  for (_, what) in events.sorted(by: { $0.0 < $1.0 }) {
    switch what {
    case "key": if !order.isDone, let i = order.press() { board = things[i] }
    case "rest": if let i = order.rest() { board = things[i] }
    default: out.append(board) } }
  return out }
let three = ["one", "two", "three"]
for (keys, late) in [([0, 0.6, 1.2], 0.0), ([0, 0.6, 1.2], 0.59), ([0, 0.2, 0.4], 0.01), ([0, 0.2, 0.4], 0.19), ([0, 3, 6], 0.02), ([0, 3, 6], 1.4), ([0, 0.3, 5], 0.25), ([0, 1.6, 1.8], 0.15)] { eq(pasted(at: keys, reads: late), three, "in order \(keys) read after \(late)") }
eq(pasted(at: [0, 0.4, 0.8, 1.2], reads: 0.1), three + ["three"], "the last one stays")
do { var o = PasteOrder(count: 2); eq(o.next, 0, "first"); _ = o.press(); eq(o.next, 1, "second is next"); eq(o.isDone, false, "one to go"); _ = o.press(); eq(o.isDone, true, "done") }
// Long texts in blocks
func joined(_ p: TextPieces) -> String { p.list.map(\.text).joined(separator: "\n") }
do {
  eq(TextPieces("").list.count, 0, "nothing"); eq(TextPieces("one line").list.map(\.text), ["one line"], "one line"); eq(TextPieces("a\n\nb\n").list.map(\.text), ["a\n\nb\n"], "short stays whole"); eq(TextPieces("a\r\nb").list.map(\.text), ["a\nb"], "Windows lines")
  let long = (1...6000).map { "Line \($0) of a long note" }.joined(separator: "\n"), p = TextPieces(long)
  eq(joined(p), long, "nothing lost"); eq(p.list.count, 150, "blocks"); eq(p.list.allSatisfy { $0.text.split(separator: "\n").count == 40 }, true, "forty lines each"); eq(p.size, long.utf8.count, "size")
  var q = TextPieces(); var from = long.startIndex
  while from < long.endIndex { let to = long.index(from, offsetBy: Int.random(in: 1...700), limitedBy: long.endIndex) ?? long.endIndex; q.append(String(long[from..<to])); from = to }
  eq(joined(q), long, "in scraps"); eq(q.list.map(\.text), p.list.map(\.text), "the same blocks"); eq(Set(q.list.map(\.id)).count, q.list.count, "each its own number")
  let before = q.list; q.append("\nmore"); eq(Array(q.list.prefix(before.count - 1)), Array(before.prefix(before.count - 1)), "only the end changes")
  q.keep(50_000); eq(q.size <= 50_000 && q.size > 45_000, true, "lets go of the oldest"); eq(q.list.last!.text.hasSuffix("more"), true, "keeps the end"); eq(q.list.first!.id > 0, true, "and their numbers")
  let endless = String(repeating: "word ", count: 5000), e = TextPieces(endless); eq(e.list.map(\.text).joined(), endless, "an endless line, nothing lost"); eq(e.list.allSatisfy { $0.text.utf8.count <= 4000 && $0.text.hasSuffix("word ") }, true, "cut after words")
  let family = String(repeating: "👨‍👩‍👧‍👦", count: 900), f = TextPieces(family); eq(f.list.map(\.text).joined(), family, "families stay together"); eq(f.list.allSatisfy { $0.text.count * 25 == $0.text.utf8.count }, true, "none torn apart")
  let mixed = (0..<900).map { $0 % 7 == 0 ? "" : $0 % 50 == 3 ? String(repeating: "é€ ", count: 1500) : "x\($0)" }.joined(separator: "\n"), m = TextPieces(mixed); eq(m.list.map(\.text).joined().filter { $0 != "\n" }, mixed.filter { $0 != "\n" }, "mixed"); eq(m.list.dropLast().contains { $0.text.isEmpty }, false, "no empty blocks")
  let t = Date(); for _ in 0..<5 { _ = TextPieces(long) }; print(String(format: "160,000 letters in blocks: %.1f ms", Date().timeIntervalSince(t) * 200))
}
print(bad == 0 ? "ALL \(n) PASS" : "\(bad) of \(n) failed")
