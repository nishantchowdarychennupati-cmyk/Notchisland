import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

// The converter's own readers and writers: data, documents, e-books, subtitles and MP3.
var passed = 0, failed = 0
func check(_ name: String, _ got: String, _ want: String, line: Int = #line) {
    if got == want { passed += 1 } else { failed += 1; print("✗ \(name) (line \(line))\n    got  \(got.prefix(300).debugDescription)\n    want \(want.prefix(300).debugDescription)") }
}
func check(_ name: String, _ ok: Bool, line: Int = #line) { check(name, ok ? "yes" : "no", "yes", line: line) }
func file(_ text: String, _ type: String) -> DataFile { (try? DataTable.read(Data(text.utf8), type: type, name: "data")) ?? DataFile(tree: .text("unreadable"), name: "") }
func turned(_ text: String, _ from: String, _ to: DataTable.Format) -> String { file(text, from).text(as: to) }

// MARK: Tables and data
let people = "Name,Age,Note\nTea,3.5,\"with, comma\"\nCoffee,4,\"two\nlines\"\n"
check("csv to json", turned(people, "csv", .json).contains("\"Note\": \"with, comma\""))
check("numbers stay numbers", turned(people, "csv", .json).contains("\"Age\": 3.5"))
check("zeros in front stay", turned("code\n007\n12\n", "csv", .json).contains("\"007\""))
check("a long number isn't rounded", turned("[{\"id\": 12345678901234567890}]", "json", .csv).contains("12345678901234567890"))
check("csv there and back", turned(turned(people, "csv", .json), "json", .csv), turned(people, "csv", .csv))
check("csv by semicolons", turned("a;b\n1,5;x\n", "csv", .json).contains("\"b\": \"x\""))
for text in ["{\"a\": [1, 2.5, true, null, \"x: y\"], \"b\": {\"c\": \"no\", \"d\": \"\"}, \"e\": []}", "[{\"k\": \"# not a comment\"}, {\"k\": \" spaces \"}, {\"k\": \"12\"}, {\"k\": \"2026-01-05\"}]", "{\"multi\": \"one\\ntwo\\n\", \"tab\": \"a\\tb\", \"quote\": \"say \\\"hi\\\"\", \"uni\": \"Straße 東京\"}"] {
    let plain = turned(text, "json", .json)
    check("yaml there and back", turned(turned(text, "json", .yaml), "yaml", .json), plain)
    if text.hasPrefix("{"), !text.contains("null") { check("toml there and back", turned(turned(text, "json", .toml), "toml", .json), plain) }
}
check("yaml anchors", turned("base: &b {x: 1}\nuse:\n  <<: *b\n  y: 2\n", "yaml", .json).contains("\"x\": 1"))
check("yaml blocks", turned("a: |\n  one\n  two\nb: >\n  three\n  four\n", "yaml", .json).contains("\"one\\ntwo\\n\""))
check("toml tables", turned("[a.b]\nc = 1\n[[list]]\nn = 1\n[[list]]\nn = 2\n", "toml", .json).contains("\"list\": ["))
check("xml", turned("<r><p id=\"1\">x</p><p id=\"2\">y</p></r>", "xml", .json).contains("\"y\""))
check("sql quotes", turned("name\nO'Brien\n", "csv", .sql).contains("'O''Brien'"))
check("markdown table", turned("| a | b |\n|---|---|\n| 1 | x \\| y |\n", "md", .csv), "a,b\r\n1,x | y\r\n")
do {
    let book = try Spreadsheet.write(file(people, "csv").tables), back = try Spreadsheet.read(book)
    check("excel there and back", DataFile(tables: back).text(as: .csv), turned(people, "csv", .csv))
} catch { check("excel: \(error)", false) }

// MARK: Documents
func html(_ markdown: String) -> String { Prose(markdown: markdown).htmlBody().replacingOccurrences(of: "\n", with: "") }
check("bold in a word", html("a**b**c *d*"), "<p>a<strong>b</strong>c <em>d</em></p>")
check("not bold", html("2 * 3 * 4 and snake_case_name"), "<p>2 * 3 * 4 and snake_case_name</p>")
check("code keeps its signs", html("`a < b`"), "<p><code>a &lt; b</code></p>")
check("a table after a line", html("Words\n| a | b |\n|---|---|\n| 1 | 2 |").contains("<table>"))
check("list in a list", html("- a\n  - b\n- c").components(separatedBy: "<ul>").count == 3)
check("link", html("[x](https://a.b/c?d=1&e=2)"), "<p><a href=\"https://a.b/c?d=1&amp;e=2\">x</a></p>")
check("no script gets through", !Prose(html: "<p>a</p><script>alert(1)</script>").htmlBody().contains("alert"))
let letter = "# Title\n\nSome **bold** and *slanted* words with `code`.\n\n1. First\n2. Second\n\n- [x] done\n- [ ] open\n\n> Quoted\n\n| a | b |\n| - | - |\n| 1 | 2 |\n\n```\nlet x = 1\n```\n"
let once = Prose(markdown: letter).markdown()
check("markdown there and back", Prose(markdown: once).markdown(), once)
check("word there and back", ((try? Prose(docx: Prose(markdown: letter).docx(name: "x") { _ in nil }))?.markdown() ?? "unreadable"), once)
check("e-book there and back", ((try? Prose(epub: Prose(markdown: letter).epub(name: "x")))?.text() ?? "unreadable").contains("Some bold and slanted words"))
var slides = Prose(html: "<p>•First</p><p>•Second</p><p>Words</p>")
slides.gatherBullets()
check("bullets that are letters", slides.markdown(), "- First\n- Second\n\nWords\n")

// MARK: What Quick Look leaves out of Office files
let look = "<html><head></head><style>.a {font-family:\"Calibri\"} .b {font-family:\"Arial\"}</style><table><tr><td><div style=\"max-width:144px;\"><p>x</p></div></td></tr></table>"
let mended = OfficePage.mended(look, font: "Aptos") { $0 == "Arial" }
check("columns keep their width", mended.contains("<td><div style=\"width:144px;max-width:144px;"))
check("a missing font gets something close", mended.contains("font-family:\"Calibri\",\"Helvetica Neue\",sans-serif"))
check("a font that's there stays", mended.contains("font-family:\"Arial\"}"))
check("the page has the font of the file", mended.contains("body{font-family:\"Aptos\",\"Helvetica Neue\",sans-serif}</style></head>"))
check("serifs stay serifs", OfficePage.standIn(for: "Cambria") + OfficePage.standIn(for: "MS Sans Serif"), "\"Times New Roman\",serif\"Helvetica Neue\",sans-serif")
let theme = "<a:theme xmlns:a=\"a\"><a:themeElements><a:fontScheme><a:majorFont><a:latin typeface=\"Aptos Display\"/></a:majorFont><a:minorFont><a:latin typeface=\"Aptos\"/></a:minorFont></a:fontScheme></a:themeElements></a:theme>"
func word(_ fonts: String, _ normal: String = "") -> Data {
    let styles = "<w:styles xmlns:w=\"w\"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts \(fonts)/></w:rPr></w:rPrDefault></w:docDefaults><w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/>\(normal)</w:style><w:style w:type=\"paragraph\" w:styleId=\"B\"/></w:styles>"
    return MiniZip.write([MiniZip.Entry(name: "word/styles.xml", data: Data(styles.utf8)), MiniZip.Entry(name: "word/theme/theme1.xml", data: Data(theme.utf8))])
}
check("the font of the theme", OfficePage.font(of: word("w:asciiTheme=\"minorHAnsi\"")) ?? "none", "Aptos")
check("the font by name", OfficePage.font(of: word("w:ascii=\"Garamond\"")) ?? "none", "Garamond")
check("the font of the Normal style", OfficePage.font(of: word("w:ascii=\"Garamond\"", "<w:rPr><w:rFonts w:ascii=\"Verdana\"/></w:rPr>")) ?? "none", "Verdana")
check("old files have none", OfficePage.font(of: Data([0xD0, 0xCF])) == nil)

// MARK: Subtitles
let srt = "1\n00:00:01,000 --> 00:00:02,500\nHello & <i>there</i>\nSecond line\n\n2\n01:00:03,250 --> 01:00:05,000\nBye\n\n"
let first = Subtitles(srt, type: "srt")!.text(as: .srt)
for (name, format) in [("vtt", Subtitles.Format.vtt), ("ass", .ass), ("sbv", .sbv), ("ttml", .ttml)] {
    let there = Subtitles(srt, type: "srt")!.text(as: format), back = Subtitles(there, type: name)?.text(as: .srt) ?? "unreadable"
    check("srt to \(name) and back", back.replacingOccurrences(of: "</?i>", with: "", options: .regularExpression), first.replacingOccurrences(of: "</?i>", with: "", options: .regularExpression))
}
check("lines of one moment stay together", Subtitles("[00:01.00]Hallo\n[00:01.00]Hello\n[00:03.00]Next", type: "lrc")!.text(as: .srt).contains("Hallo\nHello\n"))
let spoken = Subtitles(words: [("Hello", 0.0, 0.4), ("there.", 0.5, 0.9), ("Again", 4.0, 4.4)])
check("speech is cut at the pause", spoken.text(as: .srt).contains("00:00:04,000 --> "))

// MARK: Speech with pauses
func listened(_ answers: [(String, Bool)]) -> String {
    var heard = Stretches<String>()
    for (text, isOver) in answers { heard.hear(text, text: text, isOver: isOver) }
    return heard.all.joined(separator: " | ")
}
check("what came before a pause stays", listened([("Hello", false), ("Hello this", false), ("Hello this is short", true), ("After", false), ("After a pause", true), ("", false)]), "Hello this is short | After a pause")
check("the same without a word about the end", listened([("Hello this is short", false), ("After", false), ("After a pause", false)]), "Hello this is short | After a pause")
check("two stretches that begin alike", listened([("I went there", true), ("I", false), ("I like it", true)]), "I went there | I like it")
check("changing its mind isn't a new beginning", listened([("to", false), ("to day", false), ("today", false), ("two days", false), ("two days ago I", false), ("today's agony", false)]), "today's agony")
check("signs and capitals added at the end", listened([("hello this is short", false), ("Hello, this is short.", true)]), "Hello, this is short.")
check("a recogniser that keeps everything", listened([("Hello this is short", true), ("Hello this is short and", false), ("Hello, this is short and after a pause", true)]), "Hello, this is short and after a pause")
check("the last answer again", listened([("Hello this is short", true), ("After a pause", true), ("After a pause.", true)]), "Hello this is short | After a pause.")

// MARK: MP3
let rate = 44_100
var tone = Data()
for i in 0..<rate { let v = Int16(sin(Double(i) * 2 * .pi * 440 / Double(rate)) * 16_000); tone += [UInt8(truncatingIfNeeded: v), UInt8(truncatingIfNeeded: v >> 8)] }
let mp3 = [UInt8](MP3Encoder.encode(tone, rate: rate, channels: 1, kilobits: 128) ?? Data())
check("mp3 begins with a frame", mp3.count > 4 && mp3[0] == 0xFF && mp3[1] & 0xE0 == 0xE0)
check("mp3 is as long as it should be", abs(Double(mp3.count) * 8 / 128_000 - 1) < 0.12)

print(failed == 0 ? "\(passed) passed" : "\(failed) of \(passed + failed) failed")
exit(failed == 0 ? 0 : 1)
