import AppKit
import Security

/// Puts an app where apps belong, as you would by hand: drag it to Applications, replace the old one, eject the disk
/// image, throw that away. One click does all of it.
enum Installer {
    struct Offer {
        let app: URL
        let name: String
        let bundleID: String
        let version: InstallRules.Version
        /// The disk image it's on, and the file that one is in.
        var volume: URL?
        var image: URL?
        /// The one that's there already.
        var old: URL?
        var oldVersion: InstallRules.Version?

        var verdict: InstallRules.Verdict { InstallRules.verdict(version, over: oldVersion) }
        /// The one you're looking at.
        var isOwn: Bool { bundleID == Bundle.main.bundleIdentifier }
    }

    /// How far it's got, for the ring round the app's icon.
    final class Progress: ObservableObject, Equatable {
        @Published var part = 0.0
        static func == (a: Progress, b: Progress) -> Bool { a === b }

        /// From any queue. (A hundred times is enough.)
        func tell(_ new: Double) { DispatchQueue.main.async { if abs(new - self.part) > 0.01 || new == 1 { self.part = new } } }
    }

    enum Trouble: LocalizedError {
        case noRoom, notAllowed, noFinder, oldStays, stillOpen, other(String)
        var errorDescription: String? {
            switch self {
            case .noRoom: return "There isn’t enough space for it"
            case .notAllowed: return "Only an administrator can put it there"
            case .noFinder: return "NotchIsland needs Finder to move the old version"
            case .oldStays: return "The old version couldn’t be moved to the Trash"
            case .stillOpen: return "The old version wouldn’t quit"
            case .other(let words): return words
            }
        }

        var canTryAgain: Bool { if case .stillOpen = self { return true } else if case .oldStays = self { return true } else { return false } }
    }

    // MARK: What there is to install (not on the main queue)

    /// The one app on a disk image that wants to be dragged to Applications.
    static func offer(on volume: URL) -> Offer? {
        let inside = (try? FileManager.default.contentsOfDirectory(at: volume, includingPropertiesForKeys: [.isSymbolicLinkKey], options: .skipsHiddenFiles)) ?? []
        let apps = inside.filter { $0.pathExtension.lowercased() == "app" && (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true }
        guard apps.count == 1, !inside.contains(where: { ["pkg", "mpkg"].contains($0.pathExtension.lowercased()) }),
              !InstallRules.installsItself(apps[0].deletingPathExtension().lastPathComponent), var offer = offer(for: apps[0]) else { return nil }
        guard let answer = read("/usr/bin/hdiutil", ["info", "-plist"]), let image = InstallRules.image(mountedAt: volume.path, in: answer) else { return nil }
        offer.volume = volume
        offer.image = URL(fileURLWithPath: image)
        return offer
    }

    /// Any app that isn't in Applications yet: on a disk image, or lying in Downloads.
    static func offer(for app: URL) -> Offer? {
        guard let bundle = Bundle(url: app), let id = bundle.bundleIdentifier, bundle.executableURL != nil, !Leftovers.isApple(id) else { return nil }
        let shown = FileManager.default.displayName(atPath: app.path)
        var offer = Offer(app: app, name: shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown, bundleID: id, version: version(of: app))
        offer.old = installed(id, app.lastPathComponent, except: app)
        offer.oldVersion = offer.old.map(version)
        return offer
    }

    private static func version(of app: URL) -> InstallRules.Version {
        // (Read from the file: a bundle that has been asked before goes on answering what it did then.)
        let info = (try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } ?? [:]
        return .init(name: info["CFBundleShortVersionString"] as? String ?? "", build: info["CFBundleVersion"] as? String ?? "")
    }

    private static let homes = ["/Applications/", NSHomeDirectory() + "/Applications/"]

    private static func installed(_ id: String, _ file: String, except app: URL) -> URL? {
        var places = homes.map { URL(fileURLWithPath: $0 + file) }.filter { Bundle(url: $0)?.bundleIdentifier == id }
        places += NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id)
        return places.first { place in homes.contains { place.path.hasPrefix($0) } && place.path != app.path && FileManager.default.fileExists(atPath: place.path) }
    }

