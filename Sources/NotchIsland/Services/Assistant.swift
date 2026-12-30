import AppKit
import Combine
import EventKit
import SwiftUI

/// Speak to the island: it listens until you stop talking, works out what you meant and does it.
/// Speech is recognised on this Mac, and questions go to Apple's on-device model.
final class Assistant: ObservableObject {
    enum Phase: Equatable { case idle, listening, thinking, answered }

    struct Reply: Equatable {
        var symbol: String
        var color: Color
        var title: String
        var text = ""
        /// Words for the button next to it, if there's an obvious next step.
        var action: String?

        static func == (a: Reply, b: Reply) -> Bool { a.symbol == b.symbol && a.title == b.title && a.text == b.text && a.action == b.action }
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var reply: Reply?
    /// What it's working on: your words, or the job you picked.
    @Published private(set) var subject = ""
    /// What it says while it's busy.
    private(set) var waiting = "Thinking…"
    /// Its own ear, apart from dictation, so what you say to it isn't copied anywhere.
    let ear: DictationService
    private(set) var act: (() -> Void)?

    private unowned let model: IslandModel
    private var prefs: Preferences { model.prefs }
    private var dismissWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()
    private var run = 0

    var isListening: Bool { phase == .listening }
    var isBusy: Bool { phase != .idle }

