import AppKit
import Combine
import PDFKit

/// Does what a slice of the ring says. Everything happens on this Mac, results land beside the originals, and nothing is ever
/// written over.
final class Converter: ObservableObject {
    static let shared = Converter()

    /// What was made, for the list of recent ones and for taking it back.
    struct Record: Codable, Identifiable, Equatable {
        var id = UUID()
        var date = Date()
        var recipe: String
        var title: String
        var files: [String]
        var before: Int
        var after: Int

        var urls: [URL] { files.map { URL(fileURLWithPath: $0) } }
        /// "4.2 MB → 610 KB", when there's something to compare.
        var sizes: String? { before > 0 && after > 0 && files.count > 0 ? "\(formatBytes(Double(before))) → \(formatBytes(Double(after)))" : nil }
        var saved: Int? { before > 0 && after > 0 && after < before ? Int((1 - Double(after) / Double(before)) * 100) : nil }
    }

    struct Progress: Equatable {
        var title: String
        var symbol: String
        var count: Int
        var fraction: Double
    }

    enum Outcome {
        /// `troubles`: what didn't work, file by file.
        case made(Record, troubles: [String])
        /// Something without a file: text that was copied.
        case said(symbol: String, String)
        case failed(String, details: [String])
        case cancelled
    }

    @Published private(set) var progress: Progress?
    @Published private(set) var recent: [Record] = []
    /// Called on the main queue after every conversion.
    var onDone: ((Outcome) -> Void)?

    private var work: Work?
    private var waiting: [() -> Void] = []
    private let queue = DispatchQueue(label: "notchisland.convert", qos: .userInitiated)
    private static let store = "convertRecent"

    private init() { recent = UserDefaults.standard.data(forKey: Self.store).flatMap { try? JSONDecoder().decode([Record].self, from: $0) } ?? [] }

    // MARK: Running

    func make(_ recipe: Recipe, of files: [URL], options: Work.Options, then: ((Outcome) -> Void)? = nil) {
        guard !files.isEmpty else { return }
        // One after the other: two films at once would only take longer.
        guard work == nil else { waiting.append { [weak self] in self?.make(recipe, of: files, options: options, then: then) }; return }
        let work = Work(options: options, count: files.count), kind = FileKind.of(files), title = "\(kind.count(files.count)) → \(recipe.label)"
        self.work = work
        progress = Progress(title: title, symbol: recipe.symbol, count: files.count, fraction: 0)
        var shown = 0.0
        work.onStep = { [weak self] fraction in
            // (Not for every hundredth: each one redraws the notch.)
            DispatchQueue.main.async { guard let self, self.work === work, fraction - shown > 0.012 || fraction >= 1 else { return }; shown = fraction; self.progress?.fraction = fraction }
        }
        queue.async { [weak self] in
            let outcome = Self.run(recipe, files, title: title, work: work)
            DispatchQueue.main.async {
                guard let self else { return }
                self.work = nil
                self.progress = nil
                if case .made(let record, _) = outcome { self.remember(record) }
                then?(outcome)
                self.onDone?(outcome)
                if !self.waiting.isEmpty { self.waiting.removeFirst()() }
            }
        }
    }

    func cancel() { waiting = []; work?.cancel() }

