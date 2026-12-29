import Foundation

var passed = 0, wrong = 0
func check(_ ok: Bool, _ what: String) { if ok { passed += 1 } else { wrong += 1; print("✗", what) } }

// What you usually mean
var memory = SearchMemory()
let now = Date(timeIntervalSince1970: 1_800_000_000)
memory.chose("app:/Applications/Safari.app", for: "sa", now: now)
check(memory.boost("app:/Applications/Safari.app", typed: "sa", now: now) > 0.4, "chosen for these very letters")
check(memory.boost("app:/Applications/Safari.app", typed: "S", now: now) > 0.1, "on the way to them")
check(memory.boost("app:/Applications/Safari.app", typed: "no", now: now) < 0.1, "only a little for others")
check(memory.boost("app:/Applications/Sage.app", typed: "sa", now: now) == 0, "nothing for another app")
for _ in 0..<5 { memory.chose("app:/Applications/Mail.app", for: "", now: now) }
memory.chose("do:lock", for: "lock", now: now.addingTimeInterval(60))
check(memory.favourites("app:", 5, now: now) == ["app:/Applications/Mail.app", "app:/Applications/Safari.app"], "most used first")
check(memory.recent(2, without: ["app:"]) == ["do:lock"], "recent without apps")
let later = now.addingTimeInterval(60 * 86400)
memory.chose("app:/Applications/Safari.app", for: "sa", now: later); memory.chose("app:/Applications/Safari.app", for: "sa", now: later)
check(memory.favourites("app:", 1, now: later) == ["app:/Applications/Safari.app"], "old habits fade")
for i in 0..<700 { memory.chose("file:/\(i)", for: "word \(i)", now: later) }
check(memory.used.count <= 301 && memory.meant.count <= 301, "never grows without end (\(memory.used.count), \(memory.meant.count))")
let saved = try! JSONEncoder().encode(memory); check(try! JSONDecoder().decode(SearchMemory.self, from: saved) == memory, "saved and read back")
memory.forget("file:/699"); check(memory.boost("file:/699", typed: "word 699", now: later) == 0, "forgotten")

// Money
func money(_ text: String, _ home: String = "EUR") -> String { QuickMoney.read(text, home: home).map { "\($0.amount) \($0.from) \($0.to)" } ?? "-" }
for (text, wanted) in [("100 usd in eur", "100.0 USD EUR"), ("$20 to pounds", "20.0 USD GBP"), ("€15 in $", "15.0 EUR USD"), ("2500 rupees in dollars", "2500.0 INR USD"), ("1,250.50 chf to yen", "1250.5 CHF JPY"),
                       ("100 Canadian dollars in euros", "100.0 CAD EUR"), ("5k usd in inr", "5000.0 USD INR"), ("2 lakh rupees in usd", "200000.0 INR USD"), ("1.5 million yen to usd", "1500000.0 JPY USD"),
                       ("$20", "20.0 USD EUR"), ("99 usd", "99.0 USD EUR"), ("5 pounds", "-"), ("5 km in miles", "-"), ("€15", "-"), ("usd", "-"), ("$", "-"), ("10 usd in usd", "-"), ("lunch at 12 in rome", "-"),
                       ("18% of 250", "-"), ("eur 50 to usd", "50.0 EUR USD"), ("50 kg to usd", "-"), ("5 pounds in kg", "-"), ("5 pounds in euros", "5.0 GBP EUR"), ("meet 3 friends in real life", "-")] {
    check(money(text) == wanted, "money: \(text) → \(money(text)), wanted \(wanted)")
}
for (text, wanted) in [("1,000", 1000), ("12,50", 12.5), ("1.000,50", 1000.5), ("1,000.50", 1000.5), ("1.5", 1.5), ("1,5", 1.5), ("1.000.000", 1_000_000), ("1,000,000", 1_000_000), ("1,234", 1234), ("7", 7)] as [(String, Double)] {
    check(QuickMath.number(text) == wanted, "number: \(text) → \(QuickMath.number(text) ?? -1), wanted \(wanted)")
}
for (text, wanted) in [("12,5 * 2", 25), ("1,250 * 2", 2500), ("1.000,50 + 1", 1001.5), ("0,125 * 8", 1), ("1,00,000 / 2", 50000), ("15% of 1,200", 180), ("12,5% of 80", 10), ("20% off $60", 48), ("(3+4)^2", 49), ("3.5 + .5", 4), ("sqrt 81", 9)] as [(String, Double)] {
    check(QuickMath.evaluate(text) == wanted, "sum: \(text) → \(QuickMath.evaluate(text) ?? -1), wanted \(wanted)")
}
check(money("12,50 € in usd") == "12.5 EUR USD", "cents after a comma: \(money("12,50 € in usd"))")
check(money("20 euros", "USD") == "-" , "a word on its own isn't plainly money")
check(money("€20", "USD") == "20.0 EUR USD", "a sign is")
let rates = ["USD": 1.1, "GBP": 0.85]
check(abs(QuickMoney.convert(.init(amount: 110, from: "USD", to: "EUR"), rates: rates)! - 100) < 0.0001, "dollars to euros")
check(abs(QuickMoney.convert(.init(amount: 110, from: "USD", to: "GBP"), rates: rates)! - 85) < 0.0001, "dollars to pounds")
check(QuickMoney.convert(.init(amount: 1, from: "USD", to: "INR"), rates: rates) == nil, "no rate, no answer")

