import AVFoundation
import CoreAudio
import Speech
import SwiftUI

/// Everything the Mac plays, as it comes, without NotchIsland's own sounds. For captions and for meetings.
final class SoundFeed {
    private var tapID = AudioObjectID(kAudioObjectUnknown), deviceID = AudioObjectID(kAudioObjectUnknown), procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "notchisland.soundfeed", qos: .userInitiated)
    private(set) var format: AVAudioFormat?

    /// (Waits for the permission question, so never on the main thread.)
    func start(_ hear: @escaping (AVAudioPCMBuffer) -> Void) -> Bool {
        guard #available(macOS 14.2, *) else { return false }
        let about = CATapDescription(stereoGlobalTapButExcludeProcesses: [VolumeTap.ownProcess()].compactMap { $0 })
        (about.uuid, about.name, about.isPrivate, about.muteBehavior) = (UUID(), "NotchIsland listening", true, .unmuted)
        guard AudioHardwareCreateProcessTap(about, &tapID) == noErr, tapID != kAudioObjectUnknown else { return false }
        var place = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), stream = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(tapID, &place, 0, nil, &size, &stream) == noErr, let format = AVAudioFormat(streamDescription: &stream) else { stop(); return false }
        self.format = format
        let output = InputLock.current(input: false)
        let setup: [String: Any] = [kAudioAggregateDeviceNameKey: "NotchIsland Listening", kAudioAggregateDeviceUIDKey: "NotchIsland-Listening-\(UUID().uuidString)", kAudioAggregateDeviceMainSubDeviceKey: output,
                                    kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true, kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output]],
                                    kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: about.uuid.uuidString]]]
        guard AudioHardwareCreateAggregateDevice(setup as CFDictionary, &deviceID) == noErr else { stop(); return false }
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, queue) { _, input, _, _, _ in
            let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            // The tap comes last, after any microphone the output device has.
            guard let last = list.last, last.mDataByteSize > 0, let from = last.mData else { return }
            let frames = last.mDataByteSize / max(format.streamDescription.pointee.mBytesPerFrame, 1)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
            buffer.frameLength = frames
            memcpy(buffer.mutableAudioBufferList.pointee.mBuffers.mData, from, Int(last.mDataByteSize))
            hear(buffer)
        }
        guard status == noErr, AudioDeviceStart(deviceID, procID) == noErr else { stop(); return false }
        return true
    }

    func stop() {
        if let procID { AudioDeviceStop(deviceID, procID); AudioDeviceDestroyIOProcID(deviceID, procID) }
        procID = nil
        if deviceID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(deviceID) }
        if tapID != kAudioObjectUnknown, #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tapID) }
        (deviceID, tapID) = (AudioObjectID(kAudioObjectUnknown), AudioObjectID(kAudioObjectUnknown))
        queue.sync {}
    }
}

// MARK: - Captions for everything

/// Writes what's being said in any film, call or stream at the bottom of the screen. All of it happens on this Mac.
final class LiveCaptions: ObservableObject {
    static let shared = LiveCaptions()
    @Published private(set) var isOn = false
    @Published fileprivate(set) var words = ""
    private var feed: SoundFeed?
    private var recogniser: SFSpeechRecognizer?
    private let request = Locked<SFSpeechAudioBufferRecognitionRequest?>(nil)
    private var task: SFSpeechRecognitionTask?
    private var panel: NSPanel?
    private var turn = 0, failures = 0
    private var before = ""

    func toggle() { isOn ? stop() : start() }