    /// Runs it here and now. (For the command line; the app goes through `make`.)
    static func run(_ recipe: Recipe, _ files: [URL], title: String, work: Work) -> Outcome {
        var made: [URL] = [], troubles: [String] = [], kept = 0
        func note(_ error: Error, _ file: URL?) {
            guard !(error is CancellationError) else { return }
            let words = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            troubles.append(file.map { files.count > 1 ? "\($0.lastPathComponent): \(words)" : words } ?? words)
        }
        do {
            if let one = try Cook.together(recipe.id, files, work) { made = one } else {
                // Pictures go through several at a time, everything else one by one.
                let isQuick = files.allSatisfy { FileKind($0) == .photo } && !recipe.id.hasPrefix("bigger"), lock = NSLock()
                var results = [[URL]](repeating: [], count: files.count)
                let handle: (Int) -> Void = { i in
                    guard !work.isCancelled else { return }
                    autoreleasepool {
                        do {
                            let result = try Cook.one(recipe.id, files[i], work.part(i))
                            lock.lock()
                            if result == [files[i]] { kept += 1 } else { results[i] = result }
                            lock.unlock()
                        } catch { lock.lock(); note(error, files[i]); lock.unlock() }
                        work.part(i).step(1)
                    }
                }
                // (Four at a time: ten big photos side by side would fill the memory.)
                if isQuick, files.count > 1 {
                    var next = 0
                    func take() -> Int? { lock.lock(); defer { lock.unlock() }; guard next < files.count else { return nil }; next += 1; return next - 1 }
                    DispatchQueue.concurrentPerform(iterations: min(4, files.count)) { _ in while let i = take() { handle(i) } }
                } else { files.indices.forEach(handle) }
                made = results.flatMap { $0 }
            }
        } catch let said as Cook.Said { return .said(symbol: said.symbol, said.words) } catch { note(error, nil) }
        if work.isCancelled {
            made.forEach { try? FileManager.default.removeItem(at: $0) }
            return .cancelled
        }
        guard !made.isEmpty else {
            if kept > 0 { return .failed(files.count == 1 ? "It's \(recipe.label) already" : "They're \(recipe.label) already", details: troubles) }
            return .failed(troubles.count == 1 ? troubles[0] : "None of them could be converted", details: troubles)
        }
        return .made(Record(recipe: recipe.id, title: title, files: made.map(\.path), before: files.reduce(0) { $0 + size(of: $1) }, after: made.reduce(0) { $0 + size(of: $1) }), troubles: troubles)
    }

    static func size(of url: URL) -> Int {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        guard values?.isDirectory == true else { return values?.fileSize ?? 0 }
        var sum = 0
        guard let all = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        for case let file as URL in all { sum += (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }
        return sum
    }

    // MARK: Recent

    private func remember(_ record: Record) {
        recent.insert(record, at: 0)
        if recent.count > 30 { recent.removeLast(recent.count - 30) }
        save()
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(recent), forKey: Self.store) }

    func clearRecent() { recent = []; save() }

    /// Puts the results in the Trash, where they can still be found. The originals were never touched.
    func undo(_ record: Record, then: ((Bool) -> Void)? = nil) {
        let files = record.urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        recent.removeAll { $0.id == record.id }
        save()
        guard !files.isEmpty else { then?(false); return }
        NSWorkspace.shared.recycle(files) { _, error in DispatchQueue.main.async { then?(error == nil) } }
    }
}

/// The recipes themselves.
enum Cook {
    /// It's done, and there's no file to show for it.
    struct Said: Error { let symbol: String, words: String }

    // MARK: Several files into one

