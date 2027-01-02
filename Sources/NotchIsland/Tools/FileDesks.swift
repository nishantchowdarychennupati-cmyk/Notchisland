import AppKit
import CryptoKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Many names at once

enum RenameDesk {
    static func show(_ files: [URL] = []) {
        let chosen = files.isEmpty ? ask("Rename", folders: false) : files
        guard !chosen.isEmpty else { return }
        ToolWindow.close("rename")
        ToolWindow.show("rename", "Rename \(chosen.count == 1 ? "a File" : "\(chosen.count) Files")", NSSize(width: 720, height: 520)) { RenameView(files: chosen) }
    }
    static func ask(_ button: String, folders: Bool, many: Bool = true) -> [URL] {
        if Toolbox.shared.model?.isPinned == false { Toolbox.shared.model?.close() }
        let panel = NSOpenPanel()
        (panel.allowsMultipleSelection, panel.canChooseDirectories, panel.canChooseFiles, panel.prompt) = (many, folders, !folders, button)
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.urls : []
    }
}

private struct RenameView: View {
    @State var files: [URL]
    @State private var rules = RenameRules()
    @State private var dates: [URL: Date] = [:]
    /// What they were called before, to take it back.
    @State private var undo: [(from: URL, to: URL)] = []
    @State private var problem: String?

    private var names: [String] { rules.names(for: files.map { .init(url: $0, date: dates[$0] ?? Date()) }) }

    var body: some View {
        let names = names, troubles = RenameRules.troubles(files, names) { FileManager.default.fileExists(atPath: $0.path) }, changed = zip(files, names).filter { $0.lastPathComponent != $1 }.count
        VStack(spacing: 0) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Name")
                    HStack {
                        TextField("{name}", text: $rules.pattern)
                        Menu("Insert") { ForEach([("Old Name", "{name}"), ("Number 1", "{n}"), ("Number 01", "{nn}"), ("Number 001", "{nnn}"), ("Date", "{date}"), ("Time", "{time}"), ("Folder", "{folder}")], id: \.0) { item in Button(item.0) { rules.pattern += item.1 } } }.fixedSize()
                        Stepper("From \(rules.start)", value: $rules.start, in: 0...99_999).fixedSize()
                    }
                }
                GridRow {
                    Text("Replace")
                    HStack { TextField("Find", text: $rules.find); Image(systemName: "arrow.right").foregroundStyle(.secondary); TextField("With", text: $rules.replace); Toggle("Regex", isOn: $rules.usesRegex) }
                }
                GridRow { Text("Letters"); Picker("", selection: $rules.letters) { ForEach(RenameRules.Letters.allCases) { Text($0.title).tag($0) } }.labelsHidden().pickerStyle(.segmented).fixedSize() }
            }
            .textFieldStyle(.roundedBorder)
            .padding(18)
            Divider()
            List(Array(files.enumerated()), id: \.element) { i, file in
                HStack(spacing: 10) {
                    Text(file.lastPathComponent).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                    Text(names[i]).fontWeight(.medium).lineLimit(1).truncationMode(.middle).foregroundStyle(troubles[i] == .none ? Color.primary : .red).frame(maxWidth: .infinity, alignment: .leading)
                        .help(troubles[i] == .twice ? "Two files would get this name" : troubles[i] == .taken ? "There’s already a file with this name" : names[i])
                }
            }
            Divider()
            HStack {
                if let problem { Text(problem).foregroundStyle(.orange) } else if troubles.contains(where: { $0 != .none }) { Text("Names in red are already taken").foregroundStyle(.red) } else { Text("The ending of a file stays as it is").foregroundStyle(.secondary) }
                Spacer()
                if !undo.isEmpty { Button("Undo") { let back = undo; undo = []; move(back.map { ($0.to, $0.from) }, remembers: false) } }
                Button(changed == 0 ? "Rename" : "Rename \(changed)") { move(Array(zip(files, zip(files, names).map { $0.deletingLastPathComponent().appendingPathComponent($1) })), remembers: true) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(changed == 0 || troubles.contains { $0 != .none })
            }
            .controlSize(.large)
            .padding(14)
        }
        .onAppear { for file in files { dates[file] = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate } }
    }

    /// By way of a name nobody has, so that two files can swap theirs.
    private func move(_ pairs: [(URL, URL)], remembers: Bool) {
        let manager = FileManager.default, work = pairs.filter { $0.0 != $0.1 }
        var waiting: [(old: URL, middle: URL, new: URL)] = [], done: [(from: URL, to: URL)] = []
        problem = nil
        do {
            for (old, new) in work {
                let middle = old.deletingLastPathComponent().appendingPathComponent(".notchisland-\(UUID().uuidString)")
                try manager.moveItem(at: old, to: middle)
                waiting.append((old, middle, new))
            }
            for item in waiting { try manager.moveItem(at: item.middle, to: item.new); done.append((item.old, item.new)) }
        } catch {
            // Everything as it was.
            for item in done.reversed() { try? manager.moveItem(at: item.to, to: item.from) }
            let back = Set(done.map(\.from))
            for item in waiting { if back.contains(item.old) { continue }; try? manager.moveItem(at: item.middle, to: item.old) }
            return problem = "Nothing was renamed: \(error.localizedDescription)"
        }
        let map = Dictionary(done.map { ($0.from, $0.to) }) { $1 }
        for (old, new) in map { dates[new] = dates[old] }
        files = files.map { map[$0] ?? $0 }
        if remembers { undo = done; rules = RenameRules() }
    }
}

