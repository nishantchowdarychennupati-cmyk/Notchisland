import Foundation

/// Takes the parts out of a link that only tell others where you got it from.
enum LinkCleaner {
    private static let everywhere: Set<String> = ["fbclid", "gclid", "gbraid", "wbraid", "dclid", "msclkid", "yclid", "twclid", "ttclid", "igshid", "igsh", "mc_cid", "mc_eid", "_hsenc", "_hsmi", "mkt_tok", "vero_id", "oly_enc_id", "oly_anon_id", "wickedid"]
    private static let bySite: [(sites: [String], names: Set<String>)] = [
        (["youtube.com", "youtu.be", "spotify.com", "music.apple.com"], ["si", "pp", "feature"]),
        (["x.com", "twitter.com"], ["s", "t", "ref_src", "ref_url"]),
        (["amazon."], ["qid", "sr", "sprefix", "crid", "ref", "ref_", "content-id", "_encoding", "dib", "dib_tag"])
    ]

    private static func isOn(_ host: String, _ site: String) -> Bool {
        if site.hasSuffix(".") { return host.hasPrefix(site) || host.contains("." + site) }
        return host == site || host.hasSuffix("." + site)
    }

    /// The same link without them; exactly as it was if there are none.
    static func clean(_ link: String) -> String {
        guard var parts = URLComponents(string: link), let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host?.lowercased(), let items = parts.percentEncodedQueryItems, !items.isEmpty else { return link }
        let here = bySite.filter { entry in entry.sites.contains { isOn(host, $0) } }.reduce(into: Set<String>()) { $0.formUnion($1.names) }
        let amazon = isOn(host, "amazon.")
        let kept = items.filter { item in
            let name = item.name.lowercased()
            if name.hasPrefix("utm_") || everywhere.contains(name) || here.contains(name) { return false }
            return !(amazon && (name.hasPrefix("pd_rd_") || name.hasPrefix("pf_rd_")))
        }
        guard kept.count != items.count else { return link }
        parts.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        return parts.string ?? link
    }
}

/// Copied text in another shape.
enum TextShape: String, CaseIterable, Identifiable {
    case oneLine, upper, lower, title, sentence
    var id: Self { self }

    var name: String {
        switch self {
        case .oneLine: return "One Line"
        case .upper: return "UPPERCASE"
        case .lower: return "lowercase"
        case .title: return "Title Case"
        case .sentence: return "Sentence case"
        }
    }

    func apply(to text: String) -> String {
        switch self {
        case .oneLine: return text.split { $0.isWhitespace || $0.isNewline }.joined(separator: " ")
        case .upper: return text.uppercased()
        case .lower: return text.lowercased()
        case .title:
            // (Not `capitalized`, which makes "Don't" into "Don'T" in places and flattens line breaks' neighbours.)
            var fresh = true
            return String(text.lowercased().flatMap { c -> [Character] in
                defer { fresh = c.isWhitespace || c.isNewline || "-–—/(\"“".contains(c) }
                return fresh ? Array(String(c).uppercased()) : [c]
            })
        case .sentence:
            var fresh = true
            return String(text.lowercased().flatMap { c -> [Character] in
                defer { if ".!?\n".contains(c) { fresh = true } else if !c.isWhitespace { fresh = false } }
                return fresh && c.isLetter ? Array(String(c).uppercased()) : [c]
            })
        }
    }
}
