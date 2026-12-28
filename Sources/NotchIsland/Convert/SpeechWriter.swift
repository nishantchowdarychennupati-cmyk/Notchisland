import AVFoundation
import Speech

/// Writes down what's said in a recording or film, with the moment of every word. All of it happens on this Mac.
enum SpeechWriter {
    typealias Word = (text: String, start: Double, end: Double)

    static func words(in url: URL, work: Work) throws -> [Word] {
        let folder = try DocumentTools.temporaryFolder(), wave = folder.appendingPathComponent("speech.wav")
        defer { try? FileManager.default.removeItem(at: folder) }
        try MovieTools.plain(url, to: wave, rate: 16_000, channels: 1, work: work)
        // (Apple's newer transcriber is made for long recordings.)
        if #available(macOS 26.0, *) {
            do {
                let words = try MovieTools.wait { try await transcribe(wave, work: work) }
                if !words.isEmpty { return words }
            } catch { NSLog("The new transcriber: %@", String(describing: error)) }
        }
        try work.check()
        return try recognise(wave, folder: folder, work: work)
    }

    @available(macOS 26.0, *)
    private static func transcribe(_ wave: URL, work: Work) async throws -> [Word] {
        guard SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current) else { throw ConvertTrouble("No transcriber") }
        let writer = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        // Its model for your language is fetched by macOS once, if it isn't there yet.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [writer]) { try await request.downloadAndInstall() }
        let file = try AVAudioFile(forReading: wave), length = Double(file.length) / file.fileFormat.sampleRate, analyser = SpeechAnalyzer(modules: [writer])
        async let gathered: [Word] = {
            var words: [Word] = []
            for try await result in writer.results {
                if work.isCancelled { throw CancellationError() }
                for run in result.text.runs {
                    guard let range = run.audioTimeRange else { continue }
                    let text = String(result.text[run.range].characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    // Signs that come by themselves belong to the word before.
                    if text.allSatisfy({ $0.isPunctuation }), !words.isEmpty { words[words.count - 1].text += text } else if !text.isEmpty { words.append((text, range.start.seconds, range.end.seconds)) }
                    if length > 0 { work.step(0.5 + range.end.seconds / length / 2) }
                }
            }
            return words
        }()
        if let last = try await analyser.analyzeSequence(from: file) { try await analyser.finalizeAndFinish(through: last) } else { await analyser.cancelAndFinishNow() }
        return try await gathered
    }

    /// The transcriber of macOS 14 and 15. It loses the thread in long recordings, so it gets them in pieces, cut where nobody speaks.
    private static func recognise(_ wave: URL, folder: URL, work: Work) throws -> [Word] {
        let allowed: SFSpeechRecognizerAuthorizationStatus = try MovieTools.wait { await withCheckedContinuation { next in SFSpeechRecognizer.requestAuthorization { next.resume(returning: $0) } } }
        guard allowed == .authorized else { throw ConvertTrouble("NotchIsland needs Speech Recognition for this: Settings → Permissions") }
        guard let recogniser = SFSpeechRecognizer(), recogniser.isAvailable else { throw ConvertTrouble("macOS can't write down speech in your language") }
        guard recogniser.supportsOnDeviceRecognition else { throw ConvertTrouble("Your language isn't on this Mac yet: switch on Dictation in System Settings → Keyboard") }
        let data = try Data(contentsOf: wave, options: .alwaysMapped)
        guard let (rate, _, range) = WaveFile.read(data) else { throw ConvertTrouble("The sound can't be read") }
        let pieces = SpeechPieces.cut(data.subdata(in: range), rate: rate)
        var words: [Word] = [], trouble: NSError?
        for (i, piece) in pieces.enumerated() {
            try work.check()
            let part = folder.appendingPathComponent("part\(i).wav"), bytes = data.subdata(in: (range.lowerBound + piece.lowerBound * 2)..<(range.lowerBound + piece.upperBound * 2)), offset = Double(piece.lowerBound) / Double(rate)
            try (WaveFile.head(bytes: bytes.count, rate: rate, channels: 1) + bytes).write(to: part)
            let request = SFSpeechURLRecognitionRequest(url: part)
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            request.addsPunctuation = true
            request.taskHint = .dictation
            let ended = DispatchSemaphore(value: 0)
            var isOver = false, heard = Stretches<[Word]>()
            let task = recogniser.recognitionTask(with: request) { result, error in
                guard !isOver else { return }
                if let result {
                    let said: [Word] = result.bestTranscription.segments.map { ($0.substring, offset + $0.timestamp, offset + $0.timestamp + $0.duration) }
                    heard.hear(said, text: result.bestTranscription.formattedString, isOver: result.speechRecognitionMetadata != nil)
                }
                // (1110: nothing was said in this piece. Anything else is a real reason, and you should hear it.)
                if let error = error as NSError?, error.code != 1110 { trouble = error }
                guard error != nil || result?.isFinal == true else { return }
                isOver = true
                words += timed(heard.all, from: offset, to: Double(piece.upperBound) / Double(rate))
                ended.signal()
            }
            // (macOS sometimes never answers, so it gets four times as long as the piece is.)
            let latest = Date().addingTimeInterval(30 + 4 * Double(piece.count) / Double(rate))
            while ended.wait(timeout: .now() + 0.2) == .timedOut {
                if work.isCancelled { task.cancel(); break }
                if Date() > latest { task.cancel(); throw ConvertTrouble("macOS didn't answer. Switch Dictation on in System Settings → Keyboard, then try again") }
            }
            try? FileManager.default.removeItem(at: part)
            work.step(0.5 + Double(i + 1) / Double(pieces.count) / 2)
        }
        try work.check()
        guard words.isEmpty else { return words }
        guard let trouble else { throw ConvertTrouble("Nobody seems to speak in it") }
        NSLog("The transcriber: %@", trouble.description)
        throw ConvertTrouble(isDictationOff(trouble) ? "\(off), then try again" : "macOS couldn't write it down: \(trouble.localizedDescription)")
    }

    /// Until a stretch is over, its words have no times. If it never says so, they're spread over the time that's left for them.
    static func timed(_ stretches: [[Word]], from start: Double, to end: Double) -> [Word] {
        var words: [Word] = [], latest = start
        for (i, stretch) in stretches.enumerated() {
            if let last = stretch.last, last.end > latest { words += stretch; latest = last.end; continue }
            let next = stretches[(i + 1)...].lazy.compactMap { $0.first?.start }.first { $0 > latest } ?? end, step = max(next - latest, 0) / Double(max(stretch.count, 1))
            words += stretch.enumerated().map { ($1.text, latest + step * Double($0), latest + step * Double($0 + 1)) }
            latest = max(next, latest)
        }
        return words
    }

    /// Siri and Dictation are both switched off, and without them macOS doesn't understand a word.
    static func isDictationOff(_ error: Error) -> Bool { (error as NSError).code == 201 || error.localizedDescription.contains("Dictation") }
    static let off = "Dictation is off. Switch it on in System Settings → Keyboard"
}

