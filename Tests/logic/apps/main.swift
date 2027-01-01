import Foundation

var ran = 0, bad = 0
func check(_ ok: Bool, _ what: String) { ran += 1; if !ok { bad += 1; print("✗ \(what)") } }

// ⌘Q that has to be held. A little Mac: what the apps get to see, and what's asked and let go.
struct Keys {
    var key = HeldKey(), seen: [String] = [], asked = 0, released = 0
    var isProtected = true
    mutating func send(_ event: HeldKey.Event, _ name: String) {
        switch key.read(event) {
        case .pass: seen.append(name)
        case .take: break
        case .released(let take): released += 1; if !take { seen.append(name) }
        case .ask:
            asked += 1
            if isProtected, case .down(let code, _, _, _, _) = event { key.begin(code) } else { seen.append(name) }
        }
    }
    mutating func down(_ text: String, _ code: Int, command: Bool = false, others: Bool = false, again: Bool = false) {
        send(.down(code: code, text: text, command: command, others: others, isRepeat: again), text + (again ? "…" : "")) }
    mutating func up(_ text: String, _ code: Int) { send(.up(code: code), text + "↑") }
    mutating func command(_ on: Bool) { send(.modifiers(command: on), on ? "⌘" : "⌘↑") }
}
var k = Keys(); k.command(true); k.down("q", 12, command: true); k.up("q", 12); k.command(false)
check(k.seen == ["⌘", "⌘↑"] && k.asked == 1 && k.released == 1, "a short press never reaches the app: \(k.seen)")
k = Keys(); k.command(true); k.down("q", 12, command: true); for _ in 0..<30 { k.down("q", 12, command: true, again: true) }; k.up("q", 12); k.command(false)
check(k.seen == ["⌘", "⌘↑"] && k.asked == 1 && k.released == 1, "its repeats are kept from the next app: \(k.seen)")
k = Keys(); k.command(true); k.down("q", 12, command: true); k.command(false); for _ in 0..<9 { k.down("q", 12, again: true) }; k.up("q", 12); k.down("a", 0); k.up("a", 0)
check(k.seen == ["⌘", "⌘↑", "a", "a↑"] && k.released == 1, "⌘ let go first: no row of q's: \(k.seen)")
k = Keys(); k.command(true); k.down("q", 12, command: true); k.command(false); k.command(true); k.down("q", 12, command: true); k.up("q", 12)
check(k.asked == 2 && k.released == 2, "pressed again after an unheard letting go")
k = Keys(); k.isProtected = false; k.command(true); k.down("q", 12, command: true); k.down("q", 12, command: true, again: true); k.up("q", 12)
check(k.seen == ["⌘", "q", "q…", "q↑"] && k.released == 0, "an app that isn't protected gets everything: \(k.seen)")
k = Keys(); k.down("q", 12); k.up("q", 12); k.down("q", 12, command: true, others: true); k.up("q", 12); k.down("w", 13, command: true); k.up("w", 13)
check(k.seen.count == 6 && k.asked == 0, "typing a q, ⇧⌘Q, ⌃⌘Q, ⌥⌘Q and ⌘W are none of its business")
k = Keys(); k.command(true); k.down("q", 12, command: true); k.down("w", 13, command: true); k.up("w", 13); k.up("q", 12)
check(k.seen == ["⌘", "w", "w↑"], "another key meanwhile goes through: \(k.seen)")
for (code, text, wanted) in [(12, "q", true), (12, "Q", true), (0, "q", true), (12, "a", false), (12, "'", false), (7, "q", true), (12, "й", true), (12, "", true), (13, "ц", false), (12, ";", false), (12, "ض", true)] {
    check(HeldKey.isQ(code, text) == wanted, "key \(code) “\(text)” is \(wanted ? "" : "not ")Q")
}
for (id, wanted) in [("com.apple.finder", true), ("com.apple.Safari", false), ("com.parallels.desktop.console", true), ("com.parallels.winapp.87", true), ("com.vmware.fusion", true), ("org.virtualbox.app.VirtualBoxVM", true), ("", false), ("com.apple.FinderTools", false)] {
    check(HeldKey.needsItself(id) == wanted, "\(id) \(wanted ? "needs" : "doesn't need") ⌘Q itself")
}

// How a menu writes its shortcuts
for (letter, glyph, code, held, wanted) in [("N", nil, nil, 0, "⌘N"), ("n", nil, nil, 1, "⇧⌘N"), ("E", nil, nil, 4, "⌃⌘E"), ("S", nil, nil, 3, "⌥⇧⌘S"), (nil, 23, nil, 0, "⌘⌫"), ("\u{8}", nil, 51, 0, "⌘⌫"), (nil, nil, 123, 2, "⌥⌘←"),
                                            ("\u{F700}", nil, nil, 0, "⌘↑"), ("\u{1B}", nil, nil, 8, "⎋"), (nil, nil, nil, 0, ""), ("", nil, nil, 0, ""), (" ", nil, nil, 8, "Space"), ("\u{F704}", nil, nil, 8, "F1"), (nil, 112, nil, 8, "F2"),
                                            ("F", nil, nil, 24, "fn F"), (",", nil, nil, 0, "⌘,"), ("ä", nil, nil, 0, "⌘Ä"), ("\u{2}", nil, nil, 0, "")] as [(String?, Int?, Int?, Int, String)] {
    check(MenuKeys.text(letter: letter, glyph: glyph, code: code, modifiers: held) == wanted, "shortcut \(wanted): \(MenuKeys.text(letter: letter, glyph: glyph, code: code, modifiers: held))")
}

// What an app leaves behind. A little Library with its own, its neighbours' and everybody's.
let library: [String: [String]] = [
    "Preferences": ["com.google.Chrome.plist", "com.google.Chrome.canary.plist", "com.google.Keystone.Agent.plist", "com.apple.finder.plist", "md.obsidian.plist", "md.obsidian.fork.app.plist", "com.maker.Foo.plist", "com.maker.FooBar.plist", "com.maker.foo.helper.plist", ".GlobalPreferences.plist", "ByHost"],
    "Preferences/ByHost": ["com.maker.Foo.ABC-123.plist"], "Saved Application State": ["com.maker.Foo.savedState", "md.obsidian.savedState"],
    "Application Support": ["Google", "Foo", "foobar", "obsidian", "com.maker.Foo", "Maker", "Notes", "AddressBook"], "Application Support/Google": ["Chrome", "Chrome Canary", "DriveFS"], "Application Support/Maker": ["Shared", "Foo"],
    "Containers": ["com.maker.Foo", "com.maker.Foo.Share", "com.apple.Notes"], "Group Containers": ["ABCDE12345.com.maker.Foo", "ABCDE12345.Office", "group.com.maker.Foo", "group.com.apple.notes", "243LU875E5.groups.com.apple.podcasts"],
    "Caches": ["com.maker.Foo", "Google", "Foo", "com.google.Chrome"], "Caches/Google": ["Chrome"], "HTTPStorages": ["com.maker.Foo", "com.maker.Foo.binarycookies"], "Logs": ["Foo", "DiagnosticReports"],
    "Logs/DiagnosticReports": ["Foo-2026-12-24-101500.ips", "Foo Helper-2026-12-24-101500.ips", "FooBar-2026-12-24-101500.ips", "Foo_2025-01-01-1_Mac.crash"], "LaunchAgents": ["com.maker.Foo.updater.plist", "com.other.agent.plist"], "Application Scripts": ["com.maker.Foo"]
]
func left(_ app: Leftovers) -> Set<String> { Set(app.find(in: "/L") { library[String($0.dropFirst(3))] ?? [] }.map { String($0.path.dropFirst(3)) }) }
var foo = Leftovers(bundleID: "com.maker.Foo", names: ["Foo"])
check(left(foo) == ["Preferences/com.maker.Foo.plist", "Preferences/com.maker.foo.helper.plist", "Preferences/ByHost/com.maker.Foo.ABC-123.plist", "Saved Application State/com.maker.Foo.savedState", "Application Support/com.maker.Foo", "Application Support/Maker/Foo",
                    "Containers/com.maker.Foo", "Containers/com.maker.Foo.Share", "Group Containers/ABCDE12345.com.maker.Foo", "Group Containers/group.com.maker.Foo", "Caches/com.maker.Foo", "HTTPStorages/com.maker.Foo", "HTTPStorages/com.maker.Foo.binarycookies",
                    "LaunchAgents/com.maker.Foo.updater.plist", "Application Scripts/com.maker.Foo"], "by its identifier; a name of three letters is too short: \(left(foo).sorted())")
let chrome = Leftovers(bundleID: "com.google.Chrome", names: ["Google Chrome"], others: ["com.google.Chrome.canary"], otherNames: ["Google Chrome Canary"])
check(left(chrome) == ["Preferences/com.google.Chrome.plist", "Application Support/Google/Chrome", "Caches/com.google.Chrome", "Caches/Google/Chrome"], "not Canary's, not Drive's: \(left(chrome).sorted())")
let obsidian = Leftovers(bundleID: "md.obsidian", names: ["Obsidian"])
check(left(obsidian) == ["Preferences/md.obsidian.plist", "Saved Application State/md.obsidian.savedState", "Application Support/obsidian"], "a short identifier only exactly: \(left(obsidian).sorted())")
check(left(Leftovers(bundleID: "com.apple.Notes", names: ["Notes"])).isEmpty && left(Leftovers(bundleID: "", names: ["Notes"])).isEmpty && left(Leftovers(bundleID: "Foo", names: ["Google"])).isEmpty, "never Apple's, never without an identifier")
check(left(Leftovers(bundleID: "com.someone.else", names: ["Google", "Foo Helper"])).contains("Application Support/Google"), "a folder that's called exactly like it")
check(!left(Leftovers(bundleID: "com.someone.else", names: ["Google"], otherNames: ["google"])).contains("Application Support/Google"), "unless another app is called that, too")
check(left(Leftovers(bundleID: "com.other.Bar", names: ["Barbar"], helpers: ["com.other.agent", "com.maker.Foo", "org.sparkle-project.Updater"])) == ["LaunchAgents/com.other.agent.plist"], "its helpers, but only its maker's")
check(left(Leftovers(bundleID: "com.office.Word", names: ["Word"], groups: ["ABCDE12345.Office"])) == ["Group Containers/ABCDE12345.Office"], "the folder it says it shares")
foo = Leftovers(bundleID: "com.maker.FooBar", names: ["FooBar"]); check(left(foo).isSuperset(of: ["Application Support/foobar", "Logs/DiagnosticReports/FooBar-2026-12-24-101500.ips"]) && !left(foo).contains("Preferences/com.maker.Foo.plist"), "its own reports")
for (a, b, wanted) in [("1.10", "1.9", true), ("2.0", "2.0", false), ("2.0.1", "2.0", true), ("12.1", "12.10", false), ("3", "20", false)] { check(Leftovers.isNewer(a, than: b) == wanted, "\(a) is \(wanted ? "" : "not ")newer than \(b)") }

// Installing from a disk image.
func v(_ name: String, _ build: String = "") -> InstallRules.Version { .init(name: name, build: build) }
for (fresh, old, wanted) in [(v("2.1"), nil, InstallRules.Verdict.new), (v("2.1"), v("2.0"), .update), (v("2.1", "75"), v("2.1", "74"), .update), (v("2.1", "75"), v("2.1", "75"), .same), (v("2.0", "99"), v("2.1", "1"), .older), (v("2.1", "9"), v("2.1", "10"), .older), (v("2.10"), v("2.9"), .update), (v(""), v(""), .same)] as [(InstallRules.Version, InstallRules.Version?, InstallRules.Verdict)] {
    check(InstallRules.verdict(fresh, over: old) == wanted, "\(fresh) over \(String(describing: old)) is \(wanted)")
}
for (name, wanted) in [("Install macOS Tahoe", true), ("Foo Installer", true), ("Adobe-Setup", true), ("Foo", false), ("Installous", false), ("Uninstaller", true), ("AppCleaner", false)] { check(InstallRules.installsItself(name) == wanted, "\(name)") }
let answer = try! PropertyListSerialization.data(fromPropertyList: ["images": [["image-path": "/Users/me/Downloads/Foo 2.dmg", "system-entities": [["dev-entry": "/dev/disk4"], ["dev-entry": "/dev/disk4s1", "mount-point": "/Volumes/Foo 2"]]], ["image-path": "/a.dmg", "system-entities": [[:] as [String: String]]]]] as [String: Any], format: .xml, options: 0)
check(InstallRules.image(mountedAt: "/Volumes/Foo 2", in: answer) == "/Users/me/Downloads/Foo 2.dmg", "the image of a volume")
check(InstallRules.image(mountedAt: "/Volumes/Foo", in: answer) == nil && InstallRules.image(mountedAt: "/Volumes/Foo", in: Data("nonsense".utf8)) == nil, "a stick isn't one")
for (image, wanted) in [("0083;5f3e1a2b;Safari;ABC-1", "0183;5f3e1a2b;Safari;ABC-1"), ("01c3;5f3e1a2b;Safari;ABC-1", "0183;5f3e1a2b;Safari;ABC-1"), ("0181;;;", "0181;;;"), ("odd", "odd")] { check(InstallRules.mark(from: image) == wanted, "\(image) → \(InstallRules.mark(from: image))") }
check(InstallRules.mark(at: Date(timeIntervalSince1970: 255)) == "0181;ff;NotchIsland;", "a mark of its own")

// Where NotchIsland's own updates come from, whatever is pasted.
for (pasted, wanted) in [("owner/app", "owner/app"), (" https://github.com/Owner-1/My.App_2 \n", "Owner-1/My.App_2"), ("https://github.com/owner/app/raw/download/NotchIsland-12.1.dmg", "owner/app"),
                         ("github.com/owner/app/releases/tag/v1?x=1#top", "owner/app"), ("https://www.github.com/owner/app/", "owner/app"), ("http://raw.githubusercontent.com/owner/app/download/latest.json", "owner/app"),
                         ("git@github.com:owner/app.git", "owner/app"), ("https://api.github.com/repos/owner/app/releases/latest", "owner/app"), ("https://github.com/owner/app.git", "owner/app"), ("HTTPS://GitHub.com/owner/app?tab=readme", "owner/app"),
                         ("https://example.com/owner/app", nil), ("example.com/app", nil), ("owner", nil), ("", nil), ("owner/", nil), ("/app", nil), ("owner/..", nil), ("owner/a b", nil), ("https://github.com/owner", nil), ("../etc/passwd", nil), ("owner/äpp", nil)] as [(String, String?)] {
    check(UpdateRules.source(from: pasted) == wanted, "“\(pasted)” is from \(wanted ?? "nowhere"), not \(UpdateRules.source(from: pasted) ?? "nowhere")")
}
// What browsers write on a download: where it was, and the page with the link.
for (links, wanted) in [(["https://raw.githubusercontent.com/owner/app/download/NotchIsland-12.1.dmg", "https://github.com/owner/app"], "owner/app"), (["https://github.com/owner/app/raw/download/NotchIsland-12.1.dmg"], "owner/app"),
                        (["https://release-assets.githubusercontent.com/github-production/1?x=y", "https://github.com/owner/app/releases"], "owner/app"), (["https://example.com/a/b.dmg", "https://github.com/owner/app"], "owner/app"),
                        (["https://example.com/owner/app/x.dmg"], nil), (["https://github.com.evil.example/owner/app"], nil), (["owner/app"], nil), (["", "https://github.com/"], nil), ([], nil)] as [([String], String?)] {
    let got = UpdateRules.source(writtenOn: try! PropertyListSerialization.data(fromPropertyList: links, format: .binary, options: 0))
    check(got == wanted, "\(links) is from \(wanted ?? "nowhere"), not \(got ?? "nowhere")")
}
check(UpdateRules.source(writtenOn: Data("nonsense".utf8)) == nil && UpdateRules.source(writtenOn: Data()) == nil, "no links, no source")
func latest(_ words: String) -> UpdateRules.Latest? { .init(Data(words.utf8)) }
let note = latest(#"{"version":"12.2","build":"76","file":"NotchIsland-12.2.dmg","sha256":"AB","notes":"Smoother","more":[1]}"#)
check(note?.version == v("12.2", "76") && note?.file == "NotchIsland-12.2.dmg" && note?.sum == "AB" && note?.notes == "Smoother", "everything it says")
check(latest(#"{"version":"13","file":"a.dmg"}"#).map { $0.version == v("13") && $0.sum == nil && $0.notes.isEmpty } == true, "the rest may be missing")
for odd in [#"{"version":"13","file":"https://evil.example/a.dmg"}"#, #"{"version":"13","file":"../a.dmg"}"#, #"{"version":"13","file":"a.zip"}"#, #"{"version":"","file":"a.dmg"}"#, #"{"version":13,"file":"a.dmg"}"#, #"{"file":"a.dmg"}"#, "404: Not Found", "", "[]"] {
    check(latest(odd) == nil, "nothing to go by: \(odd)")
}

// What's left of an app is told in plain words, not in paths.
for (path, word) in [("/Users/me/Library/Preferences/com.maker.App.plist", "Settings"), ("/Users/me/Library/Application Support/App", "Data"), ("/Users/me/Library/Caches/com.maker.App", "Cache"),
                     ("/Users/me/Library/Saved Application State/com.maker.App.savedState", "Open windows"), ("/Users/me/Library/Logs/DiagnosticReports/App-2027.ips", "Crash report"), ("/Library/LaunchAgents/com.maker.App.plist", "Helper"),
                     ("/Users/me/Library/Containers/com.maker.App", "Its own folder"), ("/Users/me/Library/Something New/com.maker.App", "Files"), ("/Users/me/App", "Files")] {
    check(Leftovers.word(for: path) == word, "\(path) is “\(word)”, not “\(Leftovers.word(for: path))”")
}

// What a page is called, without what its browser adds.
for (title, app, isTab, wanted) in [("Trains - Memory usage - 15.4 MB", "Google Chrome", true, "Trains"), ("Trains – Speichernutzung - 154 MB", "Google Chrome", true, "Trains – Speichernutzung - 154 MB"), ("Züge - Arbeitsspeichernutzung - 1,2\u{202F}GB", "Google Chrome", true, "Züge"),
                                    ("Trains - Lines and times", "Google Chrome", true, "Trains - Lines and times"), ("Trains - Line 15 - Today", "Google Chrome", true, "Trains - Line 15 - Today"), ("Memory usage - 15.4 MB", "Google Chrome", true, "Memory usage - 15.4 MB"),
                                    ("Chess - Microsoft Edge", "Microsoft Edge", false, "Chess"), ("Chess — Mozilla Firefox", "Firefox", false, "Chess"), ("A - B - Google Chrome", "Google Chrome", false, "A - B"), ("Microsoft Edge", "Microsoft Edge", false, "Microsoft Edge"),
                                    (" - Microsoft Edge", "Microsoft Edge", false, " - Microsoft Edge"), ("How to play - everything I know about Chess", "Chess", false, "How to play - everything I know about Chess"), ("main.swift — NotchIsland", "Xcode", false, "main.swift — NotchIsland"), ("Notes", "Notes", false, "Notes"), ("", "", false, "")] {
    let got = PlaceName.clean(title, app: app, isTab: isTab)
    check(got == wanted, "“\(title)” in \(app) is “\(wanted)”, not “\(got)”")
}

// A long name in two lines: as even as its words allow, and no word is ever broken.
for (name, lines) in [("System Settings", "System\nSettings"), ("Audio MIDI Setup", "Audio MIDI\nSetup"), ("Bluetooth File Exchange", "Bluetooth\nFile Exchange"), ("Boot Camp Assistant", "Boot Camp\nAssistant"),
                      ("Xcode", "Xcode"), ("", ""), ("A B", "A\nB"), ("Photoshop", "Photoshop"), ("One two three four five six", "One two three\nfour five six")] {
    let got = NameLines.split(name) { CGFloat($0.count) }
    check(got == lines, "“\(name)” is “\(lines)”, not “\(got)”")
}

print(bad == 0 ? "\(ran) checks" : "\(bad) of \(ran) failed"); exit(bad == 0 ? 0 : 1)