// MARK: - What takes up the room

final class SpaceScan: ObservableObject {
    struct File: Identifiable, Equatable { let url: URL; let size: Int; let date: Date; var id: URL { url } }
    @Published private(set) var twins: [[File]] = []
    @Published private(set) var big: [File] = []
    @Published private(set) var isBusy = false
    @Published private(set) var seen = 0
    @Published private(set) var folder: URL?
    private let stop = Locked(0)

    static func show(_ folder: URL? = nil) {
        guard let folder = folder ?? RenameDesk.ask("Look Through", folders: true, many: false).first else { return }
        let scan = SpaceScan()
        ToolWindow.close("space")
        ToolWindow.show("space", "Duplicates & Large Files", NSSize(width: 720, height: 560), onEnd: { scan.stop.with { $0 += 1 } }) { SpaceView(scan: scan) }
        scan.start(folder)
    }

    func start(_ folder: URL) {
        let mine = stop.with { $0 += 1; return $0 }
        (self.folder, twins, big, isBusy, seen) = (folder, [], [], true, 0)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .fileResourceIdentifierKey, .ubiquitousItemDownloadingStatusKey]
            var all: [File] = [], ids = Set<AnyHashable>(), told = Date()
            let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while let url = walk?.nextObject() as? URL {
                guard self.stop.with({ $0 }) == mine else { return }
                guard let about = try? url.resourceValues(forKeys: Set(keys)), about.isRegularFile == true, let size = about.fileSize, size > 0 else { continue }
                // Only in iCloud: reading it would download it. And two names for one and the same file aren't two files.
                if let status = about.ubiquitousItemDownloadingStatus, status == .notDownloaded { continue }
                if let id = about.fileResourceIdentifier as? NSObject, !ids.insert(AnyHashable(id)).inserted { continue }
                all.append(File(url: url, size: size, date: about.contentModificationDate ?? .distantPast))
                if told.timeIntervalSinceNow < -0.3 { told = Date(); let n = all.count; DispatchQueue.main.async { self.seen = n } }
            }
            let big = Array(all.sorted { $0.size > $1.size }.prefix(60))
            DispatchQueue.main.async { (self.seen, self.big) = (all.count, big) }
            // Same size, then the same beginning, and only then the same from end to end.
            var twins: [[File]] = []
            for group in Dictionary(grouping: all.filter { $0.size > 4096 }, by: \.size).values.filter({ $0.count > 1 }).sorted(by: { $0[0].size > $1[0].size }) {
                for start in Dictionary(grouping: group, by: { Checksum.start($0.url) }).values where start.count > 1 {
                    guard self.stop.with({ $0 }) == mine else { return }
                    for same in Dictionary(grouping: start, by: { Checksum.make($0.url, SHA256.self) ?? UUID().uuidString }).values where same.count > 1 { twins.append(same.sorted { $0.date < $1.date }) }
                }
                if twins.count > 400 { break }
            }
            twins.sort { $0[0].size * ($0.count - 1) > $1[0].size * ($1.count - 1) }
            DispatchQueue.main.async { guard self.stop.with({ $0 }) == mine else { return }; (self.twins, self.isBusy) = (twins, false) }
        }
    }

    func trash(_ files: [URL]) {
        NSWorkspace.shared.recycle(files) { [weak self] moved, error in
            DispatchQueue.main.async {
                guard let self else { return }
                let gone = Set(moved.keys)
                self.twins = self.twins.map { $0.filter { !gone.contains($0.url) } }.filter { $0.count > 1 }
                self.big.removeAll { gone.contains($0.url) }
                if let error, gone.isEmpty { Ask.sorry("They couldn’t be put into the Trash", error) }
            }
        }
    }
}

