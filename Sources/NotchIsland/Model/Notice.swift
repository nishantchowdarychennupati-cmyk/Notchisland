import SwiftUI

/// An alert that brings its own words, icon and buttons: "Time's up for Safari", "Claude wants to run npm test"…
struct Notice: Equatable, Identifiable {
    struct Choice: Equatable, Identifiable {
        let title: String
        /// The one most people are after: filled in.
        var isMain = false
        var id: String { title }
    }

    /// Showing the same id again changes the words in place.
    let id: String
    var symbol: String
    var color: Color
    var title: String
    var detail = ""
    /// A command or a path: in a typewriter face, over as many lines as fit.
    var isCode = false
    var choices: [Choice] = []
    /// Something is allowed by pressing a button, so a click that was already on its way when the card dropped
    /// down doesn't count.
    var isCautious = false
    /// What was made: shown instead of the icon, to be dragged straight out of the notch.
    var files: [URL] = []
    /// The app it's about: its icon takes the place of the symbol. And how far it's been installed, as a ring round it.
    var app: URL?
    var progress: Installer.Progress?

    /// In one line, while the island is open. If something went wrong, that's why.
    var short: String { symbol.hasPrefix("exclamationmark") && !detail.isEmpty ? detail : title }
}