// Translating
let tongues = [(code: "fr", names: ["French", "français"]), (code: "es", names: ["Spanish", "español"]), (code: "ja", names: ["Japanese", "日本語"])]
func wish(_ text: String) -> String { QuickTranslate.read(text, languages: tongues).map { "\($0.text)|\($0.language ?? "-")|\($0.isPlain ? "plain" : "maybe")" } ?? "-" }
for (text, wanted) in [("translate good morning", "good morning|-|plain"), ("translate good morning to French", "good morning|fr|plain"), ("Translate “see you soon” into spanish", "see you soon|es|plain"), ("good morning in french", "good morning|fr|maybe"),
                       ("how do you say thank you in Japanese?", "thank you|ja|plain"), ("what's cheese in francais", "cheese|fr|plain"), ("what is the time in tokyo", "-"), ("translate", "-"), ("translate it", "it|-|plain"), ("report in english", "-"),
                       ("going to paris in french", "going to paris|fr|maybe"), ("say hello", "-"), ("in french", "-"), ("how to say no", "-"), ("5 miles in km", "-"), ("translate where to go", "where to go|-|plain")] {
    check(wish(text) == wanted, "translate: \(text) → \(wish(text)), wanted \(wanted)")
}

// Emoji
func emoji(_ text: String) -> String { Emoji.find(text, count: 6).map(\.text).joined(separator: " ") }
for (text, wanted) in [("rocket", "🚀"), ("fire", "🔥"), ("red heart", "❤️"), ("thumbs", "👍"), ("shrug", "🤷"), ("flag france", "🇫🇷"), ("arrow right", "→"), ("coffee", "☕"), ("degree", "°"), ("tada", "🎉"), ("laugh", "😂"), ("house", "🏠")] {
    check(emoji(text).contains(wanted), "emoji: \(text) → \(emoji(text)), wanted \(wanted)")
}
check(emoji("rocket").hasPrefix("🚀") && emoji("fire").hasPrefix("🔥"), "the plain ones first: \(emoji("rocket")) | \(emoji("fire"))")
check(Emoji.all.count > 1300, "\(Emoji.all.count) emoji"); check(emoji("xyzzy").isEmpty, "nothing for nonsense")
check(!Emoji.all.contains { $0.text.unicodeScalars.count == 1 && $0.text.unicodeScalars.first!.value < 0x203C }, "no digits")
let start = Date(); for _ in 0..<20 { _ = Emoji.find("gr", count: 40) }; print(String(format: "emoji search %.1f ms", Date().timeIntervalSince(start) * 50))

// Long lists
check(QuickMatch.score("vsc", "Visual Studio Code") == 0.75 && QuickMatch.score(folded: "saf", in: "safari") > 0.8, "folded names score the same")
print(wrong == 0 ? "ALL \(passed) PASS" : "\(wrong) failed"); exit(wrong == 0 ? 0 : 1)
