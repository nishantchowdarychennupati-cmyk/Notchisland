import Foundation

/// What someone said to the island, worked out from the words alone.
/// (Only thinking, no doing: `Assistant` carries it out.)
enum VoiceIntent: Equatable {
    enum Amount: Equatable { case up, down, set(Double) }
    enum Switch: String, CaseIterable { case darkMode, wifi, bluetooth, nightShift, keepAwake, microphone, sound }
    enum ClipAction: String { case summarise, rewrite, fix, reply }
    enum Capture { case area, window, screen, record, stopRecording, text, color, pin }

    case timer(seconds: Double, name: String)
    case alarm(String)
    case focus
    case stopTimer, pauseTimer, resumeTimer, timeLeft
    case reminder(String)
    case event(String)
    case todo(String)
    case note(String)
    case play, pause, next, previous, shuffle
    case stopMusic(after: Double)
    case volume(Amount), brightness(Amount)
    case open(String), quit(String)
    case set(Switch, Bool?)
    case window(String)
    case capture(Capture)
    case weather, battery, nextEvent, date, speedTest
    case time(String)
    case compute(String)
    case clipboard(ClipAction)
    case search(String)
    case runShortcut(String)
    case lock, sleepDisplay, screenSaver, clean
    case close
    /// Not a command: a question for the on-device model.
    case ask(String)

