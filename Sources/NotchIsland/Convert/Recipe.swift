import Foundation

/// What a file is, as far as converting goes. Told from its name alone, so it can be asked while you're dragging.
enum FileKind: String, CaseIterable, Identifiable, Codable {
    case photo, pdf, document, slides, data, video, audio, subtitles, archive, font, app, other
    var id: Self { self }

    var title: String {
        switch self {
        case .photo: return "Pictures"
        case .pdf: return "PDFs"
        case .document: return "Documents"
        case .slides: return "Presentations"
        case .data: return "Tables and Data"
        case .video: return "Videos"
        case .audio: return "Audio"
        case .subtitles: return "Subtitles"
        case .archive: return "Archives"
        case .font: return "Fonts"
        case .app: return "Apps"
        case .other: return "Anything Else"
        }
    }

    var symbol: String {
        switch self {
        case .photo: return "photo"
        case .pdf: return "doc.richtext"
        case .document: return "doc.text"
        case .slides: return "rectangle.on.rectangle"
        case .data: return "tablecells"
        case .video: return "film"
        case .audio: return "waveform"
        case .subtitles: return "captions.bubble"
        case .archive: return "doc.zipper"
        case .font: return "textformat"
        case .app: return "app.badge"
        case .other: return "folder"
        }
    }

    /// "photo", "photos": for "3 pictures".
    func count(_ n: Int) -> String {
        let one: String
        switch self {
        case .photo: one = "picture"
        case .pdf: one = "PDF"
        case .document: one = "document"
        case .slides: one = "presentation"
        case .data: one = "table"
        case .video: one = "video"
        case .audio: one = "recording"
        case .subtitles: one = "subtitle file"
        case .archive: one = "archive"
        case .font: one = "font"
        case .app: one = "app"
        case .other: one = "file"
        }
        return n == 1 ? "1 \(one)" : "\(n) \(one)s"
    }

    private static let endings: [FileKind: String] = [
        .photo: "jpg jpeg jpe jfif png apng heic heif heics avif webp jxl tif tiff bmp gif ico icns svg tga exr hdr qoi ppm pgm pbm pnm pam psd psb jp2 j2k jpf jpx dds dng cr2 cr3 crw nef nrw arw srf sr2 raf orf rw2 pef srw erf dcr mos 3fr iiq rwl",
        .app: "app",
        .pdf: "pdf",
        .document: "docx docm dotx doc dot rtf rtfd odt html htm xhtml webarchive md markdown txt text log epub fb2 wordml",
        .slides: "pptx pptm ppsx potx ppt pps pot",
        .data: "csv tsv tab json jsonl ndjson yaml yml toml xml ini properties xlsx xlsm xls",
        .video: "mp4 m4v mov qt avi mkv webm flv wmv mpg mpeg 3gp 3g2 mts m2ts ts ogv vob",
        .audio: "mp3 m4a m4b m4r aac wav aif aiff aifc flac caf ogg oga opus wma amr au ac3 eac3",
        .subtitles: "srt vtt ass ssa lrc sbv ttml dfxp smi sami",
        .archive: "zip zipx 7z rar tar gz tgz bz2 tbz tbz2 xz txz zst tzst lz lzma z cbz cbr cb7 cbt iso cab cpio xar deb jar lha lzh",
        .font: "ttf otf ttc otc woff woff2 eot"
    ]
    private static let byEnding: [String: FileKind] = {
        var all: [String: FileKind] = [:]
        for (kind, list) in endings { for ending in list.split(separator: " ") { all[String(ending)] = kind } }
        return all
    }()

    /// Every ending it knows.
    static func knows(_ ending: String) -> Bool { byEnding[ending.lowercased()] != nil }

    init(_ url: URL) { self = Self.byEnding[url.pathExtension.lowercased()] ?? .other }

    /// What several files are together. Pictures and PDFs count as pages; anything else that's mixed can only be packed.
    static func of(_ urls: [URL]) -> FileKind {
        let kinds = Set(urls.map(FileKind.init))
        return kinds.count == 1 ? kinds.first! : .other
    }
}

/// One thing that can be made of files: a format, or something done to them.
struct Recipe: Identifiable, Hashable {
    enum Amount { case any, one, several }