private struct SpaceView: View {
    @ObservedObject var scan: SpaceScan
    @State private var chosen = Set<URL>()
    @State private var showsBig = false
    private func size(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
    private var wasted: Int { scan.twins.reduce(0) { $0 + $1[0].size * ($1.count - 1) } }

    private func row(_ file: SpaceScan.File) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { chosen.contains(file.url) }, set: { if $0 { chosen.insert(file.url) } else { chosen.remove(file.url) } })).labelsHidden()
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path)).resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text(file.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            Spacer()
            Text(size(file.size)).monospacedDigit().foregroundStyle(.secondary)
            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: { Image(systemName: "magnifyingglass") }.buttonStyle(.borderless).help("Show in Finder")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $showsBig) { Text("Duplicates").tag(false); Text("Largest").tag(true) }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                if scan.isBusy { ProgressView().controlSize(.small) }
                Text(scan.isBusy ? "\(scan.seen) files looked at…" : scan.twins.isEmpty ? "No duplicates in \(scan.seen) files" : "\(size(wasted)) could be freed").foregroundStyle(.secondary)
            }
            .padding(14)
            Divider()
            List {
                if showsBig { ForEach(scan.big) { row($0) } } else {
                    ForEach(scan.twins, id: \.first!.url) { group in Section("\(group.count) × \(size(group[0].size))") { ForEach(group) { row($0) } } }
                }
            }
            Divider()
            HStack {
                Button("Another Folder…") { if let folder = RenameDesk.ask("Look Through", folders: true, many: false).first { chosen = []; scan.start(folder) } }
                Button("Select the Newer Copies") { chosen = Set(scan.twins.flatMap { $0.dropFirst().map(\.url) }) }.disabled(scan.twins.isEmpty || showsBig)
                Spacer()
                // At least one of each has to stay.
                let all = scan.twins.contains { group in group.allSatisfy { chosen.contains($0.url) } }
                if all, !showsBig { Text("Every copy of a file is selected").foregroundStyle(.orange) }
                Button("Move \(chosen.count) to Trash") { scan.trash(Array(chosen)); chosen = [] }.buttonStyle(.borderedProminent).disabled(chosen.isEmpty || (all && !showsBig))
            }
            .controlSize(.large)
            .padding(14)
        }
    }
}

// MARK: - Checksums