    static func understand(_ spoken: String) -> VoiceIntent {
        let original = trimmed(spoken)
        let text = polite(original)
        let t = text.lowercased()
        let words = t.split(separator: " ").map(String.init)
        func has(_ parts: String...) -> Bool { parts.contains { t.contains($0) } }
        func starts(_ parts: String...) -> Bool { parts.contains { t.hasPrefix($0) } }
        /// The original words after the first of these phrases (keeps names' capitals).
        func after(_ parts: String...) -> String? {
            for part in parts {
                if let range = text.range(of: part, options: .caseInsensitive) {
                    let rest = trimmed(String(text[range.upperBound...]))
                    if !rest.isEmpty { return rest }
                }
            }
            return nil
        }
        let on: Bool? = words.contains("on") || starts("enable", "start") ? true
            : (words.contains("off") || starts("disable", "stop") ? false : nil)

        // Reminders, events, lists: first, because their text can contain any other word.
        if let what = after("remind me to ", "remind me about ", "remind me that ", "remind me ", "set a reminder to ", "add a reminder to ",
                            "set a reminder for ", "reminder to "), starts("remind", "set a reminder", "add a reminder", "reminder") {
            return .reminder(what)
        }
        if starts("schedule ", "add an event ", "create an event ", "new event ", "book ", "add a meeting ", "create a meeting ")
            || (starts("add ", "put ") && has("to my calendar", "to the calendar")) {
            var what = after("schedule a ", "schedule an ", "schedule ", "add an event ", "create an event ", "new event ", "put ", "book ", "add ", "create ") ?? text
            for tail in [" to my calendar", " to the calendar", " in my calendar", " on my calendar", " in the calendar"] {
                if let range = what.range(of: tail, options: .caseInsensitive) { what.removeSubrange(range) }
            }
            for lead in ["called ", "for ", "a "] where what.lowercased().hasPrefix(lead) { what = String(what.dropFirst(lead.count)) }
            return .event(trimmed(what))
        }
        if starts("add ") && has(" to my list", " to the list", " to my to-do", " to my to do", " to my todo", " to my to-dos", " to my shopping list") {
            var what = after("add ") ?? ""
            for tail in [" to my list", " to the list", " to my to-do", " to my to do", " to my todo", " to my shopping list"] {
                if let range = what.range(of: tail, options: .caseInsensitive) { what = String(what[..<range.lowerBound]) }
            }
            return .todo(trimmed(what))
        }
        if let what = after("to-do ", "to do ", "todo ", "new task ", "add a task "), starts("to-do", "to do", "todo", "new task", "add a task") {
            return .todo(strip(what, ["to "]))
        }
        if let what = after("note that ", "make a note that ", "take a note that ", "make a note ", "take a note ", "note to self ", "write down ", "note "),
           starts("note", "make a note", "take a note", "write down") {
            return .note(what)
        }

        // Timers
        if has("timer", "countdown") || starts("count down") {
            if starts("stop", "cancel", "end", "clear", "delete") { return .stopTimer }
            if starts("pause") { return .pauseTimer }
            if starts("resume", "continue") { return .resumeTimer }
            if has("how long", "how much", "time left", "left on") { return .timeLeft }
            let bare = strip(text.replacingOccurrences(of: "timer", with: " ", options: .caseInsensitive), ["set ", "start ", "a ", "an ", "for ", "count down "])
            if let parsed = QuickTime.parse(spokenNumbers(bare), bare: true) { return .timer(seconds: parsed.seconds, name: title(parsed.rest)) }
        }
        if has("how much time is left", "how long is left") { return .timeLeft }
        if starts("focus", "start focus", "start a focus", "pomodoro", "start a pomodoro", "start pomodoro", "start focusing") { return .focus }
        if starts("wake me", "alarm", "set an alarm", "set alarm") {
            return .alarm(after("wake me up at ", "wake me up ", "wake me at ", "wake me ", "alarm for ", "alarm at ", "alarm ") ?? text)
        }

        // Clipboard
        if has("copied", "clipboard", "this text", "the text") {
            if has("summar", "sum up", "shorten", "tl;dr") { return .clipboard(.summarise) }
            if has("fix", "correct", "spelling", "grammar") { return .clipboard(.fix) }
            if has("rewrite", "rephrase", "improve", "polish") { return .clipboard(.rewrite) }
            if has("reply", "answer", "respond") { return .clipboard(.reply) }
        }

        // Music and levels
        if has("stop the music in", "stop music in", "stop playing in", "sleep timer") {
            let rest = after("stop the music in ", "stop music in ", "stop playing in ", "sleep timer for ", "sleep timer ") ?? ""
            return .stopMusic(after: QuickTime.parse(spokenNumbers(rest), bare: true)?.seconds ?? 1800)
        }
        if has("volume", "louder", "quieter", "turn it up", "turn it down", "turn up the music", "turn down the music") {
            return .volume(amount(t, up: ["louder", "up", "raise", "increase"], down: ["quieter", "down", "lower", "decrease", "reduce"]))
        }
        if has("brightness", "brighter", "dimmer", "dim the screen", "dim the display") {
            return .brightness(amount(t, up: ["brighter", "up", "raise", "increase"], down: ["dim", "down", "lower", "decrease", "reduce"]))
        }
        if words == ["mute"] || has("mute the sound", "mute sound", "mute the mac", "silence the mac") { return .set(.sound, false) }
        if words == ["unmute"] || has("unmute the sound", "sound on") { return .set(.sound, true) }
        if starts("pause", "stop the music", "stop music", "stop playing") { return .pause }
        if t == "stop" { return .pause }
        if starts("next", "skip") { return .next }
        if starts("previous", "go back", "last song", "last track") { return .previous }
        if starts("shuffle") { return .shuffle }
        if t == "play" || starts("play music", "resume", "play the music", "play my music", "continue playing", "keep playing") { return .play }

        // Switches
        if has("dark mode", "dark theme") { return .set(.darkMode, on) }
        if has("light mode", "light theme") { return .set(.darkMode, on == false ? true : false) }
        if has("wi-fi", "wifi", "wi fi") { return .set(.wifi, on) }
        if has("bluetooth") && !starts("open") { return .set(.bluetooth, on) }
        if has("night shift") { return .set(.nightShift, on) }
        if has("keep awake", "stay awake", "keep my mac awake", "keep the mac awake", "don't sleep", "caffeinate") {
            return .set(.keepAwake, on ?? (has("stop", "don't keep") ? false : true))
        }
        if has("unmute my mic", "unmute the mic", "unmute mic", "microphone on") { return .set(.microphone, true) }
        if has("mute my mic", "mute the mic", "mute mic", "mute me", "microphone off") { return .set(.microphone, false) }

        // The Mac
        if has("lock the screen", "lock screen", "lock my mac", "lock the mac", "lock my screen") || t == "lock" { return .lock }
        if has("screen saver", "screensaver") { return .screenSaver }
        if has("turn off the display", "turn off the screen", "turn the screen off", "sleep display", "display off", "screen off") { return .sleepDisplay }
        if has("clean my keyboard", "clean the keyboard", "cleaning mode", "clean my screen", "clean the screen", "clean my mac") { return .clean }
        if has("stop recording", "end recording", "finish recording") { return .capture(.stopRecording) }
        if has("record the screen", "record my screen", "screen recording", "start recording") { return .capture(.record) }
        if starts("pin ") && has("screen", "area", "screenshot", "this") { return .capture(.pin) }
        if has("screenshot", "screen shot", "capture the screen") {
            return .capture(has("window") ? .window : (has("whole", "full", "entire", "everything") ? .screen : .area))
        }
        if has("copy text from", "copy the text on", "read the text", "grab text", "grab the text", "qr code", "scan the code", "scan this code") { return .capture(.text) }
        if has("speed test", "speedtest", "internet speed", "connection speed", "how fast is my internet", "how fast is my wifi", "how fast is my wi-fi",
               "how fast is my connection", "how fast is the internet", "test my internet", "test my connection") { return .speedTest }
        if has("pick a colour", "pick a color", "pick colour", "pick color", "eyedropper", "eye dropper") { return .capture(.color) }
        for (name, phrases) in [("leftTwoThirds", ["left two thirds", "left two-thirds"]), ("rightTwoThirds", ["right two thirds", "right two-thirds"]),
                                ("topLeft", ["top left"]), ("topRight", ["top right"]), ("bottomLeft", ["bottom left"]), ("bottomRight", ["bottom right"]),
                                ("leftHalf", ["left half", "to the left", "on the left", "left side"]), ("rightHalf", ["right half", "to the right", "on the right", "right side"]),
                                ("maximize", ["full screen window", "fill the screen", "maximize", "maximise", "make it bigger", "fill screen"]),
                                ("topHalf", ["top half"]), ("bottomHalf", ["bottom half"]), ("leftThird", ["left third"]), ("rightThird", ["right third"]),
                                ("centerThird", ["center third", "centre third", "middle third"])] {
            if phrases.contains(where: { t.contains($0) }), has("window", "half", "third", "put", "move", "snap", "maxim", "fill", "corner") { return .window(name) }
        }

        // Questions the Mac can answer by itself
        if has("weather", "temperature outside", "will it rain", "is it raining", "do i need an umbrella", "how cold", "how hot", "how warm") && !has(" in f", " to f") { return .weather }
        if has("battery") { return .battery }
        if has("next meeting", "next event", "what's next", "whats next", "on my calendar", "my schedule", "my day look") { return .nextEvent }
        if has("what time is it in", "time in ", "time is it in") { return .time(strip(after("time is it in ", "time in ") ?? "", ["the "])) }
        if has("what time is it", "what's the time", "the time") && words.count < 7 { return .time("") }
        if has("what day is it", "what's the date", "what is the date", "today's date", "what date") { return .date }

        // Opening things (after everything that can start with "open" or "show")
        if let what = after("open up ", "open ", "launch ", "show me my ", "show me the ", "show me ", "show my ", "show the ", "show ", "go to ", "switch to "),
           starts("open", "launch", "show", "go to", "switch to") {
            return .open(strip(what, ["the ", "my ", "up "]))
        }
        if let what = after("quit ", "close "), starts("quit", "close") {
            let rest = strip(what, ["the ", "my "]).lowercased()
            return ["island", "this", "it", "notch", "notch island"].contains(rest) ? .close : .quit(strip(what, ["the ", "my "]))
        }
        if ["close", "never mind", "nevermind", "cancel", "forget it", "dismiss", "go away"].contains(t) { return .close }
        if let what = after("run the shortcut ", "run shortcut ", "run "), starts("run") { return .runShortcut(strip(what, ["my ", "the "])) }
        if let what = after("search the web for ", "search for ", "search ", "google ", "look up "), starts("search", "google", "look up") { return .search(what) }

        // Sums and units, with or without "what's"
        let question = strip(t, ["what's ", "what is ", "whats ", "how much is ", "calculate ", "work out ", "convert ", "how many "])
        let sum = spokenNumbers(question)
        if QuickMath.evaluate(sum) != nil || QuickUnits.convert(sum) != nil { return .compute(sum) }

        return .ask(original)
    }