    init(model: IslandModel) {
        self.model = model
        ear = DictationService(prefs: model.prefs)
        ear.stopsAfterSilence = 1.4
        ear.onFinished = { [weak self] text in self?.hear(text) }
        ear.$isRecording.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] recording in
            guard let self else { return }
            // Nothing was said.
            if !recording, self.phase == .listening { self.dismiss() }
            // Put away while macOS was still asking for the microphone: don't listen after all.
            if recording, self.phase != .listening { self.ear.stop(silently: true) }
        }
        .store(in: &cancellables)
        ear.$errorMessage.compactMap { $0 }.receive(on: DispatchQueue.main).sink { [weak self] message in
            guard let self else { return }
            answer(Reply(symbol: "mic.slash.fill", color: .orange, title: message, action: ear.canBePutRight ? "Open Settings" : nil), for: 8) { self.ear.putRight() }
        }
        .store(in: &cancellables)
    }

    func toggle() {
        switch phase {
        case .listening: ear.stop()
        case .thinking: dismiss()
        case .idle, .answered: listen()
        }
    }

    /// What it's asking for, when it isn't an open question.
    private(set) var prompt: String?
    private var handler: ((String) -> Void)?

    /// Listens for something in particular (a reply, a name) and hands over the words instead of acting on them.
    func listen(prompt: String, then handler: @escaping (String) -> Void) {
        listen()
        self.prompt = prompt
        self.handler = handler
    }

    /// Shows a result with a button that has to be pressed for it to happen.
    func offer(_ reply: Reply, for seconds: TimeInterval, action: @escaping () -> Void) { answer(reply, for: seconds, action: action) }

    func listen() {
        dismissWork?.cancel()
        run += 1
        prompt = nil
        handler = nil
        reply = nil
        act = nil
        phase = .listening
        model.open()
        ear.clear()
        ear.start()
        if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    }

    func dismiss() {
        dismissWork?.cancel()
        run += 1
        if ear.isRecording { ear.stop(silently: true) }
        if phase != .idle { phase = .idle }
        reply = nil
        act = nil
        prompt = nil
        handler = nil
    }

    // MARK: Typing

    /// The same as saying it, for when you'd rather not talk.
    func type(_ text: String, as intent: VoiceIntent) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        dismiss()
        subject = words
        waiting = "Thinking…"
        phase = .thinking
        model.open()
        perform(intent)
    }

    /// Typed words are shorter than spoken ones. "Lunch with Sam tomorrow 1pm" is an event, though nobody said "schedule".
    static func understand(typed text: String) -> VoiceIntent {
        let intent = VoiceIntent.understand(text)
        guard case .ask(let words) = intent, !VoiceIntent.isQuestion(words), let found = date(in: words), !removing(found.range, from: words).isEmpty else { return intent }
        return .event(words)
    }

    /// What would happen with these words, in a title and a detail.
    static func preview(of intent: VoiceIntent, typed text: String) -> Reply {
        func line(_ symbol: String, _ color: Color, _ title: String, _ detail: String = "") -> Reply { Reply(symbol: symbol, color: color, title: title, text: detail) }
        func when(_ date: Date) -> String {
            let day = Calendar.current
            let time = date.formatted(date: .omitted, time: .shortened)
            if day.isDateInToday(date) { return "today at \(time)" }
            if day.isDateInTomorrow(date) { return "tomorrow at \(time)" }
            return "\(date.formatted(.dateTime.weekday(.wide).day().month(.wide))) at \(time)"
        }
        switch intent {
        case .timer(let seconds, let name): return line("timer", .orange, name.isEmpty ? "Start a timer" : "Timer: \(name)", QuickTime.describe(seconds))
        case .alarm(let words):
            let time = date(in: words)?.date ?? date(in: "at \(words)")?.date
            return line("alarm.fill", .orange, "Set an alarm", time.map(when) ?? "At what time?")
        case .focus: return line("brain.head.profile", .orange, "Start a focus session")
        case .stopTimer: return line("timer", .orange, "Stop the timer")
        case .pauseTimer: return line("pause.circle.fill", .orange, "Pause the timer")
        case .resumeTimer: return line("timer", .orange, "Carry on with the timer")
        case .timeLeft: return line("timer", .orange, "How long is left")
        case .reminder(let words):
            let found = date(in: words)
            return line("checklist", .orange, "Remind me: \(sentence(found.map { removing($0.range, from: words) } ?? words))", found.map { when($0.date) } ?? "")
        case .event(let words):
            guard let found = date(in: words) else { return line("calendar", .red, "New event: \(sentence(words))", "When is it?") }
            let title = sentence(removing(found.range, from: words))
            return line("calendar.badge.plus", .red, title.isEmpty ? "New event" : "New event: \(title)", when(found.date))
        case .todo(let words): return line("checklist", .orange, "Add to your to-dos", sentence(words))
        case .note(let words): return line("note.text", .yellow, "Add to your scratchpad", sentence(words))
        case .play: return line("play.fill", .pink, "Play")
        case .pause: return line("pause.fill", .pink, "Pause")
        case .next: return line("forward.fill", .pink, "Next song")
        case .previous: return line("backward.fill", .pink, "Previous song")
        case .shuffle: return line("shuffle", .pink, "Shuffle")
        case .stopMusic(let seconds): return line("moon.zzz.fill", .indigo, "Stop the music", "in \(QuickTime.describe(seconds))")
        case .volume: return line("speaker.wave.2.fill", .white, "Change the volume")
        case .brightness: return line("sun.max.fill", .yellow, "Change the brightness")
        case .open(let name): return line("arrow.up.forward.app.fill", .blue, "Open \(name)")
        case .quit(let name): return line("xmark.app.fill", .red, "Quit \(name)")
        case .set(let item, let on):
            let names: [VoiceIntent.Switch: String] = [.darkMode: "Dark Mode", .wifi: "Wi-Fi", .bluetooth: "Bluetooth", .nightShift: "Night Shift", .keepAwake: "Keep Awake", .microphone: "the microphone", .sound: "the sound"]
            return line("switch.2", .blue, "\(on == nil ? "Switch" : "Turn") \(names[item] ?? "it")", on.map { $0 ? "on" : "off" } ?? "")
        case .window(let name): return line(SnapLayout(rawValue: name)?.symbol ?? "macwindow", .cyan, "Move this window", SnapLayout(rawValue: name)?.title ?? "")
        case .capture(let what):
            switch what {
            case .area: return line("camera.viewfinder", .cyan, "Screenshot of an area")
            case .window: return line("macwindow", .cyan, "Screenshot of a window")
            case .screen: return line("display", .cyan, "Screenshot of the whole screen")
            case .record: return line("record.circle", .red, "Record the screen")
            case .stopRecording: return line("stop.circle.fill", .red, "Stop recording")
            case .text: return line("text.viewfinder", .cyan, "Copy text from the screen")
            case .color: return line("eyedropper", .cyan, "Pick a colour")
            case .pin: return line("pin.fill", .cyan, "Pin a part of the screen")
            }
        case .weather: return line("cloud.sun.fill", .cyan, "The weather now")
        case .battery: return line("battery.75", .green, "How the battery is doing")
        case .nextEvent: return line("calendar", .red, "What’s next in your calendar")
        case .date: return line("calendar", .red, Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
        case .time(let place):
            guard !place.isEmpty else { return line("clock.fill", .cyan, Date().formatted(date: .omitted, time: .shortened)) }
            guard let zone = zone(named: place) else { return line("clock.fill", .cyan, "The time in \(place)") }
            return line("clock.fill", .cyan, Date().formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone)), ClockRow.city(zone))
        case .compute(let sum):
            if let unit = QuickUnits.convert(sum) { return line("ruler.fill", .cyan, unit.text, unit.question) }
            return line("equal.circle.fill", .orange, QuickMath.evaluate(sum).map(QuickMath.format) ?? "", sum)
        case .clipboard(let action): return line("sparkles", .purple, action.title, "What you copied last")
        case .search(let words): return line("magnifyingglass", .blue, "Search the web", words)
        case .runShortcut(let name): return line("square.2.layers.3d.fill", .pink, "Run a shortcut", name)
        case .speedTest: return line("gauge.with.dots.needle.67percent", .green, "Test the internet speed", "Takes about 15 seconds")
        case .lock: return line("lock.fill", .white, "Lock the screen")
        case .sleepDisplay: return line("display", .white, "Turn the display off")
        case .screenSaver: return line("sparkles.tv", .white, "Start the screen saver")
        case .clean: return line("sparkles", .white, "Cleaning mode")
        case .close: return line("xmark.circle.fill", .white, "Never mind")
        case .ask: return line("sparkles", .purple, "Ask", text)
        }
    }

    private func hear(_ text: String) {
        guard phase == .listening else { return }
        subject = text
        waiting = "Thinking…"
        phase = .thinking
        if let handler {
            self.handler = nil
            return handler(text)
        }
        perform(VoiceIntent.understand(text))
    }

    private func answer(_ reply: Reply, for seconds: TimeInterval = 4.5, action: (() -> Void)? = nil) {
        self.reply = reply
        act = action
        phase = .answered
        keep(for: seconds)
    }

    /// Goes away by itself, unless the pointer is resting on it.
    func keep(for seconds: TimeInterval) {
        dismissWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.dismiss() }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    // MARK: - Doing it

    func perform(_ intent: VoiceIntent) {
        let audio = model.audio, media = model.media
        switch intent {
        case .timer(let seconds, let name):
            let beside = model.timer.start(minutes: seconds / 60, name: name)
            answer(Reply(symbol: "timer", color: .orange, title: name.isEmpty ? "Timer started" : name, text: QuickTime.describe(seconds), action: "Stop")) {
                [model] in if let beside { model.timer.cancelOther(beside) } else { model.timer.cancel() }
            }
        case .alarm(let when):
            guard let date = Self.date(in: when)?.date ?? Self.date(in: "at \(when)")?.date, date > Date() else {
                return answer(Reply(symbol: "alarm", color: .orange, title: "When should it ring?", text: "Try “Wake me at 7:30”."))
            }
            let beside = model.timer.start(minutes: date.timeIntervalSinceNow / 60, name: "Alarm")
            answer(Reply(symbol: "alarm.fill", color: .orange, title: "Alarm for \(date.formatted(date: .omitted, time: .shortened))",
                         text: "Your Mac needs to be awake then.", action: "Cancel")) { [model] in
                if let beside { model.timer.cancelOther(beside) } else { model.timer.cancel() }
            }
        case .focus:
            model.startFocus()
            answer(Reply(symbol: "brain.head.profile", color: .orange, title: "Focus started", text: "\(prefs.pomodoroFocus) minutes", action: "Stop")) {
                [model] in model.timer.cancel()
            }
        case .stopTimer:
            model.timer.cancel()
            answer(Reply(symbol: "timer", color: .orange, title: "Timer stopped"))
        case .pauseTimer:
            model.timer.pause()
            answer(Reply(symbol: "pause.circle.fill", color: .orange, title: "Timer paused"))
        case .resumeTimer:
            model.timer.resume()
            answer(Reply(symbol: "timer", color: .orange, title: "Timer running", text: model.timer.formatted))
        case .timeLeft:
            answer(model.timer.isRunning ? Reply(symbol: "timer", color: .orange, title: model.timer.formatted,
                                                 text: (["left"] + model.timer.others.prefix(2).map { "\($0.name.isEmpty ? "Timer" : $0.name) \(QuickTimer.words($0.remaining(at: Date())))" }).joined(separator: " · "))
                   : Reply(symbol: "timer", color: .orange, title: "No timer is running"))
        case .reminder(let text): addReminder(text)
        case .event(let text): addEvent(text)
        case .todo(let text):
            let words = Self.sentence(text)
            model.notes.add(words)
            answer(Reply(symbol: "checklist", color: .orange, title: words, text: "Added to your to-dos"))
        case .note(let text):
            let words = Self.sentence(text)
            model.notes.scratchpad += (model.notes.scratchpad.isEmpty || model.notes.scratchpad.hasSuffix("\n") ? "" : "\n") + words
            answer(Reply(symbol: "note.text", color: .yellow, title: words, text: "Added to your scratchpad"))

        case .play, .pause:
            guard media.current != nil else {
                guard intent == .play else { return answer(Reply(symbol: "music.note", color: .pink, title: "Nothing is playing")) }
                media.startAgain()
                return answer(Reply(symbol: "play.fill", color: .pink, title: "Playing what you had on last"), for: 2.5)
            }
            if media.isPlaying != (intent == .play) { media.setPlaying(intent == .play) }
            answer(Reply(symbol: intent == .play ? "play.fill" : "pause.fill", color: .pink, title: intent == .play ? "Playing" : "Paused",
                         text: media.current?.title ?? ""), for: 2.5)
        case .next:
            media.nextTrack()
            answer(Reply(symbol: "forward.fill", color: .pink, title: "Next song"), for: 2)
        case .previous:
            media.previousTrack()
            answer(Reply(symbol: "backward.fill", color: .pink, title: "Previous song"), for: 2)
        case .shuffle:
            media.toggleShuffle()
            answer(Reply(symbol: "shuffle", color: .pink, title: "Shuffle"), for: 2)
        case .stopMusic(let seconds):
            model.sleepTimer.start(after: seconds)
            answer(Reply(symbol: "moon.zzz.fill", color: .indigo, title: "Music stops in \(QuickTime.describe(seconds))", action: "Cancel")) {
                [model] in model.sleepTimer.cancel()
            }
        case .volume(let amount):
            let level = Self.level(amount, from: Double(audio.volume))
            audio.setVolume(Float(level))
            answer(Reply(symbol: "speaker.wave.2.fill", color: .white, title: "Volume \(Int((level * 100).rounded()))%"), for: 2.2)
        case .brightness(let amount):
            guard model.brightness.isAvailable else { return answer(Reply(symbol: "sun.max", color: .yellow, title: "This display’s brightness can’t be changed")) }
            let level = Self.level(amount, from: Double(model.brightness.brightness))
            model.brightness.set(Float(level))
            answer(Reply(symbol: "sun.max.fill", color: .yellow, title: "Brightness \(Int((level * 100).rounded()))%"), for: 2.2)

        case .open(let name): open(name)
        case .quit(let name):
            let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
            guard let best = SpokenName.best(name, in: running.map { $0.localizedName ?? "" }) else {
                return answer(Reply(symbol: "xmark.app", color: .orange, title: "\(name) isn’t open"))
            }
            running[best.index].terminate()
            answer(Reply(symbol: "xmark.app.fill", color: .red, title: "Closing \(running[best.index].localizedName ?? name)"), for: 2.5)
        case .set(let item, let on): flip(item, on)
        case .window(let name):
            guard WindowSnapper.hasPermission else {
                PermissionCenter.shared.ask(.accessibility)
                return answer(Reply(symbol: "macwindow", color: .cyan, title: "Moving windows needs your permission"), for: 6)
            }
            if let layout = SnapLayout(rawValue: name), model.snapper.snapFrontWindow(to: layout) {
                answer(Reply(symbol: "macwindow", color: .cyan, title: layout.title), for: 2.2)
            } else {
                answer(Reply(symbol: "macwindow", color: .orange, title: "There’s no window to move"))
            }
        case .capture(let what): capture(what)

        case .weather:
            guard let now = model.weather.current else {
                return answer(Reply(symbol: "cloud.sun.fill", color: .cyan, title: "Weather is off", text: "Turn it on in Settings.", action: "Settings")) { [model] in model.openSettings() }
            }
            let rain = model.weather.rainText.map { " · \($0)" } ?? ""
            answer(Reply(symbol: WeatherService.symbol(code: now.code, isDay: now.isDay), color: .cyan,
                         title: "\(model.weather.formatted(now.temperature)) and \(WeatherService.describe(code: now.code).lowercased())",
                         text: "High \(model.weather.formatted(now.high)), low \(model.weather.formatted(now.low))\(rain)"), for: 6)
        case .battery:
            let battery = model.battery
            guard battery.hasBattery else { return answer(Reply(symbol: "powerplug.fill", color: .green, title: "This Mac has no battery")) }
            let time = battery.minutesRemaining.map { "\(QuickTime.describe(Double($0) * 60)) \(battery.isCharging ? "until full" : "left")" } ?? (battery.isPluggedIn ? "Plugged in" : "On battery")
            answer(Reply(symbol: battery.symbolName, color: battery.level <= 20 ? .red : .green, title: "\(battery.level)%", text: time))
        case .nextEvent:
            guard model.calendar.hasAccess else {
                return answer(Reply(symbol: "calendar", color: .red, title: "NotchIsland can’t see your calendar", action: "Allow")) { PermissionCenter.shared.ask(.calendars) }
            }
            if let next = model.nextEvent {
                answer(Reply(symbol: "calendar", color: .red, title: next.title, text: EventRow.timeText(for: next, now: Date()), action: next.link == nil ? nil : "Join"), for: 7) {
                    if let link = next.link { NSWorkspace.shared.open(link) }
                }
            } else {
                answer(Reply(symbol: "calendar", color: .red, title: "Nothing else coming up"))
            }
        case .date:
            answer(Reply(symbol: "calendar", color: .red, title: Date().formatted(.dateTime.weekday(.wide).day().month(.wide)), text: Date().formatted(.dateTime.year())))
        case .time(let place):
            guard !place.isEmpty else { return answer(Reply(symbol: "clock.fill", color: .cyan, title: Date().formatted(date: .omitted, time: .shortened))) }
            guard let zone = Self.zone(named: place) else { return ask("What time zone is \(place) in, and what is its offset from UTC?") }
            answer(Reply(symbol: "clock.fill", color: .cyan, title: Date().formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone)),
                         text: ClockRow.city(zone)))
        case .compute(let sum):
            if let unit = QuickUnits.convert(sum) {
                answer(Reply(symbol: "ruler.fill", color: .cyan, title: unit.text, text: unit.question, action: "Copy"), for: 8) { [model] in model.clipboard.copyText(unit.text) }
            } else if let value = QuickMath.evaluate(sum) {
                let text = QuickMath.format(value)
                answer(Reply(symbol: "equal.circle.fill", color: .orange, title: text, text: sum, action: "Copy"), for: 8) { [model] in model.clipboard.copyText(text) }
            }
        case .clipboard(let action):
            guard let item = model.clipboard.items.first(where: { $0.kind == .text }) else {
                return answer(Reply(symbol: "doc.on.clipboard", color: .cyan, title: "You haven’t copied any text yet"))
            }
            work(action, on: item.text)
        case .search(let words):
            Self.search(words)
            answer(Reply(symbol: "magnifyingglass", color: .blue, title: words, text: "Opened in your browser"), for: 2.2)
        case .runShortcut(let name):
            let best = model.shortcuts.all.map { ($0, QuickMatch.score(name, $0)) }.max { $0.1 < $1.1 }
            guard let best, best.1 > 0.3 else {
                model.shortcuts.loadIfNeeded()
                return answer(Reply(symbol: "square.2.layers.3d", color: .pink, title: "No shortcut called “\(name)”"))
            }
            model.shortcuts.run(best.0)
            answer(Reply(symbol: "square.2.layers.3d.fill", color: .pink, title: best.0, text: "Running"), for: 2.5)
        case .speedTest:
            if !model.isOpen { model.open() }
            think("Testing your connection", waiting: "Takes about 15 seconds") { try await SpeedTest.run().report } show: { [model] report in
                let parts = report.components(separatedBy: "\n")
                return (Reply(symbol: "gauge.with.dots.needle.67percent", color: .green, title: parts[0], text: parts.last ?? "", action: "Copy"), { model.clipboard.copyText(parts[0]) })
            }
        case .lock: finish { SystemSwitches.lockScreen() }
        case .sleepDisplay: finish { SystemSwitches.sleepDisplay() }
        case .screenSaver: finish { SystemSwitches.startScreenSaver() }
        case .clean: finish { [model] in model.startCleaning() }
        case .close: finish {}
        case .ask(let question): ask(question)
        }
    }

    /// Closes the island first, for things that would be odd with it open.
    private func finish(_ then: @escaping () -> Void) {
        dismiss()
        model.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: then)
    }

    private func open(_ name: String) {
        let said = SpokenName.clean(name)
        // "Open the timer tab" always means the island's own; otherwise an app with that very name goes first.
        let wantsTab = said.hasSuffix(" tab"), bare = wantsTab ? String(said.dropLast(4)) : said
        let tab = model.prefs.enabledTabs.map { ($0, QuickMatch.score(bare, $0.title)) }.max { $0.1 < $1.1 }.flatMap { $0.1 >= 0.75 ? $0.0 : nil }
        if let tab, wantsTab {
            dismiss()
            return model.select(tab)
        }
        if bare == "settings" || bare.hasSuffix("island settings") {
            dismiss()
            return model.openSettings()
        }
        AppCatalogue.shared.find(bare) { [weak self] app, exact in
            guard let self else { return }
            if let tab, !exact {
                self.dismiss()
                self.model.select(tab)
            } else if let app {
                NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
                self.answer(Reply(symbol: "arrow.up.forward.app.fill", color: .blue, title: "Opening \(app.name)"), for: 2)
            } else if let site = SpokenName.site(name) {
                NSWorkspace.shared.open(site.url)
                self.answer(Reply(symbol: "safari.fill", color: .blue, title: "Opening \(site.name)"), for: 2)
            } else {
                self.answer(Reply(symbol: "questionmark.app", color: .orange, title: "I couldn’t find “\(name)”", action: "Search the Web"), for: 7) { Self.search(name) }
            }
        }
    }

    private func flip(_ item: VoiceIntent.Switch, _ on: Bool?) {
        let switches = model.switches
        func say(_ symbol: String, _ color: Color, _ name: String, _ state: Bool) {
            answer(Reply(symbol: symbol, color: color, title: "\(name) \(state ? "on" : "off")"), for: 2.4)
        }
        switch item {
        case .darkMode:
            let state = on ?? !switches.isDark
            switches.setDark(state)
            say(state ? "moon.fill" : "sun.max.fill", .indigo, "Dark Mode", state)
        case .wifi:
            let state = on ?? !(switches.wifiOn ?? false)
            switches.setWiFi(state)
            say(state ? "wifi" : "wifi.slash", .blue, "Wi-Fi", state)
        case .bluetooth where !PermissionCenter.shared.isAllowed(.bluetooth):
            PermissionCenter.shared.ask(.bluetooth)
        case .bluetooth:
            let state = on ?? !(switches.bluetoothOn ?? false)
            switches.setBluetooth(state)
            say("dot.radiowaves.left.and.right", .blue, "Bluetooth", state)
        case .nightShift:
            let state = on ?? !(switches.nightShiftOn ?? false)
            switches.setNightShift(state)
            say("sun.horizon.fill", .orange, "Night Shift", state)
        case .keepAwake:
            let state = on ?? !model.keepAwake.isOn
            state ? model.keepAwake.start() : model.keepAwake.stop()
            say(state ? "cup.and.saucer.fill" : "cup.and.saucer", .orange, "Keep Awake", state)
        case .microphone:
            let state = on ?? model.mic.isMuted
            model.mic.setMuted(!state)
            say(state ? "mic.fill" : "mic.slash.fill", state ? .green : .red, "Microphone", state)
        case .sound:
            let state = on ?? model.audio.isMuted
            if model.audio.isMuted == state { model.audio.toggleMute() }
            say(state ? "speaker.wave.2.fill" : "speaker.slash.fill", .white, "Sound", state)
        }
    }

    private func capture(_ what: VoiceIntent.Capture) {
        let service = model.screenCapture
        finish {
            switch what {
            case .area: service.screenshot(.selection)
            case .window: service.screenshot(.window)
            case .screen: service.screenshot(.screen)
            case .record: if !service.isRecording { service.toggleRecording() }
            case .stopRecording: if service.isRecording { service.stopRecording() }
            case .text: service.copyTextFromScreen()
            case .color: service.pickColor()
            case .pin: service.pinArea()
            }
        }
    }

    // MARK: Calendar

    private func addReminder(_ text: String) {
        let found = Self.date(in: text)
        let title = Self.sentence(found.map { Self.removing($0.range, from: text) } ?? text)
        model.calendar.addReminder(title: title, due: found?.date) { [weak self] problem in
            guard let self else { return }
            if let problem {
                self.answer(Reply(symbol: "checklist", color: .orange, title: problem, action: "Open Settings"), for: 7) { PermissionCenter.shared.ask(.reminders) }
            } else {
                let when = found.map { $0.date.formatted(date: Calendar.current.isDateInToday($0.date) ? .omitted : .abbreviated, time: .shortened) }
                self.answer(Reply(symbol: "checklist", color: .orange, title: title, text: when.map { "Reminder for \($0)" } ?? "Added to Reminders"))
            }
        }
    }

    private func addEvent(_ text: String) {
        guard let found = Self.date(in: text) else {
            return answer(Reply(symbol: "calendar", color: .red, title: "When is it?", text: "Try “Schedule lunch with Sam tomorrow at 1”."), for: 6)
        }
        let title = Self.sentence(Self.removing(found.range, from: text))
        model.calendar.addEvent(title: title.isEmpty ? "Event" : title, start: found.date, minutes: found.minutes) { [weak self] problem in
            guard let self else { return }
            if let problem {
                self.answer(Reply(symbol: "calendar", color: .orange, title: problem, action: "Open Settings"), for: 7) { PermissionCenter.shared.ask(.calendars) }
            } else {
                self.answer(Reply(symbol: "calendar.badge.plus", color: .red, title: title, text: found.date.formatted(date: .complete, time: .shortened)))
            }
        }
    }

    /// The first date in the text, its place in it, and how long it lasts if that was said.
    private static func date(in text: String) -> (date: Date, range: NSRange, minutes: Int)? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        let match = detector.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))
        guard let match, var date = match.date else { return nil }
        // "at 6" said in the afternoon means this evening, not this morning.
        if date < Date(), Date().timeIntervalSince(date) < 12 * 3600, let later = Calendar.current.date(byAdding: .hour, value: 12, to: date), later > Date() { date = later }
        else if date < Date(), let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: date), Date().timeIntervalSince(date) < 24 * 3600 { date = tomorrow }
        return (date, match.range, match.duration > 0 ? Int(match.duration / 60) : 60)
    }

    private static func removing(_ range: NSRange, from text: String) -> String {
        let rest = (text as NSString).replacingCharacters(in: range, with: " ")
        var words = rest.split(separator: " ").map(String.init)
        // The little words that led into the date.
        while let last = words.last?.lowercased(), ["at", "on", "by", "for", "in", "from", "this", "next", "the"].contains(last) { words.removeLast() }
        return words.joined(separator: " ")
    }

    private static func sentence(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    private static func level(_ amount: VoiceIntent.Amount, from current: Double) -> Double {
        switch amount {
        case .up: return min(current + 0.125, 1)
        case .down: return max(current - 0.125, 0)
        case .set(let value): return value
        }
    }

    static func zone(named place: String) -> TimeZone? {
        let words = place.lowercased()
        let aliases = ["india": "Asia/Kolkata", "mumbai": "Asia/Kolkata", "delhi": "Asia/Kolkata", "hyderabad": "Asia/Kolkata", "bangalore": "Asia/Kolkata",
                       "california": "America/Los_Angeles", "san francisco": "America/Los_Angeles", "seattle": "America/Los_Angeles", "boston": "America/New_York",
                       "washington": "America/New_York", "miami": "America/New_York", "texas": "America/Chicago", "dallas": "America/Chicago", "uk": "Europe/London",
                       "england": "Europe/London", "france": "Europe/Paris", "germany": "Europe/Berlin", "spain": "Europe/Madrid", "italy": "Europe/Rome",
                       "japan": "Asia/Tokyo", "china": "Asia/Shanghai", "beijing": "Asia/Shanghai", "korea": "Asia/Seoul", "uae": "Asia/Dubai", "melbourne": "Australia/Melbourne"]
        if let id = aliases[words] { return TimeZone(identifier: id) }
        let wanted = words.replacingOccurrences(of: " ", with: "_")
        let match = TimeZone.knownTimeZoneIdentifiers.first { $0.lowercased().hasSuffix("/" + wanted) }
        return match.flatMap(TimeZone.init(identifier:))
    }

    // MARK: Apple Intelligence

    private func ask(_ question: String) {
        think(question, orSearch: question) { try await Intelligence.ask(question) } show: { [model] text in
            (Reply(symbol: "sparkles", color: .purple, title: question, text: text, action: "Copy"), { model.clipboard.copyText(text) })
        }
    }

    static func search(_ words: String) {
        var link = URLComponents(string: "https://www.google.com/search")
        link?.queryItems = [URLQueryItem(name: "q", value: words)]
        if let url = link?.url { NSWorkspace.shared.open(url) }
    }

    /// Summarises, rewrites, corrects or answers a piece of text and puts the result on the clipboard.
    func work(_ action: VoiceIntent.ClipAction, on text: String) {
        if !model.isOpen { model.open() }
        think(action.title) { try await Intelligence.work(action, on: text) } show: { [model] result in
            if action != .summarise { model.clipboard.copyText(result) }
            return (Reply(symbol: "sparkles", color: .purple, title: action == .summarise ? action.title : "\(action.title) and copied", text: result, action: "Copy"),
                    { model.clipboard.copyText(result) })
        }
    }

    /// `orSearch`: what to offer looking up on the web if Apple Intelligence can't help.
    private func think(_ title: String, orSearch words: String? = nil, waiting: String = "Thinking…", _ job: @escaping () async throws -> String,
                       show: @escaping (String) -> (Reply, () -> Void)) {
        dismissWork?.cancel()
        run += 1
        let mine = run
        reply = nil
        self.waiting = waiting
        subject = title
        phase = .thinking
        Task { @MainActor [weak self] in
            do {
                let text = try await job()
                guard let self, self.run == mine else { return }
                let (reply, action) = show(text)
                self.answer(reply, for: 12 + Double(text.count) / 14, action: action)
            } catch {
                guard let self, self.run == mine else { return }
                if let words {
                    self.answer(Reply(symbol: "magnifyingglass", color: .blue, title: words, text: error.localizedDescription, action: "Search the Web"), for: 9) {
                        Self.search(words)
                    }
                } else {
                    self.answer(Reply(symbol: "sparkles", color: .orange, title: error.localizedDescription), for: 6)
                }
            }
        }
    }
}

