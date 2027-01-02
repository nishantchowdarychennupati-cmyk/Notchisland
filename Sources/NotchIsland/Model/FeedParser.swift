import Foundation

struct FeedItem: Identifiable, Equatable, Codable {
    var id: String { link }
    let title: String
    let link: String
    let source: String
    let date: Date?
}

/// Reads RSS, RSS 1.0 and Atom, as they come: with cut-off titles, missing dates and entities inside entities.
final class FeedParser: NSObject, XMLParserDelegate {
    private var items: [FeedItem] = []
    private var source = ""
    private var text = ""
    private var entry: (title: String, link: String, date: String)?

    static func read(_ data: Data) -> (title: String, items: [FeedItem]) {
        let reader = FeedParser(), parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        parser.parse()
        // ("Hacker News: Front Page" is Hacker News.)
        let whole = clean(reader.source), name = [": ", " - ", " – ", " | "].compactMap { whole.range(of: $0)?.lowerBound }.min().map { String(whole[..<$0]) }.flatMap { $0.count > 2 ? $0 : nil } ?? whole
        return (name, reader.items.map { FeedItem(title: $0.title, link: $0.link, source: name, date: $0.date) })
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        switch name.lowercased() {
        case "item", "entry": entry = ("", "", "")
        case "link":
            // Atom: the address is an attribute, and only the one without a "rel" (or "alternate") is the page.
            guard let address = attributes["href"], entry != nil, ["", "alternate"].contains(attributes["rel"] ?? "") else { return }
            entry?.link = address
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { text = "" }
        switch name.lowercased() {
        case "title": if entry != nil { if entry!.title.isEmpty { entry!.title = value } } else if source.isEmpty { source = value }
        case "link": if entry?.link.isEmpty == true { entry?.link = value }
        case "guid", "id": if entry?.link.isEmpty == true, value.hasPrefix("http") { entry?.link = value }
        case "pubdate", "dc:date", "published": if !value.isEmpty { entry?.date = value }
        case "updated": if entry?.date.isEmpty == true { entry?.date = value }
        case "item", "entry":
            if let entry, entry.link.lowercased().hasPrefix("http") {
                let title = Self.clean(entry.title)
                items.append(FeedItem(title: title.isEmpty ? entry.link : title, link: entry.link, source: "", date: Self.date(entry.date)))
            }
            entry = nil
        default: break
        }
    }

    /// Without tags and entities.
    static func clean(_ text: String) -> String {
        var new = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (mark, letter) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&#x27;", "'"), ("&#8217;", "’"), ("&#8216;", "‘"), ("&#8220;", "“"), ("&#8221;", "”"), ("&#8211;", "–"), ("&#8212;", "—"), ("&amp;", "&")] {
            new = new.replacingOccurrences(of: mark, with: letter)
        }
        return new.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func date(_ text: String) -> Date? {
        guard !text.isEmpty else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        for pattern in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, dd MMM yyyy HH:mm Z", "dd MMM yyyy HH:mm:ss Z", "yyyy-MM-dd'T'HH:mm:ssXXXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX", "yyyy-MM-dd'T'HH:mmXXXXX", "yyyy-MM-dd"] {
            format.dateFormat = pattern
            if let date = format.date(from: text) { return date }
        }
        return nil
    }

    /// All feeds together, newest first, each story once. Those without a date stay in their order at the end.
    static func merge(_ feeds: [[FeedItem]], limit: Int = 60) -> [FeedItem] {
        var seen = Set<String>()
        let all = feeds.flatMap { $0 }.filter { seen.insert($0.link).inserted }
        let dated = all.filter { $0.date != nil }.sorted { $0.date! > $1.date! }
        return Array((dated + all.filter { $0.date == nil }).prefix(limit))
    }
}

/// What a share, a currency or a coin costs, from Yahoo's chart of the day.
struct Quote: Equatable, Codable, Identifiable {
    var id: String { symbol }
    let symbol: String
    let name: String
    let price: Double
    let before: Double
    let currency: String
    let points: [Double]

    var change: Double { before == 0 ? 0 : (price - before) / before }

    static func read(_ data: Data) -> Quote? {
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let chart = top["chart"] as? [String: Any], let first = (chart["result"] as? [[String: Any]])?.first,
              let meta = first["meta"] as? [String: Any], let symbol = meta["symbol"] as? String, let price = (meta["regularMarketPrice"] as? NSNumber)?.doubleValue else { return nil }
        let quote = ((first["indicators"] as? [String: Any])?["quote"] as? [[String: Any]])?.first
        let points = ((quote?["close"] as? [Any]) ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
        let before = (meta["chartPreviousClose"] as? NSNumber)?.doubleValue ?? (meta["previousClose"] as? NSNumber)?.doubleValue ?? points.first ?? price
        return Quote(symbol: symbol, name: meta["shortName"] as? String ?? meta["longName"] as? String ?? symbol, price: price, before: before, currency: meta["currency"] as? String ?? "", points: points)
    }

    /// "1,234.5", "0.0821": as many places as it takes.
    static func words(_ value: Double) -> String {
        let places = abs(value) >= 1000 ? 0 : abs(value) >= 1 ? 2 : abs(value) >= 0.01 ? 4 : 6
        return value.formatted(.number.precision(.fractionLength(places)))
    }

    /// What people type ("btc", "eur/usd", "apple" stays a guess) in the form the chart knows.
    static func symbol(_ typed: String) -> String {
        let name = typed.trimmingCharacters(in: .whitespaces).uppercased()
        let coins = ["BTC", "ETH", "SOL", "XRP", "DOGE", "ADA", "LTC", "DOT", "BNB", "AVAX"]
        if coins.contains(name) { return name + "-USD" }
        let pair = name.split(whereSeparator: { "/ ".contains($0) })
        if pair.count == 2, pair.allSatisfy({ $0.count == 3 && $0.allSatisfy(\.isLetter) }) { return coins.contains(String(pair[0])) ? pair.joined(separator: "-") : pair.joined() + "=X" }
        return name.replacingOccurrences(of: " ", with: "")
    }
}
