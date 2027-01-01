import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Between the ring and the island: what happens when you let go of a file, and how you hear about it.
extension IslandModel {
    /// Files being dragged right now, as far as they can be told before they're dropped.
    static func dragged() -> (urls: [URL], kind: FileKind?, count: Int) {
        let board = NSPasteboard(name: .drag), urls = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        guard urls.isEmpty else { return (urls, nil, urls.count) }
        // Photos and Mail only promise files. What kind they'll be is written on them.
        let items = board.pasteboardItems ?? [], promised = NSPasteboard.PasteboardType("com.apple.pasteboard.promised-file-content-type")
        let kinds = Set(items.map { item -> FileKind in
            if let words = item.string(forType: promised), let type = UTType(words) { return FileKind(type: type) }
            for name in item.types { if let type = UTType(name.rawValue), type.conforms(to: .image) || type.conforms(to: .pdf) || type.conforms(to: .audiovisualContent) { return FileKind(type: type) } }
            return .other
        })
        return ([], kinds.count == 1 ? kinds.first : .other, max(items.count, 1))
    }

    /// The Convert tab with a ring for these files.
    func pickFormat(for urls: [URL]) {
        guard !urls.isEmpty else { return }
        ring.pick(urls)
        open(tab: .convert)
        // (Opened by a menu, away from the notch: it stays until you've been there.)
        keyboardHold = true
    }

    func chooseFiles() {
        pickFormat(for: filesFromDialog("Continue", "Pick files to convert"))
    }

    /// Copied files, or a copied picture, which is saved in Downloads first.
    func pasteFiles() {
        let board = NSPasteboard.general
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { return pickFormat(for: urls) }
        guard let image = NSImage(pasteboard: board)?.cgImage(forProposedRect: nil, context: nil, hints: nil), let data = try? PictureTools.data(image, as: "png", quality: 1) else {
            return showPeek(.info(symbol: "doc.on.clipboard", text: "No picture or file is copied"), for: 2)
        }
        let form = DateFormatter()
        form.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? ShelfStore.inbox, file = DropAction.unique(folder.appendingPathComponent("Clipboard \(form.string(from: Date())).png"))
        do { try data.write(to: file) } catch { return showPeek(.info(symbol: "exclamationmark.triangle.fill", text: "The picture can’t be saved"), for: 2.5) }
        pickFormat(for: [file])
    }

    // MARK: Doing it

    /// `size`: picked with ⌥ just before ("size.1920").
    func convert(_ recipe: Recipe, _ files: [URL], size: String? = nil) {
        guard let first = files.first else { return }
        ring.letGo()
        switch recipe.id {
        case "edit": return PhotoEditor.open(first)
        case "pdf.arrange": return PageArranger.open(first)
        case "summary": return summarise(first)
        case "uninstall": return uninstall(first)
        default: break
        }
        var options = Work.Options(quality: prefs.convertQuality, longSide: prefs.convertLongSide > 0 ? prefs.convertLongSide : nil)
        if let size, let side = Int(size.dropFirst(5)) { options.longSide = side }
        if size == "size.half", let whole = PictureTools.size(of: first) { options.longSide = Int(max(whole.width, whole.height) / 2) }
        if recipe.id == "pdf.stamp" {
            guard let words = Ask.words("Watermark", "These words go across every page.", start: prefs.watermark) else { return }
            prefs.watermark = words
            options.words = words
        }
        options.language = prefs.translateTarget
        let isNew = recipe.id == "zip.lock"
        options.password = { again in MainLoop.ask { Ask.password(isNew: isNew, for: first.lastPathComponent, again: again) } }
        Converter.shared.make(recipe, of: files, options: options)
    }

    /// The Apps page, with this app and everything that belongs to it. Nothing goes before you've seen it and said so.
    func uninstall(_ app: URL) {
        if let objection = apps.remover.start(app) { return showPeek(.info(symbol: "hand.raised.fill", text: objection), for: 2.8) }
        open(tab: .apps)
        keyboardHold = true
    }