    /// Nil when each file is on its own.
    static func together(_ id: String, _ files: [URL], _ work: Work) throws -> [URL]? {
        let first = files[0], kinds = Set(files.map(FileKind.init))
        /// Written under another name first, so that nothing half finished is left lying around.
        func one(_ name: String?, _ ending: String, _ write: (URL) throws -> Void) throws -> [URL] { [try finished(work.place(for: first, name: name, ending: ending), write)] }
        switch id {
        case "zip", "7z", "tar.gz", "tar.xz", "tar.zst", "tar.bz2", "tar", "cbz":
            // An archive on another archive format is repacked, not packed again.
            if kinds == [.archive] { return nil }
            let single = files.count == 1 ? (ShelfStore.isFolder(first) ? first.lastPathComponent : first.deletingPathExtension().lastPathComponent) : "Archive"
            return try one(single, id) { try ArchiveTools.pack(files, as: id, to: $0, work: work) }
        case "zip.lock":
            guard let password = work.options.password(false), !password.isEmpty else { throw CancellationError() }
            return try one((files.count == 1 ? first.deletingPathExtension().lastPathComponent : "Archive") + " (locked)", "zip") { try LockedZip.pack(files, password: password, to: $0, work: work) }
        case "pdf.merge",
             "pdf" where files.count > 1 && kinds.isSubset(of: [.photo, .pdf]):
            return try one("Combined", "pdf") { try PDFTools.merge(files, to: $0) }
        case "loop":
            // Every picture on the same ground, big enough for all of them.
            let images = try files.map { try PictureTools.load($0, longSide: 900) }, width = images.map(\.width).max()!, height = images.map(\.height).max()!
            let frames = images.map { image in PictureTools.draw(width: width, height: height, alpha: false) { context, _ in context.draw(image, in: CGRect(x: (width - image.width) / 2, y: (height - image.height) / 2, width: image.width, height: image.height)) } ?? image }
            return try one(first.deletingPathExtension().lastPathComponent + " (moving)", "gif") { try PictureTools.moving(.init(images: frames, seconds: Array(repeating: 0.8, count: frames.count)), as: "gif").write(to: $0) }
        case "pptx":
            var pictures: [SlidesWriter.Picture] = []
            func add(_ image: CGImage) throws { pictures.append(.init(data: try PictureTools.data(image, as: "jpg", quality: 0.88), ending: "jpg", width: image.width, height: image.height)) }
            for (i, file) in files.enumerated() {
                try work.check()
                if FileKind(file) == .pdf {
                    let pdf = try PDFTools.open(file)
                    for n in 0..<pdf.pageCount { try autoreleasepool { if let page = pdf.page(at: n), let image = PDFTools.picture(of: page, dpi: 150, longSide: 2400) { try add(image) } } }
                } else { try autoreleasepool { try add(try PictureTools.load(file, longSide: 2400)) } }
                work.step(Double(i + 1) / Double(files.count))
            }
            guard !pictures.isEmpty else { throw ConvertTrouble("There's nothing to put on slides") }
            return try one(nil, "pptx") { try SlidesWriter.write(pictures, title: first.deletingPathExtension().lastPathComponent).write(to: $0) }
        case "text":
            let words = try files.map { file in FileKind(file) == .pdf ? try PDFTools.prose(file, step: work.step).text() : try PDFTools.read(try PictureTools.load(file)).map(\.text).joined(separator: "\n") }.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else { throw ConvertTrouble("No words were found in it") }
            DispatchQueue.main.sync { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(words, forType: .string) }
            throw Said(symbol: "text.viewfinder", words: "Text copied · \(words.split(whereSeparator: \.isWhitespace).count) words")
        default: return nil
        }
    }

