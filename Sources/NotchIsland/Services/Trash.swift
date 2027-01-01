import AppKit

/// Moves things to the Trash by way of Finder. That one may do what other apps may not (take an app away, or what's in
/// another app's own folder), asks for your password where it's needed, and can put everything back.
enum Trash {
    /// Whether Finder may be used for it. The first time macOS asks you: then it's told so, and this waits for your answer.
    /// (Not on the main queue.)
    static func isAllowed(onQuestion: () -> Void = {}) -> Bool {
        // (As long as its question is on the screen, macOS has no answer for anybody, not even to whether it would ask.)
        if questions.with({ $0 > 0 }) { onQuestion() }
        let known = PermissionCenter.player("com.apple.finder", asking: false)
        guard known == .notAsked || known == .unknown else { return known == .allowed }
        if known == .notAsked { onQuestion() }
        questions.with { $0 += 1 }
        defer { questions.with { $0 -= 1 } }
        return PermissionCenter.player("com.apple.finder", asking: true) == .allowed
    }
    private static let questions = Locked(0)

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
