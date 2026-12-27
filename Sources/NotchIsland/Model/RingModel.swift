import AppKit
import Combine
import UniformTypeIdentifiers

extension FileKind {
    /// Files that are still only a promise (from Photos or Mail) say what they'll be.
    init(type: UTType) {
        if type.conforms(to: .image) { self = .photo } else if type.conforms(to: .pdf) { self = .pdf } else if type.conforms(to: .movie) { self = .video } else if type.conforms(to: .audio) { self = .audio } else if type.conforms(to: .archive) { self = .archive } else if type.conforms(to: .text) { self = .document } else { self = .other }
    }
}

/// The ring around the notch while you hold files: what's on offer, what you're pointing at, and how big it would get.
final class RingModel: ObservableObject {
    @Published private(set) var files: [URL] = []
    @Published private(set) var kind = FileKind.other
    @Published private(set) var count = 0
    @Published private(set) var ring = Ring.make(nil, for: .other, count: 1)
    /// The slice under the pointer.
    @Published private(set) var pointed: Ring.Slice?
    /// Open with files you've chosen, to be clicked. (While you're dragging, the drop zones show it.)
    @Published private(set) var isPicking = false
    /// What the files would weigh at each level, in bytes.
    @Published private(set) var estimates: [String: Int] = [:]
    /// A size picked with ⌥, for the format that comes next.
    @Published private(set) var size: String?
    @Published private(set) var weight = 0

    /// Where the pointer came into this ring, from 0 (left) to 1 (right): it unfolds from there.
    private(set) var entry = 0.5
    private var trail: [String?] = []
    private var dwell: DispatchWorkItem?
    /// Under the pointer when the ring changed. It has to be left first, or rings would flip back and forth.
    private var inert: Ring.Slice?
    private var isOptionHeld = false
    private var round = 0
    private let queue = DispatchQueue(label: "notchisland.ring", qos: .userInitiated)
    private var prefs: Preferences { .shared }

    // MARK: Files

    /// `kind` when the files can't be told yet.
    func hold(_ urls: [URL], kind: FileKind? = nil, count: Int? = nil) {
        let now = urls.isEmpty ? kind ?? .other : FileKind.of(urls), number = max(urls.count, count ?? 1)
        guard urls != files || now != self.kind || number != self.count || trail.count > 0 else { return }
        (files, self.kind, self.count, trail, pointed, estimates, size, inert, entry, isOptionHeld) = (urls, now, number, [], nil, [:], nil, nil, 0.5, false)
        ring = make(nil)
        round += 1
        let this = round
        weight = 0
        queue.async { [weak self] in
            let sum = urls.reduce(0) { $0 + Converter.size(of: $1) }
            DispatchQueue.main.async { if self?.round == this { self?.weight = sum } }
        }
    }

    /// For the workshop in Settings: the ring as it's set, without any files.
    func preview(_ kind: FileKind) {
        (files, self.kind, count, trail, pointed, entry) = ([], kind, 1, [], nil, 0.5)
        ring = make(nil)
    }

    func pick(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        hold(urls)
        isPicking = true
    }

    func letGo() {
        dwell?.cancel()
        dwell = nil
        round += 1
        if isPicking { isPicking = false }
        if pointed != nil { pointed = nil }
        (files, trail, estimates, size, inert) = ([], [], [:], nil, nil)
    }

    // MARK: Rings

    private func make(_ id: String?, backAt place: Double? = nil) -> Ring {
        Ring.make(id, for: kind, count: count, layout: prefs.ringLayout, hasHelper: Shell.ffmpeg != nil, backAt: place)
    }

    /// The pointer is over this part of the ring, from 0 (left) to 1 (right); nil when it's in the middle or outside.
    func point(at place: Double?) {
        let slice = place.flatMap { place in ring.slices.isEmpty ? nil : ring.slices[min(max(Int(place * Double(ring.slices.count)), 0), ring.slices.count - 1)] }
        guard slice != pointed else { return }
        pointed = slice
        dwell?.cancel()
        dwell = nil
        if slice != inert { inert = nil }
        guard let slice, slice != inert else { return }
        switch slice {
        case .make: break
        case .open, .back:
            // A moment's rest on it, so that passing by changes nothing.
            let work = DispatchWorkItem { [weak self] in self?.follow(slice, at: place ?? 0.5) }
            dwell = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
        }
    }

    private func follow(_ slice: Ring.Slice, at place: Double) {
        guard pointed == slice else { return }
        go(slice, at: place)
    }