    static func finished(_ place: URL, _ write: (URL) throws -> Void) throws -> URL {
        let folder = try (try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: place.deletingLastPathComponent(), create: true)) ?? DocumentTools.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let draft = folder.appendingPathComponent(place.lastPathComponent)
        try write(draft)
        guard FileManager.default.fileExists(atPath: draft.path) else { throw ConvertTrouble("Nothing came out of it") }
        do { try FileManager.default.moveItem(at: draft, to: place) } catch {
            // macOS asks before an app may write into Desktop, Documents or Downloads. If you said no, the work isn't lost.
            let shelf = ShelfStore.inbox, other = DropAction.unique(shelf.appendingPathComponent(place.lastPathComponent))
            guard place.deletingLastPathComponent().path != shelf.path, (try? FileManager.default.moveItem(at: draft, to: other)) != nil else { throw error }
            return other
        }
        return place
    }

    // MARK: One file

    static func one(_ id: String, _ file: URL, _ work: Work) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: file.path) else { throw ConvertTrouble("The file isn't there any more") }
        let kind = FileKind(file), base = file.deletingPathExtension().lastPathComponent
        func make(_ note: String? = nil, _ ending: String, _ write: @escaping (URL) throws -> Void) throws -> [URL] { [try finished(work.place(for: file, name: note.map { "\(base) (\($0))" }, ending: ending), write)] }
        /// A folder beside the file for everything that comes out of it.
        func folder(_ note: String, _ fill: (URL) throws -> Void) throws -> [URL] { try finished(work.place(for: file, name: "\(base) \(note)", ending: "")) { place in try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true); try fill(place) }.asList }
        if id.hasPrefix("squeeze.") { return try squeeze(id, file, kind, work) }

        switch kind {
        case .photo: return try picture(id, file, work, make)
        case .pdf:
            switch id {
            case "docx", "txt", "md": let text = try PDFTools.prose(file, step: work.step); return try make(nil, id) { try DocumentTools.write(text, as: id, name: base, to: $0) }
            case "jpg", "png": return try pages(try PDFTools.open(file), id, work, folder: folder, single: { write in try make(nil, id, write) })
            case "pdf.split":
                guard try PDFTools.open(file).pageCount > 1 else { throw ConvertTrouble("It has only one page") }
                return try folder("pages") { _ = try PDFTools.split(file, into: $0) }
            case "pdf.images": return try folder("pictures") { _ = try PDFTools.pictures(in: file, into: $0) }
            case "turn.right": return try make("turned", "pdf") { try PDFTools.turn(file, by: 90, to: $0) }
            case "turn.left": return try make("turned", "pdf") { try PDFTools.turn(file, by: -90, to: $0) }
            case "turn.half": return try make("turned", "pdf") { try PDFTools.turn(file, by: 180, to: $0) }
            case "pdf.search": return try make("searchable", "pdf") { try PDFTools.searchable(file, to: $0, step: work.step) }
            case "pdf.unlock": return try make("unlocked", "pdf") { try PDFTools.unlock(file, to: $0, password: work.options.password) }
            case "pdf.numbers": return try make("numbered", "pdf") { try PDFTools.number(file, to: $0) }
            case "pdf.stamp":
                let words = work.options.words.trimmingCharacters(in: .whitespacesAndNewlines)
                return try make("watermark", "pdf") { try PDFTools.stamp(file, words: words.isEmpty ? "CONFIDENTIAL" : words, to: $0) }
            case "pdf.translate": return try make(Locale(identifier: "en").localizedString(forLanguageCode: work.options.language) ?? work.options.language, "pdf") { try PDFTranslator.translate(file, to: work.options.language, result: $0, work: work) }
            default: throw ConvertTrouble("PDFs can't become \(id.uppercased())")
            }
        case .document:
            if id == "pdf" { return try make(nil, "pdf") { try DocumentTools.pdf(file, to: $0) } }
            if file.pathExtension.lowercased() == id { return [file] }
            return try make(nil, id) { try DocumentTools.convert(file, to: id, result: $0) }
        case .slides:
            if id == "pdf" { return try make(nil, "pdf") { try DocumentTools.pdf(file, to: $0) } }
            if id == "txt" { return try make(nil, "txt") { try DocumentTools.write(try DocumentTools.prose(file), as: "txt", name: base, to: $0) } }
            let temporary = try DocumentTools.temporaryFolder(), pdf = temporary.appendingPathComponent("slides.pdf")
            defer { try? FileManager.default.removeItem(at: temporary) }
            try DocumentTools.pdf(file, to: pdf)
            return try pages(try PDFTools.open(pdf), id, work, folder: folder, single: { write in try make(nil, id, write) })
        case .data:
            let ending = file.pathExtension.lowercased(), data = ending == "xls" ? DataFile(tables: try DocumentTools.oldSheets(file)) : try DataTable.read(try Data(contentsOf: file), type: ending, name: base)
            if ending == id || (ending == "yml" && id == "yaml") { return [file] }
            if id == "xlsx" { return try make(nil, id) { try Spreadsheet.write(data.tables).write(to: $0) } }
            if id == "pdf" { return try make(nil, id) { try DocumentTools.pdf(data.tables, to: $0) } }
            guard let format = DataTable.Format.allCases.first(where: { $0.fileExtension == id }) else { throw ConvertTrouble("Tables can't become \(id.uppercased())") }
            // A file for every sheet, where a format only holds one table.
            if data.tables.count > 1, [.csv, .tsv].contains(format) {
                return try folder("sheets") { place in for table in data.tables { try DataFile(table: table).text(as: format).write(to: DropAction.unique(place.appendingPathComponent(table.name.replacingOccurrences(of: "/", with: "-")).appendingPathExtension(id)), atomically: true, encoding: .utf8) } }
            }
            return try make(nil, id) { try data.text(as: format).write(to: $0, atomically: true, encoding: .utf8) }
        case .video, .audio: return try film(id, file, kind, work, make)
        case .subtitles:
            guard let words = Subtitles(DataTable.text(try Data(contentsOf: file)), type: file.pathExtension) else { throw ConvertTrouble("There are no subtitles in it") }
            if file.pathExtension.lowercased() == id { return [file] }
            return try write(words, as: id, named: base, make)
        case .archive:
            if id == "unpack" { let place = try ArchiveTools.unpack(file, beside: DropAction.outputFolder(for: file), password: work.options.password, work: work); return [place] }
            if file.lastPathComponent.lowercased().hasSuffix("." + id) { return [file] }
            return [try finished(work.place(for: file, name: ArchiveTools.name(file), ending: id)) { try ArchiveTools.repack(file, as: id, to: $0, password: work.options.password, work: work) }]
        case .font:
            let fonts = try FontFile.read(try Data(contentsOf: file))
            func write(_ font: FontFile) throws -> Data { id == "eot" ? font.eot() : id == "woff" ? font.woff() : id == "woff2" ? try font.woff2() ?? { throw ConvertTrouble("The font can't be written") }() : font.desktop() }
            func ending(_ font: FontFile) -> String { id == "desktop.font" ? font.ending : id }
            if fonts.count == 1 { return file.pathExtension.lowercased() == ending(fonts[0]) ? [file] : try make(nil, ending(fonts[0])) { try write(fonts[0]).write(to: $0) } }
            return try folder("fonts") { place in for (i, font) in fonts.enumerated() { try write(font).write(to: DropAction.unique(place.appendingPathComponent((font.name ?? "Font \(i + 1)").replacingOccurrences(of: "/", with: "-")).appendingPathExtension(ending(font)))) } }
        case .app, .other: throw ConvertTrouble("It can only be packed")
        }
    }

    private typealias Make = (String?, String, @escaping (URL) throws -> Void) throws -> [URL]

    private static func pages(_ pdf: PDFDocument, _ ending: String, _ work: Work, folder: (String, (URL) throws -> Void) throws -> [URL], single: (@escaping (URL) throws -> Void) throws -> [URL]) throws -> [URL] {
        func write(_ index: Int, to place: URL) throws {
            guard let page = pdf.page(at: index), let image = PDFTools.picture(of: page, longSide: work.options.longSide) else { throw ConvertTrouble("Page \(index + 1) can't be drawn") }
            try PictureTools.data(image, as: ending, quality: work.options.quality).write(to: place)
        }
        if pdf.pageCount == 1 { return try single { try write(0, to: $0) } }
        let digits = max(String(pdf.pageCount).count, 2)
        return try folder("pages") { place in
            for i in 0..<pdf.pageCount {
                try work.check()
                try autoreleasepool { try write(i, to: place.appendingPathComponent("Page \(String(format: "%0\(digits)d", i + 1)).\(ending)")) }
                work.step(Double(i + 1) / Double(pdf.pageCount))
            }
        }
    }

    // MARK: Pictures

    private static func picture(_ id: String, _ file: URL, _ work: Work, _ make: Make) throws -> [URL] {
        let ending = file.pathExtension.lowercased(), options = work.options
        /// The ending a changed picture keeps, or JPG and PNG for what can only be read.
        func kept(_ image: CGImage) -> String { let own = ending == "jpeg" ? "jpg" : ending == "heif" ? "heic" : ending; return PictureTools.canWrite(own) && !["ico", "icns", "svg", "gif", "psd"].contains(own) ? own : PictureTools.isSeeThrough(image) ? "png" : "jpg" }
        func changed(_ note: String, _ change: (CGImage) throws -> CGImage) throws -> [URL] {
            let image = try change(try PictureTools.load(file)), own = kept(image)
            return try make(note, own) { try PictureTools.data(image, as: own, quality: 0.95, details: PictureTools.details(of: file)).write(to: $0) }
        }
        switch id {
        case "pdf": return try make(nil, id) { try PDFTools.merge([file], to: $0) }
        case "docx": let text = try PDFTools.prose(ofPicture: file); return try make(nil, id) { try DocumentTools.write(text, as: id, name: file.deletingPathExtension().lastPathComponent, to: $0) }
        case "pdf.search": return try make("searchable", "pdf") { try PDFTools.searchable(file, to: $0, step: work.step) }
        case "mp4":
            guard let frames = PictureTools.frames(of: file, longSide: 1920) else { throw ConvertTrouble("It isn't a moving picture") }
            return try make(nil, id) { try MovieTools.film(of: frames, to: $0, work: work) }
        case "cutout": let image = try Lift.subject(of: try PictureTools.load(file)); return try make("cut out", "png") { try PictureTools.data(image, as: "png", quality: 1).write(to: $0) }
        case "bigger.2", "bigger.4": let times = id == "bigger.2" ? 2 : 4; return try changed("\(times)×") { try Enlarger.enlarge($0, by: times, work: work) }
        case "square": return try changed("square") { PictureTools.square($0, onWhite: ["jpg", "jpeg", "bmp"].contains(ending)) }
        case "grey": return try changed("black and white") { PictureTools.grey($0) }
        case "turn.right", "turn.left", "turn.half": return try changed("turned") { PictureTools.turned($0, id) }
        case "flip.across", "flip.down": return try changed("flipped") { PictureTools.turned($0, id) }
        case "size.half": return try changed("50%") { PictureTools.scaled($0, by: 0.5) }
        case "size.1920", "size.1280":
            let side = Int(id.dropFirst(5))!
            guard let size = PictureTools.size(of: file), max(size.width, size.height) > CGFloat(side) else { throw ConvertTrouble("It's smaller than that already") }
            return try changed("\(side) px") { PictureTools.fitted($0, longSide: side) }
        case "fit.1000", "fit.500", "fit.200", "fit.100":
            let limit = Int(id.dropFirst(4))! * 1000
            guard Converter.size(of: file) > limit else { throw ConvertTrouble("It's smaller than that already") }
            let (data, own) = try PictureTools.fitting(try PictureTools.load(file), from: ending, bytes: limit)
            return try make(limit == 1_000_000 ? "1 MB" : "\(limit / 1000) KB", own) { try data.write(to: $0) }
        case "clean": return try clean(file, make)
        default:
            guard PictureTools.canWrite(id) else { throw ConvertTrouble("This version of macOS can't write \(id.uppercased())") }
            let same = ending == id || (ending == "jpeg" && id == "jpg") || (ending == "tif" && id == "tiff") || (ending == "heif" && id == "heic")
            if same, options.longSide.map({ side in PictureTools.size(of: file).map { max($0.width, $0.height) <= CGFloat(side) } ?? true }) ?? true { return [file] }
            // What moves keeps moving, where the format can.
            if id == "gif" || id == "png", let frames = PictureTools.frames(of: file, longSide: options.longSide) { return try make(nil, id) { try PictureTools.moving(frames, as: id).write(to: $0) } }
            let image = try PictureTools.load(file, longSide: options.longSide)
            return try make(nil, id) { try PictureTools.data(image, as: id, quality: options.quality, details: PictureTools.details(of: file)).write(to: $0) }
        }
    }

    private static func clean(_ file: URL, _ make: Make) throws -> [URL] {
        let ending = file.pathExtension.lowercased(), data = try Data(contentsOf: file)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let type = CGImageSourceGetType(source) else { throw ConvertTrouble("The picture can't be read") }
        let turn = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])?[kCGImagePropertyOrientation] as? Int ?? 1
        // JPG and PNG byte by byte, so the picture stays exactly what it was.
        if let bare = RarePictures.cleaned(jpeg: data, orientation: turn) ?? RarePictures.cleaned(png: data) { return try make("clean", ending) { try bare.write(to: $0) } }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, type, CGImageSourceGetCount(source), nil) else { throw ConvertTrouble("macOS can't clean \(ending.uppercased()) pictures") }
        let image = try PictureTools.load(file)
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ConvertTrouble("macOS can't clean \(ending.uppercased()) pictures") }
        return try make("clean", ending) { try (out as Data).write(to: $0) }
    }

    // MARK: Films and sound

    private static func film(_ id: String, _ file: URL, _ kind: FileKind, _ work: Work, _ make: Make) throws -> [URL] {
        switch id {
        case "mp4", "mov", "webm", "mkv", "avi", "flv": return file.pathExtension.lowercased() == id ? [file] : try make(nil, id) { try MovieTools.film(file, to: id, result: $0, work: work) }
        case "gif": return try make(nil, id) { try MovieTools.gif(file, to: $0, work: work) }
        case "film.mute": return try make("no sound", file.pathExtension.lowercased() == "mov" ? "mov" : "mp4") { try MovieTools.mute(file, to: $0, work: work) }
        case "film.1080", "film.720":
            let tall = id == "film.1080" ? 1080 : 720
            if let facts = MovieTools.facts(file), facts.hasPicture, min(facts.size.width, facts.size.height) <= CGFloat(tall) { throw ConvertTrouble("It's no bigger than that already") }
            return try make("\(tall)p", "mp4") { try MovieTools.resize(file, tall: tall, to: $0, work: work) }
        case "srt", "vtt", "lrc", "ass", "words.txt", "words.md", "words.docx":
            let words = Subtitles(words: try SpeechWriter.words(in: file, work: work)), format = id.replacingOccurrences(of: "words.", with: "")
            guard !words.cues.isEmpty else { throw ConvertTrouble("Nobody seems to speak in it") }
            return try write(words, as: format, named: file.deletingPathExtension().lastPathComponent) { try make(id.hasPrefix("words.") ? "transcript" : nil, $1, $2) }
        case "m4a", "mp3", "wav", "aiff", "flac", "alac", "caf", "aac", "ogg", "opus", "wma":
            let ending = id == "alac" ? "m4a" : id
            if file.pathExtension.lowercased() == id { return [file] }
            return try make(id == "alac" && file.pathExtension.lowercased() == "m4a" ? "lossless" : nil, ending) { try MovieTools.sound(file, to: id, result: $0, work: work) }
        default: throw ConvertTrouble("It can't become \(id.uppercased())")
        }
    }

    private static func write(_ words: Subtitles, as id: String, named name: String, _ make: Make) throws -> [URL] {
        if id == "docx" {
            let text = Prose(blocks: [.heading(1, [.init(text: name)])] + words.paragraphs.map { .paragraph([.init(text: Subtitles.short($0.start) + "  ", style: .bold), .init(text: $0.text)]) })
            return try make(nil, id) { try DocumentTools.write(text, as: id, name: name, to: $0) }
        }
        guard let format = Subtitles.Format(rawValue: id) else { throw ConvertTrouble("Subtitles can't become \(id.uppercased())") }
        return try make(nil, id) { try words.text(as: format, title: name).write(to: $0, atomically: true, encoding: .utf8) }
    }

    // MARK: Smaller

    /// Never bigger than it was: when nothing can be gained, that's said.
    private static func squeeze(_ level: String, _ file: URL, _ kind: FileKind, _ work: Work) throws -> [URL] {
        let before = Converter.size(of: file), base = file.deletingPathExtension().lastPathComponent
        func keep(_ ending: String, _ write: (URL) throws -> Void) throws -> [URL] {
            let made = try finished(work.place(for: file, name: base + " (smaller)", ending: ending), write)
            guard Converter.size(of: made) < before else { try? FileManager.default.removeItem(at: made); throw ConvertTrouble("It's as small as it gets already") }
            return [made]
        }
        switch kind {
        case .photo:
            if let frames = PictureTools.frames(of: file, longSide: ["squeeze.strong": 480, "squeeze.extreme": 320][level], every: level == "squeeze.extreme" ? 2 : 1), file.pathExtension.lowercased() == "gif" { return try keep("gif") { try PictureTools.moving(frames, as: "gif").write(to: $0) } }
            let (data, ending) = try PictureTools.smaller(try PictureTools.load(file), from: file.pathExtension, level: level, details: PictureTools.details(of: file))
            return try keep(ending) { try data.write(to: $0) }
        case .pdf: let data = try PDFTools.squeeze(file, level: level); return try keep("pdf") { try data.write(to: $0) }
        case .document, .slides: let data = try OfficeSqueezer.squeeze(try Data(contentsOf: file), level: level); return try keep(file.pathExtension) { try data.write(to: $0) }
        case .video: return try keep("mp4") { try MovieTools.squeeze(file, level: level, to: $0, work: work) }
        case .audio: return try keep("m4a") { try MovieTools.squeezeSound(file, level: level, to: $0, work: work) }
        default: throw ConvertTrouble("It can't be made smaller")
        }
    }
}

