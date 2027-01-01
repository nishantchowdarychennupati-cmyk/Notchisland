import AppKit
import CryptoKit
import Security

/// Looks for a newer NotchIsland and puts it in this one's place.
///
/// Where to look is written on the disk image it came on, as long as that's in Downloads, or yours to say (Settings →
/// General → About): nothing is built in, so copies that are passed on don't carry it. Beside the download there's a small file, `latest.json`, that says which version that is; without one it
/// looks at the releases. A private repository only answers with a token (Settings → Code & AI, kept in your Keychain).
final class Updater: ObservableObject {
    /// "owner/repository" on GitHub.
    static var repository: String {
        get { UserDefaults.standard.string(forKey: "updateRepository")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        set { UserDefaults.standard.set(UpdateRules.source(from: newValue) ?? "", forKey: "updateRepository") }
    }

    /// Where the download is. (Another one only for trying things out.)
    private static var branch: String { UserDefaults.standard.string(forKey: "updateBranch") ?? "download" }

    enum Status: Equatable {
        case idle, checking, upToDate, available(String), downloading, installing, failed(String)
        var isBusy: Bool { [.checking, .downloading, .installing].contains(self) }
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var latestNotes = ""
    /// From the first byte to the app in its place.
    let progress = Installer.Progress()
    /// A newer one turned up by itself, while you weren't looking for it.
    var onFound: ((_ version: String) -> Void)?

    /// Whether new versions come by themselves. Switching it on needs to know where from: false if nothing says so.
    var isOn: Bool { Preferences.shared.autoCheckUpdates && !Self.repository.isEmpty }
    func turnOn(_ on: Bool, then: @escaping (Bool) -> Void) {
        Preferences.shared.autoCheckUpdates = on
        guard on else { return then(true) }
        Task { @MainActor in
            await Self.findSource()
            then(!Self.repository.isEmpty)
        }
    }

    /// Browsers write on everything they download where it's from. (Not on the main thread: macOS may first want to
    /// know whether Downloads can be read.)
    @MainActor private static func findSource() async {
        guard repository.isEmpty else { return }
        let source: String? = await withCheckedContinuation { answer in
            DispatchQueue.global(qos: .userInitiated).async {
                let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                let inside = folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: [.addedToDirectoryDateKey]) } ?? []
                func added(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate ?? .distantPast }
                let images = inside.filter { $0.pathExtension.lowercased() == "dmg" && $0.lastPathComponent.hasPrefix("NotchIsland") }.sorted { added($0) > added($1) }
                answer.resume(returning: images.lazy.compactMap { image in
                    let name = "com.apple.metadata:kMDItemWhereFroms", size = getxattr(image.path, name, nil, 0, 0, 0)
                    guard size > 0 else { return nil }
                    var bytes = [UInt8](repeating: 0, count: size)
                    return getxattr(image.path, name, &bytes, size, 0, 0) == size ? UpdateRules.source(writtenOn: Data(bytes)) : nil
                }.first)
            }
        }
        if let source, repository.isEmpty { repository = source }
    }

    private struct Found {
        let version: InstallRules.Version
        let file: URLRequest
        var sum: String?
        var notes = ""
    }

    private var found: Found?
    private var timer: Timer?
    private var watch: NSKeyValueObservation?

    static var own: InstallRules.Version {
        func own(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "0" }
        return .init(name: own("CFBundleShortVersionString"), build: own("CFBundleVersion"))
    }

    /// The way macOS writes it, with the build in brackets: the only thing that tells two builds of one version apart.
    static var shown: String { "Version \(own.name) (\(own.build))" }

