import AppKit

/// Puts permissions right after an update.
///
/// macOS ties Accessibility and Screen Recording to the exact build of an app that isn't signed by a registered
/// developer. After an update the old entry stays in System Settings, switched on but without any effect, and
/// switching it off and on again doesn't help. Clearing it (only NotchIsland's own) makes the switch work again.
enum PermissionRepair {
    static func afterUpdate() {
        guard let id = Bundle.main.bundleIdentifier, let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
              UserDefaults.standard.string(forKey: "permissionsBuild") != build else { return }
        UserDefaults.standard.set(build, forKey: "permissionsBuild")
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
        guard !stale.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async {
            for service in stale {
                let tool = Process()
                tool.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
                tool.arguments = ["reset", service, id]
                tool.standardOutput = FileHandle.nullDevice
                tool.standardError = FileHandle.nullDevice
                guard (try? tool.run()) != nil else { continue }
                tool.waitUntilExit()
            }
        }
    }

    /// Something you've switched on needs Accessibility and doesn't have it.
    static var needsAccessibility: Bool {
        let prefs = Preferences.shared
        return !AXIsProcessTrusted() && (prefs.replaceSystemHUD || prefs.notificationMirror || prefs.snapEnabled || prefs.clipboardPasteDirectly)
    }
}