private extension URL { var asList: [URL] { [self] } }

/// Word, PowerPoint, OpenDocument and e-books are archives. The pictures in them get smaller, everything else stays.
enum OfficeSqueezer {
    static func squeeze(_ data: Data, level: String) throws -> Data {
        guard var files = try? MiniZip.read(data) else { throw ConvertTrouble("Only newer Office files (.docx, .pptx) can be made smaller") }
        guard !files.keys.contains(where: { $0.hasPrefix("_xmlsignatures/") }) else { throw ConvertTrouble("It's signed, and any change would break the signature") }
        let (side, quality): (Int, Double) = ["squeeze.light": (2400, 0.8), "squeeze.balanced": (1800, 0.7), "squeeze.strong": (1400, 0.55)][level] ?? (1000, 0.4)
        var renamed: [String: String] = [:]
        for (name, picture) in files where picture.count > 20_000 {
            let ending = (name as NSString).pathExtension.lowercased()
            guard ["jpg", "jpeg", "png"].contains(ending), let source = CGImageSourceCreateWithData(picture as CFData, nil), let image = PictureTools.image(in: source, longSide: side) else { continue }
            // Photos pasted as PNG become JPG. Pictures with see-through parts don't.
            if ending == "png", level != "squeeze.light", !PictureTools.isSeeThrough(image), name.contains("/media/"), let small = try? PictureTools.data(image, as: "jpg", quality: quality), small.count < picture.count * 6 / 10 {
                let new = (name as NSString).deletingPathExtension + "-small.jpg"
                files[name] = nil
                files[new] = small
                renamed[(name as NSString).lastPathComponent] = (new as NSString).lastPathComponent
            } else if let small = try? PictureTools.data(image, as: ending, quality: quality), small.count < picture.count { files[name] = small }
        }
        if !renamed.isEmpty {
            for (name, part) in files where name.hasSuffix(".rels") {
                var text = String(decoding: part, as: UTF8.self)
                for (old, new) in renamed { text = text.replacingOccurrences(of: "/\(old)\"", with: "/\(new)\"") }
                files[name] = Data(text.utf8)
            }
            if let types = files["[Content_Types].xml"], case let text = String(decoding: types, as: UTF8.self), !text.contains("Extension=\"jpg\"") {
                files["[Content_Types].xml"] = Data(text.replacingOccurrences(of: "</Types>", with: "<Default Extension=\"jpg\" ContentType=\"image/jpeg\"/></Types>").utf8)
            }
        }
        // (E-books and OpenDocument want this one first, as it is.)
        let first = ["mimetype", "[Content_Types].xml"]
        return MiniZip.write(files.keys.sorted { (first.firstIndex(of: $0) ?? 9, $0) < (first.firstIndex(of: $1) ?? 9, $1) }.map { MiniZip.Entry(name: $0, data: files[$0]!, isStored: $0 == "mimetype") })
    }
}