    /// Asked rather than told.
    static func isQuestion(_ text: String) -> Bool {
        if text.contains("?") { return true }
        let first = text.lowercased().split(separator: " ").first.map(String.init) ?? ""
        return ["what", "what's", "whats", "when", "when's", "who", "who's", "whose", "where", "where's", "why", "how", "how's", "which", "is", "are", "was", "were", "does", "do",
                "did", "can", "could", "should", "will", "would", "has", "have", "tell", "explain", "write", "summarise", "summarize", "translate", "define", "compare", "give", "list"].contains(first)
    }

    // MARK: Words

    private static func trimmed(_ s: String) -> String {
        s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".?!,")))
    }

    /// Drops the niceties around a request.
    private static func polite(_ s: String) -> String {
        var text = s.replacingOccurrences(of: "^(hey|hi|ok|okay|please|so|well),? ", with: "", options: [.regularExpression, .caseInsensitive])
        var changed = true
        while changed {
            changed = false
            for lead in ["hey ", "hi ", "ok ", "okay ", "um ", "uh ", "please ", "can you ", "could you ", "would you ", "will you ", "i want you to ",
                         "i'd like you to ", "i want to ", "i need to ", "let's ", "notch island ", "island ", "siri ", "just ", "now "]
            where text.lowercased().hasPrefix(lead) && text.count > lead.count {
                text = trimmed(String(text.dropFirst(lead.count)))
                changed = true
            }
            for tail in [" please", " for me", " thanks", " thank you", " now"] where text.lowercased().hasSuffix(tail) {
                text = trimmed(String(text.dropLast(tail.count)))
                changed = true
            }
        }
        return text
    }

    private static func strip(_ s: String, _ leads: [String]) -> String {
        var text = s.trimmingCharacters(in: .whitespaces)
        var changed = true
        while changed {
            changed = false
            for lead in leads where text.lowercased().hasPrefix(lead) {
                text = String(text.dropFirst(lead.count)).trimmingCharacters(in: .whitespaces)
                changed = true
            }
        }
        return trimmed(text)
    }

    private static func title(_ s: String) -> String {
        let text = strip(s, ["for ", "called ", "named ", "my ", "the ", "a "])
        return text.isEmpty ? "" : text.prefix(1).uppercased() + text.dropFirst()
    }

    private static func amount(_ t: String, up: [String], down: [String]) -> Amount {
        let words = spokenNumbers(t).replacingOccurrences(of: "%", with: " ").split(separator: " ").map(String.init)
        if let number = words.compactMap({ Double($0) }).first { return .set(min(max(number, 0), 100) / 100) }
        if t.contains("half") { return .set(0.5) }
        if t.contains("max") || t.contains("full") { return .set(1) }
        if down.contains(where: { t.contains($0) }) { return .down }
        return .up
    }

    private static let digits: [String: Double] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11,
        "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90
    ]

    /// "twenty five minutes" → "25 minutes", "fifteen percent of eighty" → "15% of 80". The recogniser usually
    /// writes digits already; this covers when it doesn't.
    static func spokenNumbers(_ s: String) -> String {
        var out: [String] = [], total: Double?
        func flush() {
            if let value = total { out.append(value == value.rounded() ? String(Int(value)) : String(value)) }
            total = nil
        }
        for word in s.replacingOccurrences(of: "-", with: " - ").split(separator: " ").map(String.init) {
            let w = word.lowercased()
            if w == "-" {
                // Keep a minus sign, but not the dash in "twenty-five".
                if total == nil { out.append("-") }
            } else if let value = digits[w] {
                if let t = total, t >= 20, value < 10, t.truncatingRemainder(dividingBy: 10) == 0 { total = t + value } else {
                    flush()
                    total = value
                }
            } else if w == "hundred" {
                total = (total ?? 1) * 100
            } else if w == "percent" {
                flush()
                if let last = out.last, Double(last) != nil { out[out.count - 1] = last + "%" } else { out.append(word) }
            } else {
                flush()
                out.append(word)
            }
        }
        flush()
        return out.joined(separator: " ")
    }
}