    private func start() {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized else { PermissionCenter.shared.ask(.speech); return Toolbox.shared.say("captions.bubble", "Allow Speech Recognition first", for: 4) }
                guard let recogniser = SFSpeechRecognizer(), recogniser.supportsOnDeviceRecognition else { return Toolbox.shared.say("captions.bubble", "Your language isn’t on this Mac yet: switch on Dictation", for: 5) }
                guard !self.isOn else { return }
                self.recogniser = recogniser
                (self.isOn, self.words, self.before, self.failures) = (true, "", "", 0)
                let feed = SoundFeed()
                self.feed = feed
                DispatchQueue.global(qos: .userInitiated).async {
                    let ok = feed.start { [weak self] buffer in self?.request.with { $0?.append(buffer) } }
                    DispatchQueue.main.async {
                        guard self.isOn, self.feed === feed else { return feed.stop() }
                        guard ok else { self.stop(); PermissionCenter.shared.ask(.systemAudio); return Toolbox.shared.say("captions.bubble", "Allow System Audio first", for: 4) }
                        self.show()
                        self.listen()
                    }
                }
            }
        }
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        turn += 1
        request.with { $0?.endAudio(); $0 = nil }
        task?.cancel()
        task = nil
        let old = feed
        feed = nil
        DispatchQueue.global().async { old?.stop() }
        if let panel { NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; panel.animator().alphaValue = 0 }) { panel.orderOut(nil) } }
        panel = nil
    }

    /// One recognition lasts about a minute, so they follow each other.
    private func listen() {
        guard isOn, let recogniser else { return }
        turn += 1
        let mine = turn, new = SFSpeechAudioBufferRecognitionRequest(), began = Date()
        new.shouldReportPartialResults = true
        new.requiresOnDeviceRecognition = true
        new.addsPunctuation = true
        request.with { $0?.endAudio(); $0 = new }
        task = recogniser.recognitionTask(with: new) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.turn == mine else { return }
                if let result { self.words = String((self.before + " " + result.bestTranscription.formattedString).suffix(220)).trimmingCharacters(in: .whitespaces) }
                guard error != nil || result?.isFinal == true else { return }
                self.failures = error != nil && Date().timeIntervalSince(began) < 1 ? self.failures + 1 : 0
                guard self.failures < 6 else {
                    self.stop()
                    return Toolbox.shared.say("captions.bubble", error.map(SpeechWriter.isDictationOff) == true ? SpeechWriter.off : "Captions aren’t working right now", for: 5)
                }
                self.before = String(self.words.suffix(90))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { if self.turn == mine { self.listen() } }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 50) { [weak self] in
            guard let self, self.turn == mine else { return }
            self.before = String(self.words.suffix(90))
            self.listen()
        }
    }

    private func show() {
        guard let screen = NSScreen.underPointer else { return }
        let wide = min(screen.frame.width * 0.62, 860), panel = OverlayPanel(NSRect(x: screen.frame.midX - wide / 2, y: screen.visibleFrame.minY + 46, width: wide, height: 110), clicks: true)
        panel.isMovableByWindowBackground = true
        panel.contentView = CaptionHost(rootView: CaptionView(captions: self))
        self.panel = panel
        panel.fade()
    }
    private final class CaptionHost: NSHostingView<CaptionView> {
        override var mouseDownCanMoveWindow: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

private struct CaptionView: View {
    @ObservedObject var captions: LiveCaptions
    @State private var isOver = false
    var body: some View {
        Text(captions.words.isEmpty ? "Listening…" : captions.words).font(.system(size: 21, weight: .semibold)).multilineTextAlignment(.center).lineLimit(3).truncationMode(.head).foregroundStyle(.white.opacity(captions.words.isEmpty ? 0.5 : 1))
            .padding(.horizontal, 34).padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 54)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.black.opacity(0.82)))
            .overlay(alignment: .topTrailing) { if isOver { Button { captions.stop() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 22, height: 22).background(Circle().fill(.white.opacity(0.2))) }.buttonStyle(.plain).foregroundStyle(.white).padding(8) } }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .onHover { isOver = $0 }
    }
}

// MARK: - Meetings written down

/// Records both sides of a call, you and the others, and writes it all down afterwards, on this Mac.
final class MeetingScribe: ObservableObject {
    static let shared = MeetingScribe()
    @Published private(set) var since: Date?
    @Published private(set) var isWriting = false
    private var feed: SoundFeed?
    private var file: AVAudioFile?
    private let writing = NSLock()
    private var recorder: AVAudioRecorder?
    private var folder: URL?
    private var offset = 0.0
    private var title = ""

    func toggle() { since == nil ? start() : finish() }

