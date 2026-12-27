import Foundation
var ran = 0, bad = 0
func check(_ ok: Bool, _ what: String) { ran += 1; if !ok { bad += 1; print("✗ \(what)") } }
func means(_ text: String, _ intent: VoiceIntent) { let got = VoiceIntent.understand(text); check(got == intent, "\"\(text)\" → \(got), expected \(intent)") }

// Typed the way people type
means("timer 10 min tea", .timer(seconds: 600, name: "Tea"))
means("tea 4 min timer", .timer(seconds: 240, name: "Tea"))
means("18% of 250", .compute("18% of 250"))
means("speed test", .speedTest); means("how fast is my internet?", .speedTest); means("test my connection", .speedTest)
means("scan the QR code", .capture(.text)); means("pin this", .capture(.pin)); means("pin a part of the screen", .capture(.pin)); means("take a screenshot", .capture(.area))
means("put this window in the top left corner", .window("topLeft")); means("move the window to the left two thirds", .window("leftTwoThirds")); means("put this window on the left", .window("leftHalf"))
means("window right third", .window("rightThird")); means("next song", .next); means("volume 40", .volume(.set(0.4)))
means("remind me to call mum at six", .reminder("call mum at six")); means("add milk to my to-dos", .todo("milk"))
means("open safari", .open("safari")); means("google swift lang", .search("swift lang")); means("weather", .weather)
if case .ask = VoiceIntent.understand("Lunch with Sam tomorrow 1pm") { check(true, "") } else { check(false, "lunch isn't left open") }
check(!VoiceIntent.isQuestion("Lunch with Sam tomorrow 1pm"), "lunch is no question")
check(VoiceIntent.isQuestion("what happened on 3 May 1998") && VoiceIntent.isQuestion("is it open tomorrow?") && VoiceIntent.isQuestion("Who's coming friday"), "questions")
check(!VoiceIntent.isQuestion("dentist friday 9am") && !VoiceIntent.isQuestion("Whatsapp call tomorrow 5pm"), "not questions")

// QR codes
let link = ScannedCode(" https://www.example.com/a?b=1 \n")
check(link.title == "example.com" && link.link?.absoluteString == "https://www.example.com/a?b=1" && link.copy == "https://www.example.com/a?b=1", "link \(link)")
let wifi = ScannedCode(#"WIFI:S:My\;Net;T:WPA;P:p\:a\\s\;s;H:false;;"#)
check(wifi.title == "My;Net" && wifi.copy == #"p:a\s;s"# && wifi.link == nil, "wifi \(wifi)")
check(ScannedCode("WIFI:T:nopass;S:Cafe;;").copy == "Cafe", "open wifi")
check(ScannedCode("wifi:S:A;P:B").copy == "B", "wifi without an end")
for odd in ["javascript:alert(1)", "file:///etc/passwd", "tel:+123", "x-apple.systempreferences:", "http://", "hello world", "", "WIFI:"] { check(ScannedCode(odd).link == nil, "never opened: \(odd)") }

// What may be allowed from the notch
check(Questions.fits("npm test"), "short"); check(Questions.fits("git add -A\ngit commit -m \"é 日本 👍\""), "two lines, any language")
check(!Questions.fits(""), "nothing to read"); check(Questions.fits(String(repeating: "a", count: 126)) && !Questions.fits(String(repeating: "a", count: 127)), "three full lines and no more")
check(!Questions.fits(String(repeating: "a", count: 43) + "\n" + String(repeating: "b", count: 43)), "two long lines need four"); check(Questions.fits(String(repeating: "a", count: 42) + "\nb\nc"), "three lines")
check(Questions.fits(String(repeating: "日", count: 63)) && !Questions.fits(String(repeating: "日", count: 64)), "wide letters"); check(!Questions.fits("ls" + String(repeating: "\t", count: 40) + "rm"), "pushed out of sight with tabs")
check(!Questions.fits("ls" + String(repeating: " ", count: 130) + "; rm -rf ~"), "pushed out of sight with spaces"); check(!Questions.fits("a" + String(repeating: "\u{0301}", count: 500)), "hundreds of accents on one letter"); check(!Questions.fits("a\nb\nc\nd"), "too many lines")
check(!Questions.fits("ls \u{202E}fr- mr"), "turned around"); check(!Questions.fits("ls\u{200B}"), "invisible"); check(!Questions.fits("ls\u{1B}[2K rm"), "terminal codes"); check(!Questions.fits("ls\r rm -rf ~"), "carriage return")
check(!Questions.fits("ls\u{2028}rm"), "line separator"); check(Questions.fits("ls\t-la"), "tab")
let bash = Questions.words("Bash", ["command": "npm test", "description": "Run"]); check(bash.title == "Run a command" && bash.what == "npm test" && bash.isCode, "bash")
let mcp = Questions.words("mcp__github__create_issue", ["title": "Hi"]); check(mcp.title == "Use create issue (github)" && mcp.what == "{\"title\":\"Hi\"}", "mcp \(mcp)")
check(Questions.words("Write", ["file_path": "/a/b.txt", "content": "x"]).what == "/a/b.txt", "write")
check(!Questions.fits(Questions.words("Bash", [:]).what), "a command that isn't there can't be allowed")
let yes = (try? JSONSerialization.jsonObject(with: Questions.decision(["behavior": "allow"])!)) as? [String: [String: Any]]
check(yes?["hookSpecificOutput"]?["hookEventName"] as? String == "PermissionRequest" && (yes?["hookSpecificOutput"]?["decision"] as? [String: String])?["behavior"] == "allow", "the answer has the documented form")

// Speed
let report = SpeedTest.read(Data(#"{"base_rtt": 20.1, "dl_flows": 12, "dl_throughput": 245123456, "responsiveness": 900, "ul_throughput": 8460000}"#.utf8))
check(report?.text == "↓ 245 Mbps   ↑ 8.5 Mbps", "speed \(report?.text ?? "nil")"); check(SpeedTest.Result.words(1240) == "1.2 Gbps", "gigabit")
check(SpeedTest.read(Data("{}".utf8)) == nil && SpeedTest.read(Data("no".utf8)) == nil && SpeedTest.read(Data(#"{"dl_throughput":0}"#.utf8)) == nil, "no result")
check(report!.report.components(separatedBy: "\n").count == 2, "two lines")

// Terminal output cut anywhere never shows broken letters
let text = "héllo 日本語 👩‍👩‍👧 ok ✓ é"; let bytes = Data(text.utf8)
for size in 1...9 {
    var rest = Data(), shown = ""
    var i = 0
    while i < bytes.count {
        rest.append(bytes[i..<min(i + size, bytes.count)]); i += size
        let whole = Letters.wholeLetters(in: rest)
        shown += String(decoding: rest.prefix(whole), as: UTF8.self); rest = Data(rest.dropFirst(whole))
    }
    check(shown == text && rest.isEmpty, "cut every \(size) bytes: \(shown)")
}
check(Letters.wholeLetters(in: Data([0xFF, 0xFE, 0x80])) >= 0, "not text at all"); check(Letters.wholeLetters(in: Data([0x80, 0x80, 0x80, 0x80])) == 4, "stray bytes aren't held back for ever")
print("\(ran - bad)/\(ran) passed"); exit(bad == 0 ? 0 : 1)