enum Checksum {
    static func make<Kind: HashFunction>(_ file: URL, _ kind: Kind.Type) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        var hash = Kind()
        while true {
            // (At the end of a file there's nothing instead of an empty piece, which isn't a mistake.)
            let more: Bool? = autoreleasepool {
                do { guard let data = try handle.read(upToCount: 4 << 20), !data.isEmpty else { return false }; hash.update(data: data); return true } catch { return nil }
            }
            guard let more else { return nil }
            if !more { break }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    static func start(_ file: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: file), let data = try? handle.read(upToCount: 16_384) else { return UUID().uuidString }
        try? handle.close()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The file's SHA-256. If there's a checksum on the clipboard, says whether it's this file's.
    static func check(_ file: URL) {
        let copied = (NSPasteboard.general.string(forType: .string) ?? "").lowercased().components(separatedBy: .whitespacesAndNewlines).first { [32, 40, 64, 128].contains($0.count) && $0.allSatisfy(\.isHexDigit) }
        Toolbox.shared.say("number", "Reading \(file.lastPathComponent)…", for: 60)
        DispatchQueue.global(qos: .userInitiated).async {
            let sum: String?
            switch copied?.count {
            case 32: sum = make(file, Insecure.MD5.self)
            case 40: sum = make(file, Insecure.SHA1.self)
            case 128: sum = make(file, SHA512.self)
            default: sum = make(file, SHA256.self)
            }
            guard let sum else { return Toolbox.shared.say("exclamationmark.triangle.fill", "That file can’t be read") }
            if let copied {
                let fits = copied == sum
                Toolbox.shared.card("checksum", fits ? "checkmark.seal.fill" : "xmark.seal.fill", fits ? .green : .red, fits ? "It’s the real one" : "Not the same", fits ? "The checksum on your clipboard is this file’s" : "The checksum on your clipboard isn’t this file’s", for: 12)
            } else {
                Toolbox.shared.card("checksum", "number", .teal, "SHA-256", String(sum.prefix(20)) + "…", ["Copy", "Copy MD5"], for: 20) { pressed in
                    if pressed == 0 { ToolWindow.copy(sum) }
                    if pressed == 1 { DispatchQueue.global().async { let md5 = make(file, Insecure.MD5.self) ?? ""; DispatchQueue.main.async { ToolWindow.copy(md5) } } }
                }
            }
        }
    }
}

// MARK: - Locked disk images, and files without traces

enum SafeFiles {
    /// An encrypted disk image (AES-256) with copies of the files in it.
    static func lock(_ files: [URL]) {
        guard let first = files.first, let password = Ask.password(isNew: true, for: first.lastPathComponent) else { return }
        let name = files.count == 1 ? first.deletingPathExtension().lastPathComponent : "Locked Files", place = Work().place(for: first, name: name, ending: "dmg")
        Toolbox.shared.say("lock.fill", "Locking…", for: 120)
        DispatchQueue.global(qos: .userInitiated).async {
            let box = FileManager.default.temporaryDirectory.appendingPathComponent("NotchIsland-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: box) }
            do {
                try FileManager.default.createDirectory(at: box, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                for file in files { try FileManager.default.copyItem(at: file, to: box.appendingPathComponent(file.lastPathComponent)) }
                // (The password goes in by itself, where no other program can see it.)
                let made = Toolbox.run("/usr/bin/hdiutil", ["create", "-srcfolder", box.path, "-volname", name, "-encryption", "AES-256", "-stdinpass", "-format", "UDZO", "-ov", place.path], input: password + "\0")
                guard made.ok else { throw ConvertTrouble(made.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
                Toolbox.shared.card("locked", "lock.fill", .green, "Locked", "\(place.lastPathComponent): the originals are still there", ["Show in Finder"], files: [place], for: 12) { if $0 == 0 { NSWorkspace.shared.activateFileViewerSelecting([place]) } }
            } catch { Toolbox.shared.model?.retract("locked"); Ask.sorry("The disk image couldn’t be made", error) }
        }
    }

    /// Copies of pictures without where, when and with what they were taken. Other files keep what's in them.
    static func clean(_ files: [URL]) {
        Toolbox.shared.say("sparkles", "Cleaning…", for: 60)
        DispatchQueue.global(qos: .userInitiated).async {
            var made: [URL] = [], left = 0
            for file in files {
                guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let type = CGImageSourceGetType(source), CGImageSourceGetCount(source) > 0 else { left += 1; continue }
                let place = Work().place(for: file, name: file.deletingPathExtension().lastPathComponent + " (clean)", ending: file.pathExtension)
                guard let to = CGImageDestinationCreateWithURL(place as CFURL, type, CGImageSourceGetCount(source), nil) else { left += 1; continue }
                let old = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
                var new: [CFString: Any] = [kCGImagePropertyGPSDictionary: kCFNull!, kCGImagePropertyExifDictionary: kCFNull!, kCGImagePropertyExifAuxDictionary: kCFNull!, kCGImagePropertyIPTCDictionary: kCFNull!, kCGImagePropertyTIFFDictionary: kCFNull!,
                                            kCGImagePropertyMakerAppleDictionary: kCFNull!, kCGImagePropertyPNGDictionary: kCFNull!, kCGImageDestinationLossyCompressionQuality: 0.95]
                // (Which way up it is isn't a secret, and without it photos would lie on their side.)
                if let way = old[kCGImagePropertyOrientation] { new[kCGImagePropertyOrientation] = way }
                for i in 0..<CGImageSourceGetCount(source) { CGImageDestinationAddImageFromSource(to, source, i, new as CFDictionary) }
                if CGImageDestinationFinalize(to) { made.append(place) } else { left += 1 }
            }
            guard !made.isEmpty else { return Toolbox.shared.say("photo", "Only pictures can be cleaned", for: 3) }
            Toolbox.shared.card("cleaned", "sparkles", .green, made.count == 1 ? "Cleaned" : "\(made.count) pictures cleaned", "No place, time or camera in \(made.count == 1 ? "it" : "them") any more" + (left > 0 ? " · \(left) skipped" : ""), ["Show in Finder"], files: made, for: 12) { if $0 == 0 { NSWorkspace.shared.activateFileViewerSelecting(made) } }
        }
    }
}

// MARK: - A link to a file

/// Puts a file where others can fetch it, and the link on your clipboard.
enum ShareLinks {
    private static let secretName = "cloud-secret"
    static var secret: String {
        get { Secrets.read(secretName).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
        set { Secrets.write(secretName, newValue.isEmpty ? nil : Data(newValue.utf8)) }
    }
    static func hmac(_ key: [UInt8], _ text: [UInt8]) -> [UInt8] { Array(HMAC<SHA256>.authenticationCode(for: text, using: SymmetricKey(data: key))) }

    static func make(_ files: [URL]) {
        let s = Toolbox.shared.s
        guard let first = files.first else { return }
        guard s.usesCloud, s.cloud.isReady, !secret.isEmpty else { return askTemporary(files) }
        pack(files) { file in
            let object = String(UUID().uuidString.prefix(8)).lowercased() + "/" + file.lastPathComponent, secret = secret
            let hash: ([UInt8]) -> [UInt8] = { Array(SHA256.hash(data: $0)) }
            guard let to = s.cloud.signed("PUT", object, secret: secret, seconds: 3600, at: Date(), hash: hash, sign: hmac) else { return fail("The address of your storage isn’t right") }
            var request = URLRequest(url: to)
            request.httpMethod = "PUT"
            send(request, file, name: first.lastPathComponent) { _ in s.cloud.publicLink(object) ?? s.cloud.signed("GET", object, secret: secret, seconds: min(max(s.cloud.days, 1), 7) * 86_400, at: Date(), hash: hash, sign: hmac) }
        }
    }

    /// Without storage of your own there's a public service that deletes files again. That has to be your decision, every time.
    private static func askTemporary(_ files: [URL]) {
        let alert = NSAlert()
        alert.messageText = "Upload to a public service?"
        alert.informativeText = "The file goes to litterbox.catbox.moe, a free service that deletes it by itself. Until then anyone with the link can open it, so nothing private, please. For your own files, set up your own storage in Settings → Tools."
        for hours in ["1 Hour", "24 Hours", "3 Days", "Cancel"] { alert.addButton(withTitle: hours) }
        NSApp.activate(ignoringOtherApps: true)
        let answer = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        guard (0...2).contains(answer) else { return }
        pack(files) { file in
            let edge = "NotchIsland-\(UUID().uuidString)", body = FileManager.default.temporaryDirectory.appendingPathComponent(edge)
            func line(_ name: String, _ value: String) -> String { "--\(edge)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n" }
            let clean = file.lastPathComponent.replacingOccurrences(of: "\"", with: "'")
            let head = line("reqtype", "fileupload") + line("time", ["1h", "24h", "72h"][answer]) + "--\(edge)\r\nContent-Disposition: form-data; name=\"fileToUpload\"; filename=\"\(clean)\"\r\nContent-Type: application/octet-stream\r\n\r\n"
            FileManager.default.createFile(atPath: body.path, contents: Data(head.utf8))
            guard let out = try? FileHandle(forWritingTo: body), let from = try? FileHandle(forReadingFrom: file) else { return fail("The file can’t be read") }
            _ = try? out.seekToEnd()
            while let part = try? from.read(upToCount: 4 << 20), !part.isEmpty { try? out.write(contentsOf: part) }
            try? out.write(contentsOf: Data("\r\n--\(edge)--\r\n".utf8))
            try? out.close()
            var request = URLRequest(url: URL(string: "https://litterbox.catbox.moe/resources/internals/api.php")!)
            request.httpMethod = "POST"
            request.setValue("multipart/form-data; boundary=\(edge)", forHTTPHeaderField: "Content-Type")
            send(request, body, name: file.lastPathComponent, removes: true) { data in
                let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                return text.hasPrefix("https://") ? URL(string: text) : nil
            }
        }
    }

    /// Several files, or a folder, go as one archive.
    private static func pack(_ files: [URL], then: @escaping (URL) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            if files.count == 1, (try? files[0].resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true { return then(files[0]) }
            let box = FileManager.default.temporaryDirectory.appendingPathComponent("NotchIsland-\(UUID().uuidString)", isDirectory: true), name = files.count == 1 ? files[0].lastPathComponent : "Files", inside = box.appendingPathComponent(name, isDirectory: true), zip = box.appendingPathComponent(name + ".zip")
            do {
                if files.count > 1 { try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true); for file in files { try FileManager.default.copyItem(at: file, to: inside.appendingPathComponent(file.lastPathComponent)) } } else { try FileManager.default.createDirectory(at: box, withIntermediateDirectories: true) }
                let made = Toolbox.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", "--sequesterRsrc", (files.count > 1 ? inside : files[0]).path, zip.path])
                guard made.ok else { throw ConvertTrouble(made.text) }
                then(zip)
            } catch { fail(error.localizedDescription) }
        }
    }

    private static func fail(_ why: String) { Toolbox.shared.card("share", "exclamationmark.triangle.fill", .orange, "No link", why, for: 8) }

    private static func send(_ request: URLRequest, _ file: URL, name: String, removes: Bool = false, _ link: @escaping (Data) -> URL?) {
        Toolbox.shared.card("share", "arrow.up.circle.fill", .blue, "Uploading \(name)…", "", ["Stop"], for: 3600) { if $0 == 0 { current?.cancel() } }
        current = URLSession.shared.uploadTask(with: request, fromFile: file) { data, answer, error in
            if removes { try? FileManager.default.removeItem(at: file) }
            let code = (answer as? HTTPURLResponse)?.statusCode ?? 0
            if let error { return (error as? URLError)?.code == .cancelled ? DispatchQueue.main.async { Toolbox.shared.model?.retract("share") } : fail(error.localizedDescription) }
            guard (200..<300).contains(code), let url = link(data ?? Data()) else { return fail(code == 403 ? "Your storage refused it: check the keys in Settings → Tools" : "The server said no (\(code))") }
            DispatchQueue.main.async {
                ToolWindow.copy(url.absoluteString)
                Toolbox.shared.card("share", "link.circle.fill", .green, "Link copied", url.host ?? "", ["Open"], for: 10) { if $0 == 0 { Front.open(url) } }
            }
        }
        current?.resume()
    }
    private static var current: URLSessionTask?
}

// MARK: - Files from a link

enum LinkGrabber {
    /// Where yt-dlp may be. NotchIsland doesn't bring it along: it's for those who have installed it themselves.
    static var helper: String? { ["/opt/homebrew/bin/yt-dlp", "/usr/local/bin/yt-dlp", NSHomeDirectory() + "/.local/bin/yt-dlp"].first { FileManager.default.isExecutableFile(atPath: $0) } }

    static func begin() {
        let copied = (NSPasteboard.general.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let typed = Ask.words("Save from a link", helper == nil ? "A link to a film, sound, picture or file. Links to pages that only show a film need yt-dlp, a free program you install yourself." : "A link to a film, sound or file. Only save what you’re allowed to.", start: copied.hasPrefix("http") ? copied : ""),
              let url = URL(string: typed), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        grab(url)
    }

    static func grab(_ url: URL, soundOnly: Bool = false) {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        Toolbox.shared.card("grab", "arrow.down.circle.fill", .blue, "Saving…", url.host ?? "", ["Stop"], for: 7200) { if $0 == 0 { task?.cancel(); process?.terminate() } }
        task = URLSession.shared.downloadTask(with: url) { file, answer, error in
            if let error { return end((error as? URLError)?.code == .cancelled ? nil : error.localizedDescription) }
            guard let file, let answer, (answer as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true else { return end("The server said no") }
            // A page: there's a film on it, perhaps.
            if answer.mimeType == "text/html" { return helper == nil ? end("That’s a page, not a file. With yt-dlp installed NotchIsland can look for the film on it") : ask(url, folder, soundOnly) }
            var name = (answer.suggestedFilename ?? url.lastPathComponent).replacingOccurrences(of: "/", with: "-")
            if name.hasPrefix(".") || name.isEmpty { name = "Download" }
            let base = (name as NSString).deletingPathExtension, ending = (name as NSString).pathExtension, place = Work().place(for: folder.appendingPathComponent(name), name: base, ending: ending)
            do { try FileManager.default.moveItem(at: file, to: place); got(place) } catch { end(error.localizedDescription) }
        }
        task?.resume()
    }

    private static func ask(_ url: URL, _ folder: URL, _ soundOnly: Bool) {
        let run = Process(), out = Pipe()
        run.executableURL = URL(fileURLWithPath: helper!)
        // (Whatever follows "--" is a link, never an option.)
        run.arguments = ["--no-playlist", "--no-progress", "--restrict-filenames", "--print", "after_move:filepath", "-P", folder.path] + (soundOnly ? ["-x", "--audio-format", "m4a"] : ["-f", "bv*[ext=mp4]+ba[ext=m4a]/b[ext=mp4]/b"]) + ["--", url.absoluteString]
        run.environment = ["PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin", "HOME": NSHomeDirectory()]
        run.standardOutput = out
        run.standardError = FileHandle.nullDevice
        do { try run.run() } catch { return end(error.localizedDescription) }
        process = run
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        run.waitUntilExit()
        process = nil
        guard run.terminationReason == .exit else { return end(nil) }
        guard run.terminationStatus == 0, let path = text.split(separator: "\n").last.map(String.init), FileManager.default.fileExists(atPath: path) else { return end("No film was found on that page") }
        got(URL(fileURLWithPath: path))
    }

    private static func got(_ file: URL) {
        DispatchQueue.main.async { Toolbox.shared.model?.shelf.add([file]) }
        Toolbox.shared.card("grab", "checkmark.circle.fill", .green, "Saved", file.lastPathComponent, ["Show in Finder"], files: [file], for: 10) { if $0 == 0 { NSWorkspace.shared.activateFileViewerSelecting([file]) } }
    }
    private static func end(_ why: String?) {
        guard let why else { return DispatchQueue.main.async { Toolbox.shared.model?.retract("grab") } }
        Toolbox.shared.card("grab", "exclamationmark.triangle.fill", .orange, "Not saved", why, for: 8)
    }
    private static var task: URLSessionTask?
    private static var process: Process?
}
