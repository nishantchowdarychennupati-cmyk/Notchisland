import AppKit
import Security
import SwiftUI

/// Takes an app off this Mac together with what it has left in the Library: settings, caches, helpers. You see all of it
/// first, and everything goes to the Trash, so nothing is gone for good.
final class Uninstaller: ObservableObject {
    struct Target: Equatable {
        let url: URL
        let name: String
        let version: String
        let bundleID: String
    }

    struct Part: Identifiable, Equatable {
        let url: URL
        let kind: Leftovers.Kind
        /// "Settings", "Cache"…
        var word: String { Leftovers.word(for: url.path) }
        /// Nil while it's being counted, and where macOS lets nobody look.
        var size: Int?
        var isChosen = true
        var id: String { url.path }
    }

    enum Stage: Equatable {
        case looking, ready
        /// It's been asked to quit.
        case closing
        /// It wouldn't: most likely it has a question for you.
        case stillOpen
        /// macOS wants to know from you whether Finder may be used.
        case asking
        case removing
        case done
        /// The app itself is still there.
        case refused
    }

    @Published private(set) var target: Target?
    @Published private(set) var stage = Stage.looking
    @Published private(set) var parts: [Part] = []
    @Published private(set) var appSize: Int?
    /// What has gone, in bytes, and what has stayed after all.
    @Published private(set) var freed = 0
    @Published private(set) var stayed = 0
    /// (Called on the main queue.)
    var onDone: ((Target, Int) -> Void)?

    private let queue = DispatchQueue(label: "notchisland.uninstall", qos: .userInitiated)
    private let turn = Locked(0)
    private var touched = Date.distantPast

    var total: Int { (appSize ?? 0) + parts.reduce(0) { $0 + ($1.isChosen ? $1.size ?? 0 : 0) } }
    var isBusy: Bool { [.closing, .asking, .removing].contains(stage) && target != nil }

    // MARK: Which apps

    /// Why this one can't go, if it can't.
    static func objection(to url: URL) -> String? {
        guard url.pathExtension.lowercased() == "app", let bundle = Bundle(url: url) else { return "That isn’t an app" }
        let id = bundle.bundleIdentifier ?? ""
        if url.path.hasPrefix("/System/") || Leftovers.isApple(id) { return "Apple’s own apps stay" }
        if id == Bundle.main.bundleIdentifier { return "Not while it’s helping you" }
        if (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true { return "It’s on a disk image" }
        return nil
    }

    // MARK: Looking

    /// Nil, or why not.
    func start(_ url: URL) -> String? {
        if let objection = Self.objection(to: url) { return objection }
        guard !isBusy else { return "One at a time" }
        let bundle = Bundle(url: url), info = bundle?.infoDictionary ?? [:], shown = FileManager.default.displayName(atPath: url.path)
        let name = shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown, id = bundle?.bundleIdentifier ?? ""
        let mine = turn.with { $0 += 1; return $0 }
        withAnimation(islandSpring) {
            target = Target(url: url, name: name, version: info["CFBundleShortVersionString"] as? String ?? "", bundleID: id)
            (stage, parts, appSize, freed, stayed) = (.looking, [], nil, 0, 0)
        }
        touched = Date()
        // Looking inside another app's own folder makes macOS ask, each time, unless it may look everywhere.
        let looksInside = PermissionCenter.shared.isAllowed(.fullDisk)
        AppCatalogue.shared.all { [weak self] apps in
            self?.queue.async { self?.look(url, id, [name, url.deletingPathExtension().lastPathComponent, info["CFBundleName"] as? String, info["CFBundleDisplayName"] as? String].compactMap { $0 }, beside: apps, looksInside, mine) }
        }
        return nil
    }

    func cancel() {
        guard !isBusy else { return }
        turn.with { $0 += 1 }
        withAnimation(islandSpring) { target = nil }
    }

    /// Left where it was for a while: then it's the apps you've come for.
    func expire() { if target != nil, !isBusy, touched.timeIntervalSinceNow < -300 || stage == .done { cancel() } }

    private func isLatest(_ mine: Int) -> Bool { turn.with { $0 == mine } }

    private func look(_ url: URL, _ id: String, _ names: [String], beside apps: [AppCatalogue.App], _ looksInside: Bool, _ mine: Int) {
        let others = apps.filter { $0.url.path != url.path }, ids = others.compactMap { app in Bundle(url: app.url)?.bundleIdentifier.map { (id: $0, url: app.url) } }
        guard isLatest(mine) else { return }
        // A folder that's shared with an app that stays isn't its to take away.
        var groups = Set(Self.groups(of: url))
        if !groups.isEmpty {
            let maker = id.split(separator: ".").prefix(2).joined(separator: ".").lowercased() + "."
            for other in ids where other.id.lowercased().hasPrefix(maker) { groups.subtract(Self.groups(of: other.url)) }
        }
        let left = Leftovers(bundleID: id, names: names, helpers: Self.helpers(in: url), groups: Array(groups), others: ids.map(\.id), otherNames: others.flatMap { [$0.name, $0.shown] })
        let list: (String) -> [String] = { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] }
        var found: [Part] = []
        for library in [NSHomeDirectory() + "/Library", "/Library"] {
            found += left.find(in: library, list: list).map { Part(url: URL(fileURLWithPath: $0.path), kind: $0.kind) }
        }
        let parts = found
        DispatchQueue.main.async { [weak self] in
            guard let self, isLatest(mine) else { return }
            withAnimation(islandSpring) { (self.parts, self.stage) = (parts, .ready) }
        }
        let whole = Self.weight(url) { self.isLatest(mine) }
        DispatchQueue.main.async { [weak self] in if let self, isLatest(mine) { withAnimation(Motion.quick) { self.appSize = whole } } }
        for part in parts where looksInside || !part.url.path.contains("/Library/Containers/") && !part.url.path.contains("/Library/Group Containers/") {
            let size = Self.weight(part.url) { self.isLatest(mine) }
            DispatchQueue.main.async { [weak self] in
                guard let self, isLatest(mine), let i = self.parts.firstIndex(where: { $0.id == part.id }) else { return }
                withAnimation(Motion.quick) { self.parts[i].size = size }
            }
        }
    }