/// Cuts a recording into pieces of up to 50 seconds, in the quietest moments.
enum SpeechPieces {
    /// 16-bit samples of one channel. Gives ranges of samples.
    static func cut(_ data: Data, rate: Int, longest: Double = 50) -> [Range<Int>] {
        let count = data.count / 2, step = rate / 20
        guard count > 0, step > 0 else { return [] }
        // How loud each twentieth of a second is.
        let levels: [Float] = data.withUnsafeBytes { raw in
            let all = raw.bindMemory(to: Int16.self)
            return stride(from: 0, to: count, by: step).map { from in
                var sum: Float = 0
                let to = min(from + step, count)
                for i in from..<to { let v = Float(Int16(littleEndian: all[i])); sum += v * v }
                return sum / Float(to - from)
            }
        }
        var out: [Range<Int>] = [], start = 0
        let most = Int(longest * 20), least = most / 2
        while levels.count - start > most {
            // The quietest half second in the second half.
            var best = start + most, quiet = Float.infinity
            for i in (start + least)..<(start + most - 10) { let sum = levels[i..<(i + 10)].reduce(0, +); if sum < quiet { (best, quiet) = (i + 5, sum) } }
            out.append(start * step..<best * step)
            start = best
        }
        if start * step < count { out.append(start * step..<count) }
        return out
    }
}