/// Every app on this Mac by name, read once in the background the first time it's needed.
final class AppCatalogue {
    struct App {
        let name: String
        let url: URL
        /// The name Finder shows, in your language.
        var shown = ""
        /// Both, ready to compare with what's typed.
        var folded = ""
        var fileName: String?
    }

    static let shared = AppCatalogue()
    private var apps: [App] = []
    private var readAt = Date.distantPast
    private let queue = DispatchQueue(label: "notchisland.apps", qos: .userInitiated)

    /// While typing: the app whose name starts this way, or has a word that does.
    func find(typed text: String, done: @escaping (App?) -> Void) {
        let wanted = text.lowercased()
        guard (2...30).contains(wanted.count) else { return done(nil) }
        queue.async {
            self.readIfNeeded()
            let found = self.apps.filter { $0.name.lowercased().hasPrefix(wanted) || $0.name.lowercased().contains(" " + wanted) }
            let best = found.min { a, b in
                let first = a.name.lowercased().hasPrefix(wanted), second = b.name.lowercased().hasPrefix(wanted)
                return first != second ? first : a.name.count < b.name.count
            }
            DispatchQueue.main.async { done(best) }
        }
    }

    /// All of them, by name. (At once on the main queue if they're known, so a list doesn't flicker into place.)
    func all(done: @escaping ([App]) -> Void) {
        queue.async {
            self.readIfNeeded()
            let apps = self.apps
            DispatchQueue.main.async { done(apps) }
        }
    }