    static func isInPlace(_ app: URL) -> Bool { homes.contains { app.path.hasPrefix($0) } }

    // MARK: Doing it (not on the main queue)

    /// Hands back where it is now. The old one goes to the Trash, and not before the new one has been copied completely.
    /// - Parameter close: quits the old one, and says whether it has.
    /// - Parameter onQuestion: macOS asks you something first.
    static func install(_ offer: Offer, tell: @escaping (Double) -> Void, close: (URL) -> Bool, onQuestion: @escaping () -> Void) throws -> URL {
        let files = FileManager.default
        var folder = offer.old?.deletingLastPathComponent() ?? URL(fileURLWithPath: homes[0])
        if !files.isWritableFile(atPath: folder.path) {
            // (Without an administrator's password there's a folder of your own for it.)
            guard offer.old == nil else { throw Trouble.notAllowed }
            folder = URL(fileURLWithPath: homes[1])
            try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let place = folder.appendingPathComponent(offer.app.lastPathComponent)
        if offer.old?.path != place.path, files.fileExists(atPath: place.path) { throw Trouble.other("Another app is called \(place.deletingPathExtension().lastPathComponent)") }
        // On the same disk, out of sight: from there it's in its place at once.
        guard let workshop = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true) else { throw Trouble.notAllowed }
        defer { try? files.removeItem(at: workshop) }
        let fresh = workshop.appendingPathComponent(offer.app.lastPathComponent)
        try Copier.copy(offer.app, to: fresh, progress: tell)
        if offer.isOwn, isOurs(fresh) { Quarantine.remove(from: fresh) } else { Quarantine.put(on: fresh, from: offer) }
        if let old = offer.old {
            if !offer.isOwn { guard close(old) else { throw Trouble.stillOpen } }
            // (What belongs to this app it may take away itself.)
            if offer.isOwn { try? files.trashItem(at: old, resultingItemURL: nil) }
            if files.fileExists(atPath: old.path) {
                let isAllowed = Trash.isAllowed(onQuestion: onQuestion)
                guard Trash.move([old], byFinder: isAllowed).isEmpty else { throw isAllowed ? Trouble.oldStays : .noFinder }
            }
        }
        do { try files.moveItem(at: fresh, to: place) } catch { throw Trouble.other(error.localizedDescription) }
        return place
    }

    /// Signed by whoever signed this one. Then it's an update you've asked for, and not something from anywhere.
    static func isOurs(_ app: URL) -> Bool {
        var own: SecCode?, still: SecStaticCode?, wanted: SecRequirement?, code: SecStaticCode?
        guard SecCodeCopySelf([], &own) == errSecSuccess, let own, SecCodeCopyStaticCode(own, [], &still) == errSecSuccess, let still,
              SecCodeCopyDesignatedRequirement(still, [], &wanted) == errSecSuccess, let wanted,
              SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), wanted) == errSecSuccess
    }

    /// Asks an app to quit, and waits a while for it: it may have a question for you.
    static func close(_ app: URL) -> Bool {
        DispatchQueue.main.sync { Uninstaller.running(in: app).forEach { $0.terminate() } }
        for _ in 0..<80 {
            if DispatchQueue.main.sync(execute: { Uninstaller.running(in: app).isEmpty }) { return true }
            usleep(150_000)
        }
        return false
    }

    /// Starts this app again once it's gone.
    static func startAgain(at app: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // (Right after it has gone, macOS may still take it for running and refuse. A moment later it doesn't.)
        process.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.1; done; for i in 1 2 3 4 5 6 7 8 9 10; do open \"$1\" && exit; sleep 0.5; done", String(getpid()), app.path]
        guard (try? process.run()) != nil else { return }
        NSApp.terminate(nil)
    }

    /// What it says, or nil if it didn't work.
    static func read(_ tool: String, _ words: [String]) -> Data? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = words
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let answer = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? answer : nil
    }
}