    let id: String
    let label: String
    /// Small print under the label.
    var sub = ""
    let symbol: String
    let kinds: Set<FileKind>
    var amount = Amount.any
    /// Only with ffmpeg installed.
    var needsHelper = false
    let help: String

    static func == (a: Recipe, b: Recipe) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// Whether this Mac can do it: some of it came with macOS 26.
    static var isAvailable: (Recipe) -> Bool = { _ in true }

    func fits(_ kind: FileKind, count: Int) -> Bool {
        Self.isAvailable(self) && kinds.contains(kind) && (amount == .any || (amount == .one) == (count == 1))
    }

    static func named(_ id: String) -> Recipe? { table[id] }
    private static let table = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    static let levels = ["squeeze.light", "squeeze.balanced", "squeeze.strong", "squeeze.extreme"]
    private static let squeezable: Set<FileKind> = [.photo, .pdf, .document, .slides, .video, .audio]
    private static let everything = Set(FileKind.allCases)

    private static func format(_ id: String, _ label: String, _ sub: String, _ symbol: String, _ kinds: Set<FileKind>, helper: Bool = false, _ help: String) -> Recipe {
        Recipe(id: id, label: label, sub: sub, symbol: symbol, kinds: kinds, needsHelper: helper, help: help)
    }
    private static func tool(_ id: String, _ label: String, _ sub: String, _ symbol: String, _ kinds: Set<FileKind>, _ amount: Amount, _ help: String) -> Recipe {
        Recipe(id: id, label: label, sub: sub, symbol: symbol, kinds: kinds, amount: amount, help: help)
    }
    private static func tool(_ id: String, _ label: String, _ sub: String, _ symbol: String, _ kinds: Set<FileKind>, _ help: String) -> Recipe {
        tool(id, label, sub, symbol, kinds, .any, help)
    }

