import Foundation

var passed = 0, failed = 0
func check(_ what: String, _ ok: Bool, _ got: Any = "") { if ok { passed += 1 } else { failed += 1; print("✗ \(what): \(got)") } }
func same<T: Equatable>(_ what: String, _ a: T, _ b: T) { check(what, a == b, "\(a) instead of \(b)") }

// MARK: Hashes, for the tests only
func rotate(_ x: UInt32, _ n: UInt32) -> UInt32 { x << n | x >> (32 - n) }
func padded(_ m: [UInt8]) -> [UInt8] { var p = m + [0x80]; while p.count % 64 != 56 { p.append(0) }; return p + (0..<8).map { UInt8(truncatingIfNeeded: UInt64(m.count * 8) >> UInt64(56 - 8 * $0)) } }
func sha1(_ m: [UInt8]) -> [UInt8] {
    var h: [UInt32] = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0]; let p = padded(m)
    for c in stride(from: 0, to: p.count, by: 64) {
        var w = (0..<16).map { i in (0..<4).reduce(UInt32(0)) { $0 << 8 | UInt32(p[c + i * 4 + $1]) } }
        for i in 16..<80 { w.append(rotate(w[i-3] ^ w[i-8] ^ w[i-14] ^ w[i-16], 1)) }
        var (a, b, cc, d, e) = (h[0], h[1], h[2], h[3], h[4])
        for i in 0..<80 {
            let (f, k): (UInt32, UInt32) = i < 20 ? (b & cc | ~b & d, 0x5A827999) : i < 40 ? (b ^ cc ^ d, 0x6ED9EBA1) : i < 60 ? (b & cc | b & d | cc & d, 0x8F1BBCDC) : (b ^ cc ^ d, 0xCA62C1D6)
            let t = rotate(a, 5) &+ f &+ e &+ k &+ w[i]; e = d; d = cc; cc = rotate(b, 30); b = a; a = t
        }
        h[0] &+= a; h[1] &+= b; h[2] &+= cc; h[3] &+= d; h[4] &+= e
    }
    return h.flatMap { v in (0..<4).map { UInt8(truncatingIfNeeded: v >> UInt32(24 - 8 * $0)) } }
}
func primes(_ n: Int) -> [Int] { var l: [Int] = [], i = 2; while l.count < n { if l.allSatisfy({ i % $0 != 0 }) { l.append(i) }; i += 1 }; return l }
/// The first 32 bits of the fractional part, without rounding mistakes: whole-number roots.
func rootBits(_ p: Int, cube: Bool) -> UInt32 {
    // floor(root * 2^32) by halving, in 128 bits made of Decimal.
    var lo: UInt64 = 0, hi: UInt64 = 1 << 37
    let goal = Decimal(p) * (cube ? pow(Decimal(2), 96) : pow(Decimal(2), 64))
    while hi - lo > 1 { let mid = (lo + hi) / 2, d = Decimal(mid); if (cube ? d * d * d : d * d) <= goal { lo = mid } else { hi = mid } }
    return UInt32(truncatingIfNeeded: lo)
}
let K = primes(64).map { rootBits($0, cube: true) }, H0 = primes(8).map { rootBits($0, cube: false) }
func sha256(_ m: [UInt8]) -> [UInt8] {
    var h = H0; let p = padded(m)
    func rr(_ x: UInt32, _ n: UInt32) -> UInt32 { x >> n | x << (32 - n) }
    for c in stride(from: 0, to: p.count, by: 64) {
        var w = (0..<16).map { i in (0..<4).reduce(UInt32(0)) { $0 << 8 | UInt32(p[c + i * 4 + $1]) } }
        for i in 16..<64 { let a = w[i-15], b = w[i-2]; w.append(w[i-16] &+ (rr(a,7) ^ rr(a,18) ^ a >> 3) &+ w[i-7] &+ (rr(b,17) ^ rr(b,19) ^ b >> 10)) }
        var v = h
        for i in 0..<64 {
            let s1 = rr(v[4],6) ^ rr(v[4],11) ^ rr(v[4],25), ch = v[4] & v[5] ^ ~v[4] & v[6], t1 = v[7] &+ s1 &+ ch &+ K[i] &+ w[i]
            let s0 = rr(v[0],2) ^ rr(v[0],13) ^ rr(v[0],22), maj = v[0] & v[1] ^ v[0] & v[2] ^ v[1] & v[2]
            v = [t1 &+ s0 &+ maj, v[0], v[1], v[2], v[3] &+ t1, v[4], v[5], v[6]]
        }
        for i in 0..<8 { h[i] &+= v[i] }
    }
    return h.flatMap { v in (0..<4).map { UInt8(truncatingIfNeeded: v >> UInt32(24 - 8 * $0)) } }
}
func hmac(_ hash: ([UInt8]) -> [UInt8], _ key: [UInt8], _ text: [UInt8]) -> [UInt8] {
    var k = key.count > 64 ? hash(key) : key; while k.count < 64 { k.append(0) }
    return hash(k.map { $0 ^ 0x5c } + hash(k.map { $0 ^ 0x36 } + text))
}
func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }
same("sha256", hex(sha256(Array("abc".utf8))), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
func sign(_ h: OneTimeCode.Hash, _ k: [UInt8], _ m: [UInt8]) -> [UInt8] { h == .sha1 ? hmac(sha1, k, m) : hmac(sha256, k, m) }

// MARK: One-time codes (RFC 6238, appendix B)
var code = OneTimeCode(issuer: "Test", account: "me", secret: "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"); code.digits = 8
for (time, want) in [(59, "94287082"), (1111111109, "07081804"), (1111111111, "14050471"), (1234567890, "89005924"), (2000000000, "69279037"), (20000000000, "65353130")] { same("totp \(time)", code.code(at: Date(timeIntervalSince1970: Double(time)), sign: sign), want) }
var long = OneTimeCode(issuer: "", account: "x", secret: "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZA"); long.digits = 8; long.hash = .sha256
same("totp sha256", long.code(at: Date(timeIntervalSince1970: 59), sign: sign), "46119246")
let link = OneTimeCode(link: "otpauth://totp/ACME%20Co:john@example.com?secret=HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ&issuer=ACME%20Co&algorithm=SHA1&digits=6&period=30")
same("link issuer", link?.issuer, "ACME Co"); same("link account", link?.account, "john@example.com"); check("bad link", OneTimeCode(link: "https://a.b/?secret=AAAAAAAA") == nil)
check("no secret", OneTimeCode(link: "otpauth://totp/A?issuer=b") == nil); check("bad secret", OneTimeCode.bytes("1889") == nil); check("spaces", OneTimeCode.bytes("gezd gnbv gy3t qojq")?.count == 10)
same("spaced", OneTimeCode.spaced("123456"), "123 456"); same("left", code.secondsLeft(at: Date(timeIntervalSince1970: 59)), 1)

// MARK: Passwords
check("words", PasswordRecipe.list.count > 420, PasswordRecipe.list.count); check("plain words", PasswordRecipe.list.allSatisfy { $0.allSatisfy { $0.isLowercase && $0.isASCII } && $0.count >= 3 })
var recipe = PasswordRecipe()
for length in [8, 20, 64] { recipe.length = length; for _ in 0..<200 { let p = recipe.make(); check("password", p.count == length && p.contains(where: \.isNumber) && p.contains(where: \.isUppercase) && p.contains(where: \.isLowercase) && p.contains { "!@#$%&*-_=+?".contains($0) } && !p.contains { "lI1O0".contains($0) }, p) } }
recipe.length = 20; check("strong", recipe.strength > 110, recipe.strength); recipe.words = true; same("phrase", recipe.make().split(separator: "-").count, 5); check("phrase strength", recipe.strength > 40, recipe.strength)

// MARK: Secrets
for (text, want) in [("4242 4242 4242 4242", SecretText.Kind.card as SecretText.Kind?), ("4242424242424241", nil), ("5555-5555-5555-4444", .card), ("2027-01-02 12:30", nil), ("+49 170 1234567", nil), ("0000000000000000", nil), ("ghp_" + String(repeating: "a1", count: 18), .key), ("sk-hello", nil), ("a normal sentence with words", nil), ("-----BEGIN RSA PRIVATE KEY-----\nabc\n-----END RSA PRIVATE KEY-----", .key), ("https://example.com/AKIA", nil)] { same("secret \(text.prefix(20))", SecretText.kind(of: text), want) }

// MARK: Text
let s = TextSense.stats("The cat sat on the mat. It was happy!\n\nReally?")
same("words", s.words, 10); same("sentences", s.sentences, 3); same("lines", s.lines, 3); check("easy", s.ease! > 90); same("empty", TextSense.stats(""), TextSense.Stats())
same("syllables", ["cat", "table", "happy", "the", "banana", "jumped", "wanted", "readability", "like"].map(TextSense.syllables), [1, 2, 2, 1, 3, 1, 2, 5, 1])
check("hard", TextSense.stats("Notwithstanding the aforementioned considerations, institutional representatives characteristically overestimate organisational capabilities.").ease! < 10)
func rebuilt(_ p: [TextSense.Piece], _ out: TextSense.Piece.Kind) -> String { p.filter { $0.kind != out }.map(\.text).joined() }
for (a, b) in [("The quick brown fox", "The slow brown fox jumps"), ("", "new"), ("old", ""), ("same", "same"), ("a\nb\nc", "a\nc\nd"), ("x y z x y z", "y z x y"), ("Äpfel und Birnen 🍐", "Apfel und Birnen 🍐🍎")] {
    let p = TextSense.difference(from: a, to: b); same("old of \(a)", rebuilt(p, .new), a); same("new of \(b)", rebuilt(p, .gone), b); check("no doubles", zip(p, p.dropFirst()).allSatisfy { $0.kind != $1.kind })
}
let big = (0..<6000).map { "line \($0) with words" }.joined(separator: "\n"), changed = big.replacingOccurrences(of: "line 3000 ", with: "row 3000 ")
let begun = Date(), bigDiff = TextSense.difference(from: big, to: changed); same("big", rebuilt(bigDiff, .gone), changed); check("quick", Date().timeIntervalSince(begun) < 3, Date().timeIntervalSince(begun))

// MARK: Renaming
func f(_ n: String) -> RenameRules.File { .init(url: URL(fileURLWithPath: "/tmp/Trip/" + n), date: Date(timeIntervalSince1970: 1_700_000_000)) }
var rules = RenameRules(); rules.pattern = "{folder} {nn}"
same("number", rules.names(for: [f("a.JPG"), f("b.png"), f("c")]), ["Trip 01.JPG", "Trip 02.png", "Trip 03"])
rules = RenameRules(pattern: "{date} {name}", find: "img", replace: "photo", letters: .title); same("find", rules.names(for: [f("IMG_12.jpg")]), ["2023-11-14 Photo_12.jpg"])
rules = RenameRules(find: "(\\d+)", replace: "<$1>", usesRegex: true); same("regex", rules.names(for: [f("a12b.txt")]), ["a<12>b.txt"]); rules.find = "("; same("broken regex", rules.names(for: [f("a(.txt")]), ["a(.txt"])
rules = RenameRules(pattern: "../{name}"); same("no way out", rules.names(for: [f("x.txt")]), ["-x.txt"]); rules.pattern = "{name}"; same("name with marks", rules.names(for: [f("{n}.txt")]), ["{n}.txt"]); rules.pattern = "."; same("only a dot", rules.names(for: [f("x.txt")]), ["x.txt"])
let urls = ["a.txt", "B.txt", "c.txt"].map { URL(fileURLWithPath: "/t/" + $0) }
same("troubles", RenameRules.troubles(urls, ["x.txt", "X.txt", "d.txt"]) { $0.lastPathComponent == "d.txt" }, [.twice, .twice, .taken]); same("swap", RenameRules.troubles(urls, ["b.txt", "a.txt", "c.txt"]) { _ in true }, [.none, .none, .none])

// MARK: Snippets
let uk = Locale(identifier: "en_GB"), day = Date(timeIntervalSince1970: 1_700_000_000)
same("date", SnippetBook.fill("On {isodate}.", now: day, locale: uk).text, "On 2023-11-14."); same("cursor", SnippetBook.fill("Dear {cursor},\nBye", now: day).back, 5); same("clipboard", SnippetBook.fill("<{clipboard}>", clipboard: "{date}").text, "<{date}>")
same("unknown", SnippetBook.fill("a {b} {c", now: day).text, "a {b} {c"); check("later", SnippetBook.fill("{date+7}", now: day, locale: uk).text.contains("21 Nov"), SnippetBook.fill("{date+7}", now: day, locale: uk).text)
let list = [Snippet(trigger: ";s", text: "1"), Snippet(trigger: ";;s", text: "2"), Snippet(trigger: "x", text: "3")]
same("longest", SnippetBook.match("hey;;s", in: list)?.text, "2"); same("single letters don't", SnippetBook.match("x", in: list), nil)
var tail = TypedTail(); tail.type("ab"); tail.delete(); tail.type("c"); same("tail", tail.text, "ac"); tail.type("\r"); same("newline", tail.text, ""); tail.type(String(repeating: "z", count: 99)); same("short memory", tail.text.count, 32)

// MARK: Feeds
let rss = "<?xml version=\"1.0\"?><rss><channel><title>The News</title><link>https://n.example</link><item><title><![CDATA[Cats &amp; <b>dogs</b>]]></title><link>https://n.example/1</link><pubDate>Tue, 14 Nov 2023 22:13:20 +0000</pubDate></item><item><title>It&amp;#39;s</title><guid>https://n.example/2</guid></item><item><title>Bad</title><link>javascript:alert(1)</link></item></channel></rss>"
let feed = FeedParser.read(Data(rss.utf8)); same("feed title", feed.title, "The News"); same("titles", feed.items.map(\.title), ["Cats & dogs", "It's"]); same("date", feed.items[0].date, day); same("guid", feed.items[1].link, "https://n.example/2")
let atom = "<feed xmlns=\"http://www.w3.org/2005/Atom\"><title>Blog</title><entry><title>One</title><link rel=\"edit\" href=\"https://b/edit\"/><link href=\"https://b.example/one\"/><updated>2023-11-14T22:13:20Z</updated></entry></feed>"
let blog = FeedParser.read(Data(atom.utf8)); same("atom", blog.items.map(\.link), ["https://b.example/one"]); same("atom date", blog.items[0].date, day); same("short name", FeedParser.read(Data(rss.replacingOccurrences(of: "The News", with: "Hacker News: Front Page").utf8)).title, "Hacker News"); same("rubbish", FeedParser.read(Data("<html>no".utf8)).items.count, 0); same("merge", FeedParser.merge([feed.items, blog.items, feed.items]).count, 3)
let quote = Quote.read(Data("{\"chart\":{\"result\":[{\"meta\":{\"symbol\":\"AAPL\",\"shortName\":\"Apple Inc.\",\"regularMarketPrice\":200.5,\"chartPreviousClose\":190,\"currency\":\"USD\"},\"indicators\":{\"quote\":[{\"close\":[190,null,195.5,200.5]}]}}]}}".utf8))
same("points", quote?.points, [190, 195.5, 200.5]); check("change", abs(quote!.change - 0.05526) < 0.0001); same("symbols", ["btc", "eur/usd", "aapl", "^gspc", "btc/eur"].map(Quote.symbol), ["BTC-USD", "EURUSD=X", "AAPL", "^GSPC", "BTC-EUR"])

// MARK: Putting a scrolled page together
struct Dice: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s } }
var dice = Dice(s: 7)
func page(_ rows: Int) -> [RowPrint] { var l: [RowPrint] = []; while l.count < rows { if Int.random(in: 0..<3, using: &dice) == 0 { for _ in 0..<Int.random(in: 4..<14, using: &dice) { l.append(.init(parts: .init(repeating: 250, count: 16))) } } else { for _ in 0..<9 { l.append(.init(parts: (0..<16).map { _ in UInt8.random(in: 60...250, using: &dice) })) } } }; return Array(l.prefix(rows)) }
let whole = page(3000), head = page(40), foot = page(30)
func view(_ at: Int) -> [RowPrint] { head + Array(whole[at..<(at + 430)]) + foot }
for shift in [1, 7, 60, 200, 350] { let m = Seams.match(view(500), view(500 + shift)); check("shift \(shift)", m?.shift == shift && (m?.header ?? 0) >= 40 && (m?.footer ?? 0) >= 30, m as Any) }
same("still", Seams.match(view(9), view(9))?.shift, 0); check("elsewhere", Seams.match(view(0), view(2000)) == nil, Seams.match(view(0), view(2000)) as Any)
let stripes = (0..<400).map { y in RowPrint(parts: (0..<16).map { _ in y % 20 < 2 ? 20 : 240 }) }.enumerated().map { y, row in RowPrint(parts: row.parts.enumerated().map { x, v in x < 8 || y % 20 < 2 ? v : 120 }) }
check("nothing to go by", Seams.match(Array(stripes[0..<300]), Array(stripes[7..<307])) == nil)

