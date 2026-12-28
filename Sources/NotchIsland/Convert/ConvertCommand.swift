import AppKit

/// The ring without the notch, for Terminal, scripts and Shortcuts:
///
///     /Applications/NotchIsland.app/Contents/MacOS/NotchIsland convert jpg photo.heic scan.png
///     …/NotchIsland convert list
enum ConvertCommand {
    /// Whether the app was started for this. It then does its work and ends, without ever showing itself.
    static func runs(_ arguments: [String]) -> Bool {
        guard arguments.count > 1, arguments[1] == "convert" else { return false }
        let rest = Array(arguments.dropFirst(2))
        guard let name = rest.first, name != "list", name != "--help" else {
            print("NotchIsland convert <what> <files…>\n")
            for recipe in Recipe.all where !["edit", "pdf.arrange", "summary", "pdf.translate"].contains(recipe.id) { print("  " + recipe.id.padding(toLength: 18, withPad: " ", startingAt: 0) + recipe.help) }
            return true
        }
        guard let recipe = Recipe.named(name) else { complain("There's no “\(name)”. See: NotchIsland convert list"); exit(64) }
        let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true), files = rest.dropFirst().filter { !$0.hasPrefix("--") }.map { URL(fileURLWithPath: $0, relativeTo: here).standardizedFileURL }
        guard !files.isEmpty else { complain("Which files?"); exit(64) }
        var options = Work.Options()
        for option in rest where option.hasPrefix("--") {
            let parts = option.dropFirst(2).split(separator: "=", maxSplits: 1).map(String.init)
            switch parts[0] {
            case "quality": options.quality = min(max((parts.last.flatMap(Double.init) ?? 90) / 100, 0.05), 1)
            case "size": options.longSide = parts.last.flatMap(Int.init)
            case "words": options.words = parts.last ?? ""
            // (Not as an option: whatever is typed there can be seen by other programs.)
            case "password-from-environment": options.password = { _ in ProcessInfo.processInfo.environment["NOTCH_PASSWORD"] }
            default: complain("There's no option “\(option)”"); exit(64)
            }
        }
        // Pages are drawn by WebKit, and that needs an app that's running.
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        DispatchQueue.global(qos: .userInitiated).async {
            switch Converter.run(recipe, files, title: recipe.label, work: Work(options: options, count: files.count)) {
            case .made(let record, let troubles):
                record.files.forEach { print($0) }
                troubles.forEach(complain)
                exit(troubles.isEmpty ? 0 : 2)
            case .said(_, let words): print(words); exit(0)
            case .failed(let words, let details): complain(words); if details.count > 1 { details.forEach(complain) }; exit(1)
            case .cancelled: exit(130)
            }
        }
        app.run()
        return true
    }

    private static func complain(_ words: String) { FileHandle.standardError.write(Data((words + "\n").utf8)) }
}
