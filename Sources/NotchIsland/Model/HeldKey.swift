import Foundation

/// ⌘Q that has to be held. Says what becomes of every key that goes by. It knows nothing of the Mac, so it can be tested
/// anywhere.
struct HeldKey {
    enum Event {
        case down(code: Int, text: String, command: Bool, others: Bool, isRepeat: Bool)
        case up(code: Int)
        case modifiers(command: Bool)
    }

    enum Answer: Equatable {
        /// Not ours: on to the app.
        case pass
        /// Part of a press that's being dealt with already. Nobody else gets to see it.
        case take
        /// ⌘Q, freshly pressed. If this app is to be protected, call `begin`.
        case ask
        /// Let go. The key itself is taken; ⌘ goes on to the app, which has seen it go down.
        case released(take: Bool)
    }

    /// The key that's down, from when it was taken until it's up again.
    private(set) var code: Int?
    private var isReleased = false

    mutating func begin(_ code: Int) {
        self.code = code
        isReleased = false
    }

    mutating func read(_ event: Event) -> Answer {
        switch event {
        case let .down(code, text, command, others, isRepeat):
            if code == self.code {
                // Still the same press. Once the app has quit, its repeats would quit the next one as well, and with ⌘ let
                // go first they'd type a row of q's.
                if isRepeat { return .take }
                // Pressed anew: letting go went unheard (a password field had the keys meanwhile).
                self.code = nil
            }
            return command && !others && !isRepeat && Self.isQ(code, text) ? .ask : .pass
        case let .up(code):
            guard code == self.code else { return .pass }
            self.code = nil
            return isReleased ? .take : .released(take: true)
        case let .modifiers(command):
            guard code != nil, !command, !isReleased else { return .pass }
            isReleased = true
            return .released(take: false)
        }
    }

    /// The key that says Q on this keyboard: another one in France than in Britain. Where the letters aren't Latin, it's
    /// the one in Q's place, as in every menu there.
    static func isQ(_ code: Int, _ text: String) -> Bool {
        if text.lowercased() == "q" { return true }
        return code == 12 && text.unicodeScalars.allSatisfy { !$0.isASCII }
    }

    /// Apps that hand ⌘Q on to another computer, or have nothing to quit.
    static func needsItself(_ bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        return ["com.apple.finder", "com.apple.screensharing", "com.apple.remotedesktop", "com.microsoft.rdc.macos", "com.utmapp.utm",
                "com.citrix.receiver.icaviewer.mac", "com.teamviewer.teamviewer", "com.philandro.anydesk", "com.carriez.rustdesk"].contains(id)
            || ["com.parallels.", "com.vmware.", "org.virtualbox."].contains { id.hasPrefix($0) }
    }
}