    static let all: [Recipe] = [
        // Pictures
        format("jpg", "JPG", "", "photo", [.photo, .pdf, .slides], "Opens everywhere. A PDF or presentation gives a picture of every page"),
        format("png", "PNG", "", "photo", [.photo, .pdf, .slides], "Every pixel kept, see-through parts too"),
        format("heic", "HEIC", "", "photo", [.photo], "Half the size of a JPG, for Apple devices"),
        format("webp", "WebP", "", "globe", [.photo], "Small, for websites"),
        format("avif", "AVIF", "", "photo", [.photo], "The smallest, for new browsers"),
        format("tiff", "TIFF", "", "photo", [.photo], "For printing and archives"),
        format("gif", "GIF", "", "photo", [.photo, .video], "A short, silent loop out of a video, or a picture with few colours"),
        format("bmp", "BMP", "", "photo", [.photo], "For old Windows programs"),
        format("ico", "ICO", "all sizes", "app.dashed", [.photo], "A Windows or website icon, 16 to 256 pixels in one file"),
        format("icns", "ICNS", "Mac icon", "app", [.photo], "A Mac app icon with every size"),
        format("jp2", "JP2", "", "photo", [.photo], "JPEG 2000"),
        format("psd", "PSD", "", "photo", [.photo], "For Photoshop, as one layer"),
        format("tga", "TGA", "games", "photo", [.photo], "Textures for games and 3D"),
        format("exr", "EXR", "HDR", "photo", [.photo], "High dynamic range, for film and 3D"),
        format("hdr", "HDR", "Radiance", "photo", [.photo], "High dynamic range, for lighting in 3D"),
        format("qoi", "QOI", "fast", "photo", [.photo], "Every pixel kept, very quick to read"),
        format("ppm", "PPM", "", "photo", [.photo], "The simplest picture format there is"),
        format("svg", "SVG", "embedded", "photo", [.photo], "The picture inside an SVG, for programs that only take those"),
        // Done to pictures
        tool("edit", "Edit", "", "slider.horizontal.3", [.photo], .one, "Adjust, crop, resize or draw on it"),
        tool("cutout", "Cut Out", "", "person.and.background.dotted", [.photo], "Lifts the subject off its background"),
        tool("bigger.2", "Bigger", "2×", "arrow.up.left.and.arrow.down.right", [.photo], "Twice as wide and high, with clean edges"),
        tool("bigger.4", "Bigger", "4×", "arrow.up.left.and.arrow.down.right", [.photo], "Four times as wide and high"),
        tool("square", "Square", "1:1", "square.dashed", [.photo], "Room added around it, nothing cut off"),
        tool("clean", "Clean", "no GPS", "eye.slash", [.photo], "Removes the place, camera and everything else hidden inside. The picture itself isn't touched"),
        tool("text", "Copy Text", "", "text.viewfinder", [.photo, .pdf], "Reads the words and puts them on the clipboard"),
        tool("loop", "GIF", "one of all", "square.stack.3d.down.right", [.photo], .several, "All of them, one after the other, as a moving picture"),
        tool("turn.right", "Turn", "right", "rotate.right", [.photo, .pdf], "A quarter turn to the right"),
        tool("turn.left", "Turn", "left", "rotate.left", [.photo, .pdf], "A quarter turn to the left"),
        tool("turn.half", "Turn", "180°", "arrow.triangle.2.circlepath", [.photo, .pdf], "Upside down"),
        tool("flip.across", "Flip", "left–right", "arrow.left.and.right.righttriangle.left.righttriangle.right", [.photo], "Mirrored"),
        tool("flip.down", "Flip", "top–bottom", "arrow.up.and.down.righttriangle.up.righttriangle.down", [.photo], "Upside down and mirrored"),
        tool("grey", "Black & White", "", "circle.lefthalf.filled", [.photo], "Without colours"),
        // Smaller
        tool("squeeze.light", "Light", "", "leaf", squeezable, "Looks the same, takes less room"),
        tool("squeeze.balanced", "Balanced", "", "scalemass", squeezable, "Hard to tell apart, much smaller"),
        tool("squeeze.strong", "Strong", "", "arrow.down.right.and.arrow.up.left", squeezable, "For sending"),
        tool("squeeze.extreme", "Extreme", "", "hare", squeezable, "As small as it gets, and it shows"),
        tool("fit.1000", "1 MB", "at most", "envelope", [.photo], "Just under 1 MB"),
        tool("fit.500", "500 KB", "at most", "envelope", [.photo], "Just under 500 KB"),
        tool("fit.200", "200 KB", "at most", "envelope", [.photo], "Just under 200 KB, as many forms ask for"),
        tool("fit.100", "100 KB", "at most", "envelope", [.photo], "Just under 100 KB"),
        tool("size.half", "50%", "size", "aspectratio", [.photo], "Half as wide and high"),
        tool("size.1920", "1920 px", "size", "aspectratio", [.photo], "At most 1920 pixels on the long side"),
        tool("size.1280", "1280 px", "size", "aspectratio", [.photo], "At most 1280 pixels on the long side"),
        // Pages
        format("pdf", "PDF", "", "doc.richtext", [.photo, .document, .slides, .data], "Looks the same everywhere. Several pictures become one PDF"),
        format("docx", "Word", "", "doc.text", [.photo, .pdf, .document, .subtitles], "To carry on writing. Words in scans and pictures are read"),
        format("txt", "TXT", "", "text.alignleft", [.pdf, .document, .slides, .subtitles], "Only the words"),
        format("md", "Markdown", "", "number", [.pdf, .document, .data, .subtitles], "For notes, GitHub and AI chats"),
        format("html", "HTML", "", "chevron.left.forwardslash.chevron.right", [.document, .data], "A web page"),
        format("rtf", "RTF", "", "doc.text", [.document], "For any word processor"),
        format("odt", "ODT", "", "doc.text", [.document], "For LibreOffice"),
        format("epub", "EPUB", "e-book", "book", [.document], "To read in Books"),
        format("pptx", "Slides", "", "rectangle.on.rectangle", [.photo, .pdf], "A presentation with a picture or page on every slide"),
        tool("pdf.merge", "One PDF", "in order", "doc.on.doc", [.pdf], .several, "All of them, one after the other"),
        tool("pdf.split", "Split", "pages", "square.split.2x1", [.pdf], "Every page becomes a PDF of its own"),
        tool("pdf.arrange", "Pages", "arrange", "rectangle.stack", [.pdf], .one, "Move, turn and leave out pages"),
        tool("pdf.images", "Pictures", "inside", "photo.on.rectangle", [.pdf], "Takes the pictures out, just as they are in there"),
        tool("pdf.search", "Searchable", "read scans", "text.magnifyingglass", [.pdf, .photo], "A scan whose words you can search, select and copy"),
        tool("pdf.unlock", "Unlock", "", "lock.open", [.pdf], "Takes away the password, “no printing” and “no copying”"),
        tool("pdf.numbers", "Numbers", "1, 2, 3", "number.square", [.pdf], "A number at the bottom of every page"),
        tool("pdf.stamp", "Watermark", "", "signature", [.pdf], "Your words across every page"),
        tool("pdf.translate", "Translate", "", "character.bubble", [.pdf], "The same pages in your language"),
        tool("summary", "Summary", "", "sparkles", [.pdf, .document, .slides, .audio, .video], .one, "What it says, in a few lines, by Apple Intelligence on this Mac"),
        // Tables and data
        format("xlsx", "Excel", "", "tablecells", [.data], "A spreadsheet"),
        format("csv", "CSV", "", "tablecells", [.data], "A plain table for any program"),
        format("tsv", "TSV", "", "tablecells", [.data], "A plain table, columns split by tabs"),
        format("json", "JSON", "", "curlybraces", [.data], "For programs and websites"),
        format("jsonl", "JSONL", "", "curlybraces", [.data], "One record on every line"),
        format("yaml", "YAML", "", "list.bullet.indent", [.data], "For settings, easy to read"),
        format("toml", "TOML", "", "list.bullet.indent", [.data], "For settings"),
        format("xml", "XML", "", "chevron.left.forwardslash.chevron.right", [.data], "For older programs"),
        format("sql", "SQL", "", "cylinder.split.1x2", [.data], "Creates the table in a database and fills it"),
        // Films and sound
        format("mp4", "MP4", "", "film", [.video, .photo], "Plays everywhere. Moving GIFs work too"),
        format("mov", "MOV", "", "film", [.video], "For Final Cut and QuickTime"),
        format("webm", "WebM", "", "film", [.video], helper: true, "For websites"),
        format("mkv", "MKV", "", "film", [.video], helper: true, "Holds any film and its subtitles"),
        format("avi", "AVI", "", "film", [.video], helper: true, "For old players"),
        format("flv", "FLV", "", "film", [.video], helper: true, "For websites from the days of Flash"),
        tool("film.mute", "Mute", "no sound", "speaker.slash", [.video], "The picture isn't touched"),
        tool("film.1080", "1080p", "", "tv", [.video], "At most Full HD"),
        tool("film.720", "720p", "", "tv", [.video], "At most HD, for sending"),
        format("m4a", "M4A", "", "waveform", [.audio, .video], "Small, plays everywhere. Takes the sound out of a video"),
        format("mp3", "MP3", "", "music.note", [.audio, .video], "For any player there is"),
        format("wav", "WAV", "", "waveform", [.audio, .video], "Every detail kept, big"),
        format("aiff", "AIFF", "", "waveform", [.audio, .video], "Every detail kept, for music programs"),
        format("flac", "FLAC", "", "waveform", [.audio, .video], "Every detail kept, half the size"),
        format("alac", "ALAC", "Apple", "waveform", [.audio, .video], "Every detail kept, for the Music app"),
        format("caf", "CAF", "", "waveform", [.audio, .video], "For Mac and iPhone programs"),
        format("aac", "AAC", "", "waveform", [.audio, .video], "Bare AAC, for devices that ask for it"),
        format("ogg", "OGG", "", "waveform", [.audio, .video], helper: true, "For games and Linux"),
        format("opus", "Opus", "", "waveform", [.audio, .video], helper: true, "The best sound for its size"),
        format("wma", "WMA", "", "waveform", [.audio, .video], helper: true, "For old Windows programs"),
        // Words with times
        format("srt", "SRT", "subtitles", "captions.bubble", [.audio, .video, .subtitles], "Subtitles for any player. Speech is written down on this Mac"),
        format("vtt", "VTT", "web", "captions.bubble", [.audio, .video, .subtitles], "Subtitles for websites"),
        format("ass", "ASS", "styled", "captions.bubble", [.audio, .video, .subtitles], "Subtitles with their looks"),
        format("lrc", "LRC", "lyrics", "quote.bubble", [.audio, .video, .subtitles], "Lyrics that follow the song"),
        format("sbv", "SBV", "YouTube", "captions.bubble", [.subtitles], "Subtitles for YouTube"),
        format("ttml", "TTML", "", "captions.bubble", [.subtitles], "Subtitles for streaming services"),
        tool("words.txt", "Text", "", "text.alignleft", [.audio, .video], "Everything that's said"),
        tool("words.md", "Notes", "with times", "number", [.audio, .video], "Everything that's said, in paragraphs with their times"),
        tool("words.docx", "Word", "", "doc.text", [.audio, .video], "Everything that's said, as a Word document"),
        // Packing
        format("zip", "ZIP", "", "doc.zipper", everything, "Opens everywhere"),
        tool("zip.lock", "ZIP", "password", "lock.doc", everything, "Locked with AES-256"),
        tool("install", "Install", "", "arrow.down.app", [.app], .one, "Puts it in Applications, in place of an older version"),
        tool("uninstall", "Uninstall", "", "trash", [.app], .one, "Takes it off this Mac, with all it has left behind. You see what goes first."),
        format("7z", "7Z", "smallest", "archivebox", everything, "The smallest"),
        format("tar.gz", "TAR.GZ", "", "archivebox", everything, "For servers and Linux"),
        format("tar.xz", "TAR.XZ", "", "archivebox", everything, "For Linux, smaller"),
        format("tar.zst", "TAR.ZST", "", "archivebox", everything, "For Linux, quick"),
        format("tar.bz2", "TAR.BZ2", "", "archivebox", everything, "For older Linux"),
        format("tar", "TAR", "", "archivebox", everything, "Together, but not smaller"),
        format("cbz", "CBZ", "comic", "book.closed", everything, "Pages of a comic, for readers"),
        tool("unpack", "Extract", "", "shippingbox", [.archive], "Takes everything out, into a folder beside it"),
        // Letters
        format("desktop.font", "TTF / OTF", "to install", "textformat", [.font], "To install on a computer"),
        format("woff2", "WOFF2", "web", "globe", [.font], "For websites, the smallest"),
        format("woff", "WOFF", "web", "globe", [.font], "For websites, older browsers too"),
        format("eot", "EOT", "old web", "globe", [.font], "For websites in Internet Explorer")
    ]
}

