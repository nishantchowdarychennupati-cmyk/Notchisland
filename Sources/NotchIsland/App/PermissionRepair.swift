import AppKit
import Security

/// Puts permissions right after an update.
///
/// macOS ties Accessibility and Screen Recording to the exact build of an app that isn't signed by a registered
/// developer. After an update the old entry stays in System Settings, switched on but without any effect, and
/// switching it off and on again doesn't help. Clearing it (only NotchIsland's own) makes the switch work again.
enum PermissionRepair {
    /// What macOS recognises this copy of the app by. The build number isn't enough: the same version built or
    /// signed again is another app to macOS.
    private static var identity: String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        var running: SecCode?, onDisk: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopySelf(SecCSFlags(rawValue: 0), &running) == errSecSuccess, let code = running,
              SecCodeCopyStaticCode(code, SecCSFlags(rawValue: 0), &onDisk) == errSecSuccess, let file = onDisk,
              SecCodeCopySigningInformation(file, SecCSFlags(rawValue: 0), &info) == errSecSuccess,
              let hash = (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data else { return build }
        return hash.map { String(format: "%02x", $0) }.joined()
    }

    static func afterUpdate() {
        let mine = identity
        guard UserDefaults.standard.string(forKey: "permissionsBuild") != mine else { return }
        UserDefaults.standard.set(mine, forKey: "permissionsBuild")
        // On the same queue as the questions, so clearing up can't undo an answer you've just given.
        PermissionCenter.queue.async {
            var stale: [String] = []
            if !AXIsProcessTrusted() { stale.append("Accessibility") }
            if !CGPreflightScreenCaptureAccess() { stale.append("ScreenCapture") }
            // Music and Spotify are asked for again only if the old answer no longer counts.
            for app in ["com.apple.Music", "com.spotify.client"] where !NSRunningApplication.runningApplications(withBundleIdentifier: app).isEmpty {
                let target = NSAppleEventDescriptor(bundleIdentifier: app)
                guard let address = target.aeDesc, AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, false) == OSStatus(errAEEventNotPermitted) else { continue }
                stale.append("AppleEvents")
                break
            }
            clear(stale)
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
            guard (try? tool.run()) != nil else { continue }
            tool.waitUntilExit()
        }
    }

    /// Something you've switched on needs Accessibility and doesn't have it.
    static var needsAccessibility: Bool {
        let prefs = Preferences.shared
        return !AXIsProcessTrusted() && (prefs.replaceSystemHUD || prefs.notificationMirror || prefs.snapEnabled || prefs.clipboardPasteDirectly)
    }
}