    /// Again when something was installed or removed: then the folder has changed.
    private func readIfNeeded() {
        let stamp = Self.folders.map { folder in ((try? FileManager.default.attributesOfItem(atPath: folder))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0 }
        guard stamp != self.stamp || Date().timeIntervalSince(readAt) > 3600 else { return }
        self.stamp = stamp
        var seen = Set<String>()
        apps = Self.read().filter { seen.insert($0.url.path).inserted }.map { app in
            var app = app
            let shown = FileManager.default.displayName(atPath: app.url.path)
            app.shown = shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
            app.folded = QuickMatch.fold(app.shown)
            let own = QuickMatch.fold(app.name)
            app.fileName = own == app.folded ? nil : own
            return app
        }
        .sorted { $0.shown.localizedStandardCompare($1.shown) == .orderedAscending }
        readAt = Date()
    }

    private var stamp: [TimeInterval] = []
    private static let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications", "/System/Library/CoreServices/Applications"]

    /// The app, and whether its name is plainly the one that was said.
    func find(_ name: String, done: @escaping (App?, Bool) -> Void) {
        queue.async {
            self.readIfNeeded()
            let best = SpokenName.best(name, in: self.apps.map(\.name)), app = best.map { self.apps[$0.index] }
            DispatchQueue.main.async { done(app, best?.exact ?? false) }
        }
    }

    private static func read() -> [App] {
        var found: [App] = [App(name: "Finder", url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))]
        let files = FileManager.default
        for folder in folders {
            for item in (try? files.contentsOfDirectory(atPath: folder)) ?? [] {
                let path = folder + "/" + item
                if item.hasSuffix(".app") {
                    found.append(App(name: String(item.dropLast(4)), url: URL(fileURLWithPath: path)))
                } else if folder == "/Applications" {
                    // One level down: suites keep their apps in a folder.
                    for inner in (try? files.contentsOfDirectory(atPath: path)) ?? [] where inner.hasSuffix(".app") {
                        found.append(App(name: String(inner.dropLast(4)), url: URL(fileURLWithPath: path + "/" + inner)))
                    }
                }
            }
        }
        return found
    }
}