/// One step around the notch: what's on offer for the files you're holding.
struct Ring: Identifiable, Equatable {
    enum Slice: Hashable {
        case make(String)
        case open(String)
        case back

        /// How it's kept in your settings: "jpg", or ">photo.tools" for one that opens another ring.
        init(_ raw: String) { self = raw == "<" ? .back : raw.hasPrefix(">") ? .open(String(raw.dropFirst())) : .make(raw) }
        var raw: String {
            switch self {
            case .make(let id): return id
            case .open(let id): return ">" + id
            case .back: return "<"
            }
        }
    }

    let id: String
    let title: String
    let symbol: String
    let slices: [Slice]

    private init(_ id: String, _ title: String, _ symbol: String, _ list: String) {
        (self.id, self.title, self.symbol, slices) = (id, title, symbol, list.split(separator: " ").map { Slice(String($0)) })
    }

    /// The first ring for each kind of file, unless you've made your own.
    static let first: [FileKind: String] = [
        .photo: "jpg png heic webp pdf edit cutout >smaller >photo.more >photo.tools",
        .pdf: "docx jpg png txt md pdf.merge pdf.arrange pdf.search >smaller summary >pdf.tools",
        .document: "pdf docx txt md html epub odt rtf >smaller summary",
        .slides: "pdf jpg png txt >smaller summary",
        .data: "xlsx csv json yaml xml sql md pdf >data.more",
        .video: "mp4 mov gif m4a mp3 film.mute film.720 >smaller >words >film.more",
        .audio: "mp3 m4a wav flac aiff >smaller >words >audio.more",
        .subtitles: "srt vtt ass lrc txt md docx sbv ttml",
        .archive: "unpack zip 7z tar.gz tar.xz cbz",
        .font: "woff2 woff desktop.font eot zip",
        .app: "install uninstall zip zip.lock 7z",
        .other: "zip zip.lock 7z tar.gz tar.xz >pack.more"
    ]