    private func start() {
        guard !isWriting else { return Toolbox.shared.say("waveform", "Still writing down the last one") }
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async {
                guard granted else { PermissionCenter.shared.ask(.microphone); return Toolbox.shared.say("mic.fill", "Allow the microphone first", for: 4) }
                self.begin()
            }
        }
    }

    private func begin() {
        guard since == nil, let folder = try? DocumentTools.temporaryFolder() else { return }
        self.folder = folder
        let event = Toolbox.shared.model?.calendar.upcoming.first { $0.start.timeIntervalSinceNow < 900 && $0.end > Date() }
        title = event?.title ?? "Meeting"
        let feed = SoundFeed()
        self.feed = feed
        let others = folder.appendingPathComponent("others.caf"), mine = folder.appendingPathComponent("mine.m4a")
        recorder = try? AVAudioRecorder(url: mine, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 24_000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000])
        guard recorder?.record() == true else { self.feed = nil; return Toolbox.shared.say("mic.slash.fill", "The microphone can’t be used right now") }
        let now = Date()
        since = now
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = feed.start { [weak self] buffer in
                guard let self else { return }
                self.writing.withLock {
                    if self.file == nil {
                        self.offset = Date().timeIntervalSince(now)
                        self.file = try? AVAudioFile(forWriting: others, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: buffer.format.sampleRate, AVNumberOfChannelsKey: buffer.format.channelCount], commonFormat: buffer.format.commonFormat, interleaved: buffer.format.isInterleaved)
                    }
                    try? self.file?.write(from: buffer)
                }
            }
            DispatchQueue.main.async { if !ok { self.feed = nil; PermissionCenter.shared.ask(.systemAudio) } }
            Toolbox.shared.card("meeting", "waveform", .red, "Writing down “\(self.title)”", ok ? "Tell the others: in many places you have to" : "Only your side. Allow System Audio for the others", ["Stop"], for: 7) { if $0 == 0 { self.finish() } }
        }
    }

    func finish() {
        guard let began = since, let folder else { return }
        since = nil
        isWriting = true
        recorder?.stop()
        recorder = nil
        let feed = feed, title = title
        self.feed = nil
        Toolbox.shared.card("meeting", "waveform", .purple, "Writing it down…", "This takes a while for a long meeting", for: 6)
        DispatchQueue.global(qos: .userInitiated).async {
            feed?.stop()
            let offset = self.writing.withLock { () -> Double in self.file = nil; return self.offset }
            defer { try? FileManager.default.removeItem(at: folder) }
            var notes = MeetingNotes(), trouble: Error?
            for (name, mine, start) in [("mine.m4a", true, 0), ("others.caf", false, offset)] {
                let file = folder.appendingPathComponent(name)
                guard FileManager.default.fileExists(atPath: file.path) else { continue }
                do { notes.lines += Self.sentences(try SpeechWriter.words(in: file, work: Work()), mine, start) } catch { trouble = error }
            }
            guard !notes.lines.isEmpty else {
                DispatchQueue.main.async { self.isWriting = false }
                return Toolbox.shared.card("meeting", "waveform", .orange, "Nothing was written down", (trouble as? LocalizedError)?.errorDescription ?? "Nobody seems to have spoken", for: 9)
            }
            let when = began.formatted(date: .long, time: .shortened), said = notes.merged.map { ($0.mine ? "Me: " : "Others: ") + $0.text }.joined(separator: "\n"), all = notes
            Task {
                let summary = Intelligence.problem == nil ? try? await Summary.write(said) : nil
                let text = all.markdown(title: title, date: when, summary: summary), tasks = MeetingNotes.tasks(all.merged.map(\.text).joined(separator: "\n"))
                await MainActor.run {
                    self.isWriting = false
                    Toolbox.shared.model?.retract("meeting")
                    ToolWindow.show("meeting-\(began.timeIntervalSince1970)", title, NSSize(width: 620, height: 600)) { MeetingView(title: title, text: text, tasks: tasks) }
                }
            }
        }
    }

    private static func sentences(_ words: [SpeechWriter.Word], _ mine: Bool, _ offset: Double) -> [MeetingNotes.Line] {
        var lines: [MeetingNotes.Line] = [], text = "", start = 0.0, end = 0.0
        for word in words {
            if !text.isEmpty, word.start - end > 1 || ".!?".contains(text.last!) { lines.append(.init(mine: mine, at: start + offset, text: text)); text = "" }
            if text.isEmpty { start = word.start }
            text += (text.isEmpty ? "" : " ") + word.text
            end = word.end
        }
        if !text.isEmpty { lines.append(.init(mine: mine, at: start + offset, text: text)) }
        return lines
    }
}

private struct MeetingView: View {
    let title: String
    @State var text: String
    let tasks: [String]
    @State private var added = false

    var body: some View {
        VStack(spacing: 0) {
            TextEditor(text: $text).font(.body).padding(8)
            Divider()
            HStack {
                Text("Recorded and written on this Mac. The recording has been deleted.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if !tasks.isEmpty {
                    Button(added ? "Added" : "\(tasks.count) to To-Do") { Toolbox.shared.model?.notes.todos.append(contentsOf: tasks.map { TodoItem(text: $0) }); added = true }.disabled(added)
                }
                Button("To Notes", action: toNotes)
                Button("Save…", action: save).buttonStyle(.borderedProminent)
            }
            .padding(14)
        }
    }
    private func toNotes() {
        // (The text goes in as it is, by way of a file: nothing in it can be taken for a command.)
        let html = "<h1>\(title.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;"))</h1>" + Prose(markdown: text).htmlBody(), file = FileManager.default.temporaryDirectory.appendingPathComponent("NotchIsland-\(UUID().uuidString).html")
        DispatchQueue.global(qos: .userInitiated).async {
            try? html.write(to: file, atomically: true, encoding: .utf8)
            defer { try? FileManager.default.removeItem(at: file) }
            let made = Toolbox.run("/usr/bin/osascript", ["-e", "on run argv", "-e", "set words to read (POSIX file (item 1 of argv)) as «class utf8»", "-e", "tell application \"Notes\" to make new note with properties {body:words}", "-e", "end run", file.path])
            Toolbox.shared.say("note.text", made.ok ? "It’s in Notes" : "Notes didn’t take it. Allow it in System Settings → Privacy → Automation", for: made.ok ? 2.4 : 6)
        }
    }
    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = title.replacingOccurrences(of: "/", with: "-") + ".md"
        if panel.runModal() == .OK, let url = panel.url { do { try text.write(to: url, atomically: true, encoding: .utf8) } catch { Ask.sorry("It couldn’t be saved", error) } }
    }
}