    /// Into another ring, or back out of it.
    func go(_ slice: Ring.Slice, at place: Double) {
        switch slice {
        case .open(let id): trail.append(trail.isEmpty && !isOptionHeld ? nil : ring.id == kind.rawValue ? nil : ring.id); change(to: id, at: place, backAt: place)
        case .back: change(to: trail.popLast() ?? nil, at: place, backAt: trail.isEmpty ? nil : place)
        case .make: break
        }
    }

    private func change(to id: String?, at place: Double, backAt: Double?) {
        entry = place
        ring = make(id, backAt: id == nil ? nil : backAt)
        inert = ring.slices.isEmpty ? nil : ring.slices[min(max(Int(place * Double(ring.slices.count)), 0), ring.slices.count - 1)]
        pointed = inert
        if ring.slices.contains(where: { if case .make(let recipe) = $0 { return recipe.hasPrefix("squeeze.") } else { return false } }) { estimate() }
    }

    /// Holding ⌥ shows how small and how big the files can get. Let go while pointing at a size, and it goes with the next format.
    func hold(option: Bool) {
        guard option != isOptionHeld, !files.isEmpty else { return }
        isOptionHeld = option
        if option {
            guard Recipe.levels.contains(where: { Recipe.named($0)?.fits(kind, count: count) == true }) else { return }
            trail = []
            change(to: "sizes", at: 0.5, backAt: nil)
            (pointed, inert) = (nil, nil)
        } else if ring.id == "sizes" {
            if case .make(let id)? = pointed, id.hasPrefix("size.") { size = size == id ? nil : id }
            change(to: nil, at: 0.5, backAt: nil)
            (pointed, inert) = (nil, nil)
        }
    }

    // MARK: How small

    private func estimate() {
        guard estimates.isEmpty, !files.isEmpty else { return }
        let this = round, files = files
        queue.async { [weak self] in
            for level in Recipe.levels {
                guard let bytes = Estimates.bytes(files, level: level, isWanted: { self?.round == this }) else { continue }
                DispatchQueue.main.async { if let self, self.round == this { self.estimates[level] = bytes } }
            }
        }
    }

    // MARK: Words

    var recipe: Recipe? { if case .make(let id)? = pointed { return Recipe.named(id) } else { return nil } }

    /// "4.2 MB → 610 KB", or what the pointed slice is good for.
    var detail: String? {
        guard let recipe else {
            if case .open(let id)? = pointed { return Ring.named(id)?.title }
            return nil
        }
        if let bytes = estimates[recipe.id], weight > 0 { return bytes < weight ? "\(formatBytes(Double(weight))) → \(formatBytes(Double(bytes)))" : "It's small already" }
        return recipe.help
    }
}

/// How big files get at each level, worked out before you let go.
enum Estimates {
    /// Nil when it can't be told, or would take too long.
    static func bytes(_ files: [URL], level: String, isWanted: () -> Bool) -> Int? {
        var before = 0, after = 0
        let all = files.reduce(0) { $0 + Converter.size(of: $1) }
        // The first few stand for the rest.
        for file in files.prefix(4) {
            guard isWanted() else { return nil }
            let size = Converter.size(of: file)
            guard let result = autoreleasepool(invoking: { one(file, size, level) }) else { return nil }
            before += size
            after += min(result, size)
        }
        return before > 0 ? Int(Double(all) * Double(after) / Double(before)) : nil
    }

    private static func one(_ file: URL, _ size: Int, _ level: String) -> Int? {
        switch FileKind(file) {
        case .photo:
            guard size < 80_000_000, file.pathExtension.lowercased() != "gif", let image = try? PictureTools.load(file) else { return nil }
            return (try? PictureTools.smaller(image, from: file.pathExtension, level: level))?.data.count
        case .pdf: return size < 40_000_000 ? (try? PDFTools.squeeze(file, level: level))?.count : nil
        case .document, .slides: return size < 60_000_000 ? (try? Data(contentsOf: file)).flatMap { try? OfficeSqueezer.squeeze($0, level: level) }?.count : nil
        case .video:
            guard let facts = MovieTools.facts(file), facts.hasPicture else { return nil }
            let plan = MovieTools.plan(level, bits: facts.bitsPerSecond)
            return Int((plan.bits + (facts.hasSound ? plan.sound : 0)) * facts.seconds / 8)
        case .audio:
            guard let facts = MovieTools.facts(file) else { return nil }
            return Int(Double(["squeeze.light": 160_000, "squeeze.balanced": 128_000, "squeeze.strong": 96_000][level] ?? 48_000) * facts.seconds / 8)
        default: return nil
        }
    }
}