    private static let inner: [String: Ring] = Dictionary(uniqueKeysWithValues: [
        Ring("smaller", "Smaller", "arrow.down.right.and.arrow.up.left", "squeeze.light squeeze.balanced squeeze.strong squeeze.extreme fit.1000 fit.500 fit.200 fit.100 <"),
        Ring("photo.more", "Formats", "ellipsis", "avif tiff gif bmp ico icns svg >photo.pro <"),
        Ring("photo.pro", "Rare", "cube", "psd jp2 tga exr hdr qoi ppm <"),
        Ring("photo.tools", "Tools", "wand.and.stars", "bigger.2 bigger.4 square clean text docx pdf.search loop pptx >turn <"),
        Ring("turn", "Turn", "rotate.right", "turn.right turn.left turn.half flip.across flip.down grey <"),
        Ring("pdf.tools", "Tools", "wand.and.stars", "pdf.split pdf.images turn.right pdf.numbers pdf.stamp pdf.unlock pdf.translate pptx text <"),
        Ring("data.more", "More", "ellipsis", "tsv jsonl toml html <"),
        Ring("film.more", "More", "ellipsis", "film.1080 webm mkv avi flv wav flac <"),
        Ring("audio.more", "More", "ellipsis", "alac aac caf ogg opus wma <"),
        Ring("words", "Words", "captions.bubble", "words.txt words.md words.docx srt vtt lrc ass <"),
        Ring("pack.more", "More", "ellipsis", "tar.zst tar.bz2 tar cbz <")
    ].map { ($0.id, $0) })