    func startAutomaticChecks(_ enabled: Bool) {
        guard enabled != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard enabled else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in if self?.timer != nil { self?.check(userInitiated: false) } }
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.check(userInitiated: false) }
        t.tolerance = 1800
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Looking

    func check(userInitiated: Bool) {
        guard !status.isBusy, userInitiated || !Self.repository.isEmpty else { return }
        status = .checking
        Task { @MainActor in
            await Self.findSource()
            let source = Self.repository
            guard !source.isEmpty else { return status = .failed("Paste your download link below first") }
            do {
                let new = try await Self.newest(from: source)
                latestNotes = new.notes
                found = InstallRules.verdict(new.version, over: Self.own) == .update ? new : nil
                guard found != nil else { return status = userInitiated ? .upToDate : .idle }
                status = .available(new.version.name)
                if !userInitiated { onFound?(new.version.name) }
            } catch {
                status = userInitiated ? .failed(error.localizedDescription) : .idle
            }
        }
    }

    private static func newest(from source: String) async throws -> Found {
        let page = "https://raw.githubusercontent.com/\(source)/\(branch)/"
        if let data = try await read(page + "latest.json", as: "application/json"), let latest = UpdateRules.Latest(data), let file = request(page + latest.file, as: "application/octet-stream") {
            return Found(version: latest.version, file: file, sum: latest.sum, notes: latest.notes)
        }
        guard let data = try await read("https://api.github.com/repos/\(source)/releases/latest", as: "application/vnd.github+json"),
              let release = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let tag = release["tag_name"] as? String,
              // (This address works for private repositories too; the one for browsers doesn't.)
              let image = (release["assets"] as? [[String: Any]] ?? []).first(where: { ($0["name"] as? String)?.hasSuffix(".dmg") == true })?["url"] as? String,
              let file = request(image, as: "application/octet-stream") else { throw Installer.Trouble.other("There’s no download at \(source)") }
        return Found(version: .init(name: tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV")), build: ""), file: file, notes: release["body"] as? String ?? "")
    }

    /// Nil if there's no such thing there; an error if nobody answered.
    private static func read(_ address: String, as kind: String) async throws -> Data? {
        guard let request = request(address, as: kind) else { return nil }
        guard let (data, answer) = try? await URLSession.shared.data(for: request) else { throw Installer.Trouble.other("Couldn’t reach GitHub") }
        return (answer as? HTTPURLResponse)?.statusCode == 200 ? data : nil
    }

    private static func request(_ address: String, as kind: String) -> URLRequest? {
        guard let url = URL(string: address) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(kind, forHTTPHeaderField: "Accept")
        if let token = Keychain.token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return request
    }

    // MARK: Installing

    /// Downloads it, has a good look at it, puts it in this one's place and starts again.
    func install(_ failed: @escaping (String) -> Void = { _ in }) {
        guard let found, !status.isBusy else { return }
        status = .downloading
        progress.part = 0
        let fail = { [weak self] (error: Error) in
            DispatchQueue.main.async { self?.status = .failed(error.localizedDescription); failed(error.localizedDescription) }
        }
        let task = URLSession.shared.downloadTask(with: found.file) { [weak self] file, answer, _ in
            do {
                guard let file, (answer as? HTTPURLResponse)?.statusCode == 200 else { throw Installer.Trouble.other("The download stopped. Try again in a while") }
                // (It's gone as soon as this is over.)
                let workshop = FileManager.default.temporaryDirectory.appendingPathComponent("NotchIsland-" + UUID().uuidString, isDirectory: true)
                try FileManager.default.createDirectory(at: workshop, withIntermediateDirectories: true)
                let image = workshop.appendingPathComponent("NotchIsland.dmg")
                try FileManager.default.moveItem(at: file, to: image)
                DispatchQueue.global(qos: .userInitiated).async {
                    DispatchQueue.main.async { self?.status = .installing }
                    defer { try? FileManager.default.removeItem(at: workshop) }
                    do {
                        guard let place = try self?.unpack(image, sum: found.sum, in: workshop) else { return }
                        DispatchQueue.main.async { Installer.startAgain(at: place) }
                    } catch { fail(error) }
                }
            } catch { fail(error) }
        }
        watch = task.progress.observe(\.fractionCompleted) { [weak self] done, _ in self?.progress.tell(done.fractionCompleted * 0.8) }
        task.resume()
    }

    private func unpack(_ image: URL, sum: String?, in workshop: URL) throws -> URL {
        if let sum {
            let own = SHA256.hash(data: try Data(contentsOf: image, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
            guard own == sum.lowercased() else { throw Installer.Trouble.other("The download isn’t complete. Try again in a few minutes") }
        }
        let volume = workshop.appendingPathComponent("volume", isDirectory: true)
        guard Installer.read("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", volume.path, image.path]) != nil else { throw Installer.Trouble.other("The download can’t be opened") }
        defer { _ = Installer.read("/usr/bin/hdiutil", ["detach", volume.path, "-force"]) }
        let inside = (try? FileManager.default.contentsOfDirectory(at: volume, includingPropertiesForKeys: nil)) ?? []
        // Only what the maker of this one has signed too, and nothing older, whatever the page says.
        guard let app = inside.first(where: { $0.pathExtension == "app" }), let offer = Installer.offer(for: app), offer.isOwn, Installer.isOurs(app) else {
            throw Installer.Trouble.other("That isn’t signed by whoever made this one, so it stays out")
        }
        guard InstallRules.verdict(offer.version, over: Self.own) == .update else { throw Installer.Trouble.other("The download isn’t newer than this one") }
        return try Installer.install(offer, tell: { [weak self] in self?.progress.tell(0.8 + $0 * 0.2) }, close: { _ in true }, onQuestion: {})
    }
}

/// Stores the optional GitHub token in the login Keychain.
enum Keychain {
    private static let service = "NotchIsland GitHub token"

    static var token: String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
              let value = String(data: data, encoding: .utf8), !value.isEmpty else { return nil }
        return value
    }

    static func setToken(_ value: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(base as CFDictionary)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(trimmed.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}