    func wireConverter() {
        Recipe.isAvailable = { recipe in
            switch recipe.id {
            case "avif": return PictureTools.canWrite("avif")
            case "summary": return Intelligence.isReady
            case "pdf.translate": return PDFTranslator.isAvailable
            default: return true
            }
        }
        Converter.shared.onDone = { [weak self] in self?.converted($0) }
        // The notch only has to know when it begins and ends; the rest is up to the little ring that shows it.
        Converter.shared.$progress.map { $0 == nil }.removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in withAnimation(islandSpring) { self?.objectWillChange.send() } }.store(in: &cancellables)
        ring.$isPicking.removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in withAnimation(islandSpring) { self?.objectWillChange.send() } }.store(in: &cancellables)
        pasteQueue.$items.map(\.isEmpty).removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in withAnimation(islandSpring) { self?.objectWillChange.send() } }.store(in: &cancellables)
        Intelligence.check()
    }

    private func converted(_ outcome: Converter.Outcome) {
        switch outcome {
        case .made(let record, let troubles):
            let isOnShelf = record.urls.contains { $0.path.hasPrefix(ShelfStore.inbox.path) }
            if prefs.convertToShelf || isOnShelf { shelf.add(record.urls) }
            // (Short enough to stand beside the two buttons.)
            let size = record.sizes?.components(separatedBy: " → ").last ?? ""
            var detail = record.sizes ?? ""
            if let saved = record.saved, saved >= 5 { detail = "\(size), \(saved)% smaller" }
            if isOnShelf { detail = size.isEmpty ? "On the shelf" : "On the shelf, \(size)" }
            if let trouble = troubles.first { detail = troubles.count == 1 ? trouble : "\(troubles.count) didn’t work: \(trouble)" }
            let tint = FileKind.of(record.urls).tint
            notify(Notice(id: "convert", symbol: Recipe.named(record.recipe)?.symbol ?? "checkmark", color: tint, title: record.urls.count == 1 ? record.urls[0].lastPathComponent : record.title,
                          detail: detail, choices: [.init(title: "Undo"), .init(title: "Show", isMain: true)], files: record.urls), for: 8) { index in
                if index == 0 { Converter.shared.undo(record) } else { NSWorkspace.shared.activateFileViewerSelecting(record.urls) }
            }
        case .said(let symbol, let words): showPeek(.info(symbol: symbol, text: words), for: 2.6)
        case .failed(let words, let details):
            notify(Notice(id: "convert", symbol: "exclamationmark.triangle.fill", color: .orange, title: "That didn’t work", detail: details.count > 1 ? details.prefix(2).joined(separator: "\n") : words), for: 7)
        case .cancelled: showPeek(.info(symbol: "xmark.circle.fill", text: "Cancelled"), for: 1.6)
        }
    }

    // MARK: Summary

    /// What a document or recording says, in a few lines. Kept beside the original when you want it.
    private func summarise(_ file: URL) {
        notify(Notice(id: "summary", symbol: "sparkles", color: .purple, title: "Reading…", detail: file.lastPathComponent), for: 600)
        let work = Work()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let text = Result { () throws -> String in
                switch FileKind(file) {
                case .pdf: return try PDFTools.prose(file, step: { _ in }).text()
                case .audio, .video: return try SpeechWriter.words(in: file, work: work).map(\.text).joined(separator: " ")
                default: return try DocumentTools.prose(file).text()
                }
            }
            Task { @MainActor in
                guard let self else { return }
                do {
                    let summary = try await Summary.write(try text.get())
                    self.retract("summary")
                    SummaryWindow.show(summary, of: file)
                } catch {
                    self.notify(Notice(id: "summary", symbol: "exclamationmark.triangle.fill", color: .orange, title: "No summary", detail: (error as? LocalizedError)?.errorDescription ?? "It couldn’t be read"), for: 6)
                }
            }
        }
    }
}

/// Small questions that need the keyboard.
enum Ask {
    static func words(_ title: String, _ text: String, start: String) -> String? {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = start
        guard run(title, text, field, button: "Continue") else { return nil }
        let words = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : words
    }

    static func password(isNew: Bool, for name: String, again isAgain: Bool = false) -> String? {
        let first = NSSecureTextField(frame: NSRect(x: 0, y: isNew ? 32 : 0, width: 260, height: 24)), again = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        first.placeholderString = "Password"
        again.placeholderString = "Once more"
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: isNew ? 56 : 24))
        box.addSubview(first)
        if isNew { box.addSubview(again); first.nextKeyView = again }
        var text = isNew ? "Nobody can open the archive without it, not even you. NotchIsland doesn’t keep it." : isAgain ? "That wasn’t it. Try again." : "“\(name)” is locked."
        while true {
            guard run(isNew ? "Choose a password" : "Password", text, box, first: first, button: isNew ? "Lock" : "Unlock") else { return nil }
            if first.stringValue.isEmpty { continue }
            if isNew, first.stringValue != again.stringValue { text = "The two weren’t the same. Try again."; again.stringValue = ""; continue }
            return first.stringValue
        }
    }

    /// Something you were waiting for didn't work, and why.
    static func sorry(_ title: String, _ error: Error) {
        MainLoop.perform {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            Front.giveBack()
        }
    }

    private static func run(_ title: String, _ text: String, _ view: NSView, first: NSView? = nil, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.accessoryView = view
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        defer { Front.giveBack() }
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = first ?? view
        return alert.runModal() == .alertFirstButtonReturn
    }
}