    private static func weight(_ url: URL, isWanted: () -> Bool) -> Int {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isDirectoryKey]
        guard let about = try? url.resourceValues(forKeys: keys) else { return 0 }
        guard about.isDirectory == true else { return about.totalFileAllocatedSize ?? 0 }
        var sum = 0
        for case let file as URL in FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: []) ?? FileManager.DirectoryEnumerator() {
            guard isWanted() else { return 0 }
            sum += (try? file.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0
        }
        return sum
    }

    /// The identifiers of what's packed inside it: menu bar helpers, extensions, updaters.
    private static func helpers(in app: URL) -> [String] {
        let inside = app.appendingPathComponent("Contents")
        return ["Library/LoginItems", "Library/LaunchServices", "XPCServices", "PlugIns", "Helpers", "Frameworks"].flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(at: inside.appendingPathComponent(folder), includingPropertiesForKeys: nil)) ?? [])
                .filter { ["app", "xpc", "appex"].contains($0.pathExtension) }.compactMap { Bundle(url: $0)?.bundleIdentifier }
        }
    }

    /// The folders it's allowed to share with other apps, from its signature.
    private static func groups(of app: URL) -> [String] {
        var code: SecStaticCode?, info: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSRequirementInformation), &info) == errSecSuccess else { return [] }
        let rights = (info as? [String: Any])?[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        return rights?["com.apple.security.application-groups"] as? [String] ?? []
    }

    /// Finder isn't to be used by other apps, so far. Ask again, or show where that's changed.
    func allow() {
        queue.async { [weak self] in
            let answer = PermissionCenter.player("com.apple.finder", asking: true)
            DispatchQueue.main.async {
                if answer == .allowed { self?.remove() } else { Permission.automation.openSettings() }
            }
        }
    }

    // MARK: Choosing

    func toggle(_ part: Part) {
        guard stage == .ready, let i = parts.firstIndex(where: { $0.id == part.id }) else { return }
        withAnimation(Motion.quick) { parts[i].isChosen.toggle() }
        touched = Date()
    }

    // MARK: Removing

    /// First it has to be closed: nicely, so that it can ask about what isn't saved.
    func remove(byForce: Bool = false) {
        guard let target, !isBusy else { return }
        let apps = Self.running(in: target.url)
        withAnimation(islandSpring) { stage = apps.isEmpty ? .removing : .closing }
        apps.forEach { if byForce { $0.forceTerminate() } else { $0.terminate() } }
        wait(until: Date().addingTimeInterval(apps.isEmpty ? 0 : 6), for: target)
    }

    private func wait(until end: Date, for target: Target) {
        if Self.running(in: target.url).isEmpty { return carry(away: target) }
        guard end.timeIntervalSinceNow > 0 else { return withAnimation(islandSpring) { stage = .stillOpen } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.wait(until: end, for: target) }
    }

    private func carry(away target: Target) {
        withAnimation(islandSpring) { stage = .removing }
        let chosen = parts.filter(\.isChosen), sizes = total
        queue.async { [weak self] in
            // What runs in the background by itself would be back in no time.
            for agent in chosen where agent.url.path.contains("/LaunchAgents/") { _ = DropAction.tool("/bin/launchctl", ["bootout", "gui/\(getuid())", agent.url.path]) }
            let say: (Stage) -> Void = { stage in DispatchQueue.main.async { withAnimation(islandSpring) { self?.stage = stage } } }
            let isAllowed = Trash.isAllowed { say(.asking) }
            say(.removing)
            let left = Trash.move([target.url] + chosen.map(\.url), byFinder: isAllowed).map(\.path)
            DispatchQueue.main.async {
                guard let self else { return }
                let kept = chosen.filter { left.contains($0.url.path) }, isGone = !left.contains(target.url.path)
                self.freed = sizes - kept.reduce(0) { $0 + ($1.size ?? 0) }
                self.stayed = kept.count
                withAnimation(islandSpring) { self.stage = isGone ? .done : .refused }
                self.touched = Date()
                if isGone { self.onDone?(target, self.freed) }
            }
        }
    }

    static func running(in app: URL) -> [NSRunningApplication] {
        let path = app.resolvingSymlinksInPath().path
        return NSWorkspace.shared.runningApplications.filter { one in
            guard let own = one.bundleURL?.resolvingSymlinksInPath().path, !one.isTerminated else { return false }
            return own == path || own.hasPrefix(path + "/")
        }
    }
}