// MARK: Colours
check("black on white", abs(Contrast.ratio("#000", "#FFFFFF")! - 21) < 0.001); check("grey", abs(Contrast.ratio("#767676", "#FFFFFF")! - 4.54) < 0.01); check("bad", Contrast.ratio("#12", "#fff") == nil)

// MARK: Equaliser
func loud(_ settings: EqualiserSettings, _ hertz: Double, level: Double = 0.1) -> Double {
    var e = EqualiserEngine(); e.set(settings, rate: 48000); var top = 0.0
    for i in 0..<48000 { let v = Float(level * sin(2 * .pi * hertz * Double(i) / 48000)); let (l, r) = e.run(v, v); if i > 24000 { top = max(top, Double(l)) }; if l != r { return -1 } }
    return 20 * log10(top / level)
}
var eq = EqualiserSettings(); check("flat", abs(loud(eq, 1000)) < 0.01, loud(eq, 1000)); eq.gains[5] = 6; check("lifted", abs(loud(eq, 1000) - 6) < 0.1, loud(eq, 1000)); check("elsewhere", abs(loud(eq, 60)) < 0.2, loud(eq, 60)); eq.gains = .init(repeating: -12, count: 10); check("lowered", loud(eq, 1000) < -12)
eq = EqualiserSettings(boost: 2); check("twice", abs(loud(eq, 440) - 6.02) < 0.1, loud(eq, 440)); eq.boost = 3; eq.gains = .init(repeating: 12, count: 10); check("never too loud", 0.9 * pow(10, loud(eq, 440, level: 0.9) / 20) <= 0.9701)
var odd = EqualiserEngine(); odd.set(eq, rate: 48000); _ = odd.run(.nan, 1); check("recovers", odd.run(0.1, 0.1).0.isFinite); var mono = EqualiserEngine(); mono.set(EqualiserSettings(mono: true), rate: 44100); let m = mono.run(1, 0); same("mono", m.0, m.1)
check("high band at a low rate", Biquad.peak(16000, gain: 6, rate: 16000).b0 == 1)

