import AppKit

/// Moves things to the Trash by way of Finder. That one may do what other apps may not (take an app away, or what's in
/// another app's own folder), asks for your password where it's needed, and can put everything back.
enum Trash {
    /// Whether Finder may be used for it. The first time macOS asks you: then this waits for your answer. (Not on the main queue.)
    /// - Parameter onQuestion: macOS asks something. It has no answer for anybody as long as a question of its own is on the
    ///   screen, this app's or another one's, and answers at once otherwise. So that's how to tell.
    static func isAllowed(onQuestion: @escaping () -> Void = {}) -> Bool {
        let late = DispatchWorkItem(block: onQuestion)
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.5, execute: late)
        defer { late.cancel() }
        return PermissionCenter.player("com.apple.finder", asking: true) == .allowed
    }

    /// Hands back what's still where it was. (Not on the main queue: it can take a while.)
    static func move(_ urls: [URL], byFinder isAllowed: Bool) -> [URL] {
        let there = urls.filter(isThere)
        guard !there.isEmpty else { return [] }
        if isAllowed {
            let list = NSAppleEventDescriptor.list()
            for (i, url) in there.enumerated() { list.insert(NSAppleEventDescriptor(fileURL: url), at: i + 1) }
            // "delete", as in its dictionary: for Finder that means the Trash.
            let event = NSAppleEventDescriptor(eventClass: code("core"), eventID: code("delo"), targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder"),
                                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            event.setParam(list, forKeyword: code("----"))
            _ = try? event.sendEvent(options: [.waitForReply, .canInteract], timeout: 900)
        } else {
            // Without Finder, as far as it goes.
            let done = DispatchSemaphore(value: 0)
            NSWorkspace.shared.recycle(there) { _, _ in done.signal() }
            _ = done.wait(timeout: .now() + 120)
        }
        return there.filter(isThere)
    }

    private static func isThere(_ url: URL) -> Bool { (try? url.checkResourceIsReachable()) == true || FileManager.default.fileExists(atPath: url.path) }
    private static func code(_ word: String) -> FourCharCode { word.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
}
