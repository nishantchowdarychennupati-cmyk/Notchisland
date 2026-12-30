import AppKit
import Security

/// Checks GitHub Releases for a newer NotchIsland and installs it in place.
///
/// While the repository is private, GitHub only answers with a token: paste a read-only
/// fine-grained token in Settings → Code & AI (it's stored in your Keychain).
final class Updater: ObservableObject {
    /// The GitHub "owner/repo" to update from. Nothing is built into the app, so downloaded
    /// copies don't carry it; the owner enters it once in Settings → About.
    static var repository: String {
        get { UserDefaults.standard.string(forKey: "updateRepository")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "updateRepository") }
    }

    enum Status: Equatable {
        case idle, checking, upToDate, available(String), downloading, installing, failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var latestNotes = ""

    private var assetURL: URL?
    private var timer: Timer?

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// The way macOS writes it, with the build in brackets: the only thing that tells two builds of one version apart.
    static var shown: String {
        func own(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "0" }
        return "Version \(own("CFBundleShortVersionString")) (\(own("CFBundleVersion")))"
    }

    func startAutomaticChecks(_ enabled: Bool) {
        timer?.invalidate()
        timer = nil
        guard enabled else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.check(userInitiated: false) }
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.check(userInitiated: false) }
        t.tolerance = 1800
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func check(userInitiated: Bool) {
        if status == .checking || status == .downloading || status == .installing { return }
        guard Self.repository.contains("/") else {
            if userInitiated { status = .failed("Enter an update source below first.") }
            return
        }
        status = .checking
        guard let url = URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest") else { status = .idle; return }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        if let token = Keychain.token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            guard let self else { return }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200, let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String else {
                let message = code == 404
                    ? "No release found. If the repository is private, add a GitHub token in Code & AI."
                    : "Couldn't reach GitHub."
                DispatchQueue.main.async { self.status = userInitiated ? .failed(message) : .idle }
                return
            }
            let latest = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            let assets = json["assets"] as? [[String: Any]] ?? []
            let dmg = assets.first { ($0["name"] as? String)?.hasSuffix(".dmg") == true }
            DispatchQueue.main.async {
                self.latestNotes = json["body"] as? String ?? ""
                // The API asset URL works for private repositories (with the token); the browser URL for public ones.
                self.assetURL = (dmg?["url"] as? String).flatMap(URL.init(string:))
                if Self.isNewer(latest, than: self.currentVersion), self.assetURL != nil {
                    self.status = .available(latest)
                } else {
                    self.status = userInitiated ? .upToDate : .idle
                }
            }
        }.resume()
    }

    /// Downloads the DMG, swaps the app in place and relaunches.
    func install() {
        guard let assetURL else { return }
        status = .downloading
        var request = URLRequest(url: assetURL)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        if let token = Keychain.token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        URLSession.shared.downloadTask(with: request) { [weak self] file, response, _ in
            guard let self else { return }
            guard let file, (response as? HTTPURLResponse)?.statusCode == 200 else {
                DispatchQueue.main.async { self.status = .failed("The download failed.") }
                return
            }
            let dmg = FileManager.default.temporaryDirectory.appendingPathComponent("NotchIsland-update.dmg")
            try? FileManager.default.removeItem(at: dmg)
            do { try FileManager.default.moveItem(at: file, to: dmg) } catch {
                DispatchQueue.main.async { self.status = .failed("Couldn't save the update.") }
                return
            }
            DispatchQueue.main.async {
                self.status = .installing
                self.replaceAndRelaunch(dmg: dmg)
            }
        }.resume()
    }

    private func replaceAndRelaunch(dmg: URL) {
        let appPath = Bundle.main.bundlePath
        let pid = ProcessInfo.processInfo.processIdentifier
        let mount = FileManager.default.temporaryDirectory.appendingPathComponent("NotchIsland-mount").path
        let script = """
        #!/bin/sh
        while kill -0 \(pid) 2>/dev/null; do sleep 0.3; done
        hdiutil detach "\(mount)" -force -quiet 2>/dev/null
        mkdir -p "\(mount)"
        # Whatever goes wrong, the app you had comes back.
        if ! hdiutil attach -nobrowse -readonly -mountpoint "\(mount)" "\(dmg.path)"; then open "\(appPath)"; exit 1; fi
        if codesign --verify --deep "\(mount)/NotchIsland.app"; then
            rm -rf "\(appPath).old" "\(appPath).new"
            if cp -R "\(mount)/NotchIsland.app" "\(appPath).new" && mv "\(appPath)" "\(appPath).old"; then
                mv "\(appPath).new" "\(appPath)" || mv "\(appPath).old" "\(appPath)"
            fi
        fi
        hdiutil detach "\(mount)" -quiet
        xattr -dr com.apple.quarantine "\(appPath)" 2>/dev/null
        rm -rf "\(appPath).new" "\(appPath).old" "\(dmg.path)"
        open "\(appPath)"
        """
        let scriptURL = FileManager.default.temporaryDirectory.appendingPathComponent("notchisland-update.sh")
        do {
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", "nohup /bin/sh \"\(scriptURL.path)\" >/dev/null 2>&1 &"]
            try process.run()
            process.waitUntilExit()
            NSApp.terminate(nil)
        } catch {
            status = .failed("Couldn't start the installer.")
        }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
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