// MARK: Hours and habits
let t0 = Date(timeIntervalSince1970: 1_700_000_000), spans = [WorkSpan(project: "A", start: t0, end: t0 + 5400), WorkSpan(project: "=B, \"x\"", start: t0 + 6000, end: t0 + 6600)]
same("total", HoursLog.total(spans, "A"), 5400); same("since", HoursLog.total(spans, since: t0 + 3600), 2400); same("clock", HoursLog.clock(5400), "1:30")
var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
let csv = HoursLog.csv(spans, [Expense(project: "A", what: "train", amount: 12.5, date: t0 + 100)], rate: ["A": 80], calendar: utc).components(separatedBy: "\r\n")
same("csv", csv[1], "2023-11-14,A,22:13,23:43,1.50,120.00,"); same("csv cost", csv[2], "2023-11-14,A,,,,12.50,train"); check("csv safe", csv[3].contains("\"'=B, \"\"x\"\"\""), csv[3])
for (t, a, w) in [("12.50 train to Leeds", 12.5, "train to Leeds"), ("coffee €3,80", 3.8, "coffee")] { let e = HoursLog.expense(t); check("expense \(t)", e?.amount == a && e?.what == w) }; check("no amount", HoursLog.expense("lunch with Sam") == nil)
var water = Habit(name: "Water", symbol: "drop", goal: 2); for d in 1...3 { water.add(2, t0 - Double(d) * 86400) }; same("streak", water.streak(t0, utc), 3); water.add(1, t0); same("not yet", water.streak(t0, utc), 3); water.add(1, t0); same("today", water.streak(t0, utc), 4); water.add(-9, t0); same("never below", water.count(t0), 0)