    static func named(_ id: String) -> Ring? { inner[id] }
    static var all: [Ring] { inner.values.sorted { $0.title < $1.title } }

    /// While ⌥ is held: how small, and how big. (An idea from flipfile, whose ring inspired this one.)
    static let sizes = "squeeze.light squeeze.balanced squeeze.strong squeeze.extreme size.half size.1920 size.1280"

    /// The ring with what fits these files, in the order you've chosen. `parent`: the slice that leads back is put
    /// where you came in.
    static func make(_ id: String?, for kind: FileKind, count: Int, layout: [String: [String]] = [:], hasHelper: Bool = false, backAt place: Double? = nil) -> Ring {
        let raw: [String], title: String, symbol: String
        if let id, let ring = inner[id] { (raw, title, symbol) = (ring.slices.map(\.raw), ring.title, ring.symbol) } else {
            raw = layout[kind.rawValue].flatMap { $0.isEmpty ? nil : $0 } ?? (id == "sizes" ? sizes : first[kind] ?? "zip").split(separator: " ").map(String.init)
            (title, symbol) = (kind.title, kind.symbol)
        }
        var slices = (id == "sizes" ? sizes.split(separator: " ").map(String.init) : raw).map(Slice.init).filter { slice in
            switch slice {
            case .make(let recipe): return Recipe.named(recipe).map { $0.fits(kind, count: count) && (hasHelper || !$0.needsHelper) } ?? false
            case .open(let ring):
                // Only when there's something in it for these files.
                return inner[ring]?.slices.contains { if case .make(let recipe) = $0 { return Recipe.named(recipe).map { $0.fits(kind, count: count) && (hasHelper || !$0.needsHelper) } ?? false } else { return false } } ?? false
            case .back: return true
            }
        }
        if let place, let at = slices.firstIndex(of: .back) {
            slices.remove(at: at)
            slices.insert(.back, at: min(max(Int((place * Double(slices.count + 1)).rounded(.down)), 0), slices.count))
        }
        return Ring(id ?? kind.rawValue, title, symbol, slices)
    }

    private init(_ id: String, _ title: String, _ symbol: String, _ slices: [Slice]) { (self.id, self.title, self.symbol, self.slices) = (id, title, symbol, slices) }
}
