import Foundation

/// Matches the name of an app as it was spoken ("whats app", "my VS code") to how it's written.
enum SpokenName {
    private static let aliases = [
        "vs code": "visual studio code", "v s code": "visual studio code", "vscode": "visual studio code", "apple music": "music", "apple tv": "tv",
        "email": "mail", "e mail": "mail", "imessage": "messages", "i message": "messages", "texts": "messages", "system preferences": "system settings",
        "preferences": "system settings", "mac settings": "system settings", "quicktime": "quicktime player", "chrome": "google chrome", "word": "microsoft word",
        "excel": "microsoft excel", "powerpoint": "microsoft powerpoint", "power point": "microsoft powerpoint", "teams": "microsoft teams", "edge": "microsoft edge",
        "photoshop": "adobe photoshop", "illustrator": "adobe illustrator", "premiere": "adobe premiere pro", "address book": "contacts", "files": "finder"
    ]

    /// Places people ask for by name that are often a website rather than an app.
    private static let sites = [
        "youtube": "youtube.com", "netflix": "netflix.com", "gmail": "mail.google.com", "google": "google.com", "google drive": "drive.google.com",
        "google docs": "docs.google.com", "google maps": "maps.google.com", "instagram": "instagram.com", "facebook": "facebook.com", "twitter": "x.com",
        "x": "x.com", "reddit": "reddit.com", "linkedin": "linkedin.com", "amazon": "amazon.com", "wikipedia": "wikipedia.org", "github": "github.com",
        "chatgpt": "chatgpt.com", "claude": "claude.ai", "whatsapp": "web.whatsapp.com", "spotify": "open.spotify.com", "twitch": "twitch.tv",
        "tiktok": "tiktok.com", "pinterest": "pinterest.com", "prime video": "primevideo.com", "disney plus": "disneyplus.com", "hotstar": "hotstar.com"
    ]

    static func clean(_ said: String) -> String {
        var words = said.lowercased().replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".+")).inverted).filter { !$0.isEmpty }
        while let first = words.first, ["the", "my", "up", "a"].contains(first), words.count > 1 { words.removeFirst() }
        while let last = words.last, ["app", "application", "please", "website", "site", "now"].contains(last), words.count > 1 {
            // "whats app" is one word that was heard as two.
            if last == "app", words.count == 2, words[0] == "whats" { break }
            words.removeLast()
        }
        return words.joined(separator: " ")
    }

    private static func squash(_ name: String) -> String { name.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// The best name for what was said, and whether it's plainly that one.
    static func best(_ said: String, in names: [String]) -> (index: Int, exact: Bool)? {
        let bare = clean(said), heard = squash(bare)
        let wanted = aliases[bare] ?? aliases.first { squash($0.key) == heard }?.value ?? bare, tight = squash(wanted)
        guard !tight.isEmpty else { return nil }
        if let index = names.firstIndex(where: { squash($0) == tight }) { return (index, true) }
        if let index = names.firstIndex(where: { squash($0) == heard }) { return (index, true) }
        var best: (index: Int, score: Double) = (0, 0)
        for (i, name) in names.enumerated() {
            let score = max(QuickMatch.score(wanted, name), QuickMatch.score(bare, name))
            if score > best.score { best = (i, score) }
        }
        return best.score > 0.5 ? (best.index, false) : nil
    }

    /// A website for a name that isn't an app here, or for an address that was spelled out.
    static func site(_ said: String) -> (name: String, url: URL)? {
        let bare = clean(said), tight = squash(bare)
        if let match = sites.first(where: { squash($0.key) == tight }), let url = URL(string: "https://" + match.value) {
            return (match.value.replacingOccurrences(of: "www.", with: ""), url)
        }
        let address = bare.replacingOccurrences(of: " dot ", with: ".").replacingOccurrences(of: " ", with: "")
        guard address.range(of: #"^[a-z0-9-]+(\.[a-z0-9-]+)*\.(com|org|net|io|co|ai|dev|app|in|uk|de|fr|tv|me|edu|gov)$"#, options: .regularExpression) != nil,
              let url = URL(string: "https://" + address) else { return nil }
        return (address, url)
    }
}