// MARK: Signed addresses (Amazon's own example)
let place = CloudPlace(endpoint: "https://s3.amazonaws.com", region: "us-east-1", bucket: "examplebucket", key: "AKIAIOSFODNN7EXAMPLE")
let signed = place.signed("GET", "test.txt", secret: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY", seconds: 86400, at: Date(timeIntervalSince1970: 1369353600), hash: sha256) { hmac(sha256, $0, $1) }
// (Worked out with Python's hmac for this path-style address.)
let wantedSignature = ProcessInfo.processInfo.environment["S3SIG"] ?? "733255ef022bec3f2a8701cd61d4b371f3f28c9f193a1f02279211d48d5193d7"
check("signed", signed?.absoluteString.hasSuffix(wantedSignature) == true, signed as Any); same("escape", CloudPlace.escape("a b/ü+", keepsSlash: true), "a%20b/%C3%BC%2B")
same("public", CloudPlace(publicAddress: "cdn.example.com/").publicLink("a b.png")?.absoluteString, "https://cdn.example.com/a%20b.png")

// MARK: Meetings
let notes = MeetingNotes(lines: [.init(mine: false, at: 5, text: "Can you send the report by Friday?"), .init(mine: true, at: 0, text: "Hello there."), .init(mine: false, at: 7, text: "Thanks.")])
same("merged", notes.merged.map(\.text), ["Hello there.", "Can you send the report by Friday? Thanks."]); same("tasks", MeetingNotes.tasks("Can you send the report by Friday? Thanks. It was nice."), ["Can you send the report by Friday"]); check("markdown", notes.markdown(title: "T", date: "D").contains("- [ ] Can you send"))
for (u, n) in [("https://us02web.zoom.us/j/1", "Zoom"), ("https://meet.google.com/abc", "Google Meet")] { check(n, MeetingLink.isMeeting(URL(string: u)!) && MeetingLink.name(URL(string: u)!) == n) }; check("not a meeting", !MeetingLink.isMeeting(URL(string: "https://notzoom.us/j/1")!))

// MARK: Zooming along
let path = ZoomPath(events: [.init(at: 0, x: 0.1, y: 0.1, isClick: false), .init(at: 3, x: 0.9, y: 0.9, isClick: true), .init(at: 3.5, x: 0.9, y: 0.9, isClick: true)], length: 10), frames = path.frames(length: 10, rate: 60)
same("one visit", path.spans.count, 1); same("frames", frames.count, 600); check("out at first", frames[60].zoom < 1.01); check("in", frames[230].zoom > 1.8, frames[230].zoom); check("out again", frames[599].zoom < 1.01)
check("inside", frames.allSatisfy { $0.x - 0.5 / $0.zoom > -1e-9 && $0.x + 0.5 / $0.zoom < 1 + 1e-9 && $0.y + 0.5 / $0.zoom < 1 + 1e-9 }); check("smooth", zip(frames, frames.dropFirst()).allSatisfy { abs($0.zoom - $1.zoom) < 0.04 && abs($0.x - $1.x) < 0.04 }); same("no events", ZoomPath(events: [], length: 1).frames(length: 1, rate: 30).count, 30)

print("\(passed) checks\(failed > 0 ? ", \(failed) failed" : "")"); exit(failed > 0 ? 1 : 0)