/// The mark on what came from the internet. (macOS looks at it when an app is started for the first time.)
private enum Quarantine {
    private static let name = "com.apple.quarantine"

    /// The same as on the image, or a new one where macOS doesn't let anybody look.
    static func put(on copy: URL, from offer: Installer.Offer) {
        let mark: String
        switch read(offer.app) ?? read(offer.image ?? offer.app) ?? .success(nil) {
        case .success(let old): guard let old else { return }; mark = InstallRules.mark(from: old)
        case .failure: mark = InstallRules.mark(at: Date())
        }
        each(in: copy) { path in _ = mark.withCString { setxattr(path, name, $0, strlen($0), 0, XATTR_NOFOLLOW) } }
    }

    static func remove(from copy: URL) { each(in: copy) { path in _ = removexattr(path, name, XATTR_NOFOLLOW) } }

    /// Nil if it has none.
    private static func read(_ file: URL) -> Result<String?, Error>? {
        var letters = [UInt8](repeating: 0, count: 1024)
        let count = getxattr(file.path, name, &letters, letters.count, 0, 0)
        if count > 0 { return .success(String(decoding: letters.prefix(count), as: UTF8.self)) }
        return errno == ENOATTR ? nil : .failure(CocoaError(.fileReadNoPermission))
    }

    private static func each(in folder: URL, _ work: (String) -> Void) {
        work(folder.path)
        for case let path as String in FileManager.default.enumerator(atPath: folder.path) ?? FileManager.DirectoryEnumerator() { work(folder.path + "/" + path) }
    }
}

/// Copies a folder with everything in it exactly as it is, and says how far it is.
private enum Copier {
    private final class Count {
        var done = 0, current = 0, all = 1
        var say: (Double) -> Void = { _ in }
    }

    static func copy(_ from: URL, to: URL, progress: @escaping (Double) -> Void) throws {
        let count = Count()
        count.say = progress
        for case let path as String in FileManager.default.enumerator(atPath: from.path) ?? FileManager.DirectoryEnumerator() {
            var about = stat()
            if lstat(from.path + "/" + path, &about) == 0, about.st_mode & S_IFMT == S_IFREG { count.all += Int(about.st_size) }
        }
        let room = (try? to.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
        guard room > Int64(count.all) + 50_000_000 else { throw Installer.Trouble.noRoom }
        guard let state = copyfile_state_alloc() else { throw Installer.Trouble.other("It couldn’t be copied") }
        defer { copyfile_state_free(state) }
        let listen: copyfile_callback_t = { what, stage, state, from, _, context in
            guard let context, stage != COPYFILE_ERR else { return COPYFILE_QUIT }
            let count = Unmanaged<Count>.fromOpaque(context).takeUnretainedValue()
            if what == COPYFILE_COPY_DATA, stage == COPYFILE_PROGRESS, let state {
                var bytes = off_t(0)
                copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &bytes)
                count.current = Int(bytes)
            } else if what == COPYFILE_RECURSE_FILE, stage == COPYFILE_FINISH, let from {
                var about = stat()
                if lstat(from, &about) == 0, about.st_mode & S_IFMT == S_IFREG { count.done += Int(about.st_size) }
                count.current = 0
            } else { return COPYFILE_CONTINUE }
            count.say(min(Double(count.done + count.current) / Double(count.all), 1))
            return COPYFILE_CONTINUE
        }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(listen, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(count).toOpaque())
        let result = withExtendedLifetime(count) { copyfile(from.path, to.path, state, copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_NOFOLLOW_SRC)) }
        guard result == 0 else {
            let why = errno
            throw why == ENOSPC ? Installer.Trouble.noRoom : .other("It couldn’t be copied: " + String(cString: strerror(why)))
        }
        progress(1)
    }
}
