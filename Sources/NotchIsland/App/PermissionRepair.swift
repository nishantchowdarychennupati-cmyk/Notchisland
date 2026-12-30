import AppKit
import CryptoKit
import Security

/// Puts permissions right after an update from a copy that was signed differently.
///
/// macOS ties Accessibility and Screen Recording to whoever signed the app or, without a certificate, to the exact
/// build. If that changed, the old entry stays in System Settings, switched on but without any effect, and switching
/// it off and on again doesn't help. Clearing it (only NotchIsland's own) makes the switch work again. Since 12.0
/// every build is signed with the same certificate, so from then on there's nothing to put right.
enum PermissionRepair {
    /// What macOS recognises this copy of the app by: the certificate, or without one this very build. (The build
    /// number isn't enough: the same version built or signed again would be another app to macOS.)
    private static var identity: String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        var running: SecCode?, onDisk: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopySelf(SecCSFlags(rawValue: 0), &running) == errSecSuccess, let code = running,
              SecCodeCopyStaticCode(code, SecCSFlags(rawValue: 0), &onDisk) == errSecSuccess, let file = onDisk,
              SecCodeCopySigningInformation(file, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let facts = info as? [String: Any] else { return build }
        if let chain = facts[kSecCodeInfoCertificates as String] as? [SecCertificate], let root = chain.last {
            return "signed by " + SHA256.hash(data: SecCertificateCopyData(root) as Data).map { String(format: "%02x", $0) }.joined()
        }
        guard let hash = facts[kSecCodeInfoUnique as String] as? Data else { return build }
        return hash.map { String(format: "%02x", $0) }.joined()
    }

    static func afterUpdate() {
        let mine = identity
        guard UserDefaults.standard.string(forKey: "permissionsBuild") != mine else { return }
        UserDefaults.standard.set(mine, forKey: "permissionsBuild")
        UserDefaults.standard.removeObject(forKey: "playersAllowed")
        // On the same queue as the questions, so clearing up can't undo an answer you've just given.
        PermissionCenter.queue.async {
            var stale: [String] = []
            if !OtherApps.areAllowed { stale.append("Accessibility") }
            if !CGPreflightScreenCaptureAccess() { stale.append("ScreenCapture") }
            clear(stale)
        }
        // Music and Spotify are asked for again only if the old answer no longer counts.
        PermissionCenter.answers.async {
            if ["com.apple.Music", "com.spotify.client"].contains(where: { app in
                !NSRunningApplication.runningApplications(withBundleIdentifier: app).isEmpty && PermissionCenter.player(app, asking: false) == .denied
            }) { clear(["AppleEvents"]) }
        }
    }

    /// Forgets NotchIsland's own entries for these services. Waits until it's done, so never on the main queue.
    static func clear(_ services: [String]) {
        guard let id = Bundle.main.bundleIdentifier else { return }
        for service in services {
            let tool = Process()
            tool.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            tool.arguments = ["reset", service, id]
            tool.standardOutput = FileHandle.nullDevice
            tool.standardError = FileHandle.nullDevice
            let done = DispatchSemaphore(value: 0)
            tool.terminationHandler = { _ in done.signal() }
            // (It takes a moment. Should it ever take longer, no button has to wait for it.)
            if (try? tool.run()) != nil, done.wait(timeout: .now() + 3) == .timedOut { tool.terminate() }
        }
    }

    /// Something you've switched on needs the other apps and may not use them.
    static var needsAccessibility: Bool {
        let prefs = Preferences.shared
        return !OtherApps.areAllowed && (prefs.replaceSystemHUD || prefs.notificationMirror || prefs.snapEnabled || prefs.clipboardPasteDirectly)
    }
}
