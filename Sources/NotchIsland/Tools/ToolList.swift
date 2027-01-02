import AppKit
import SwiftUI

/// Every tool with its name, its picture and the words that find it. The Tools module and Search both read from here.
struct Tool: Identifiable {
    enum Page: String, CaseIterable { case screen, text, files, mac, network }
    let id: String
    let name: String
    /// What Search calls it, where there's room.
    let title: String
    let symbol: String
    let color: Color
    let page: Page
    let about: String
    let words: [String]
    /// It looks at the screen, so the island has to be out of the way first.
    var isOnScreen = false
    /// For those that stay on.
    var isOn: (() -> Bool)?
    let run: () -> Void

    func start(from model: IslandModel) {
        guard isOnScreen else { return run() }
        model.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: run)
    }

    static func on(_ page: Page) -> [Tool] { all.filter { $0.page == page } }

    static let all: [Tool] = {
        let box = Toolbox.shared
        return [
            // The screen
            Tool(id: "ruler", name: "Measure", title: "Measure on the Screen", symbol: "ruler.fill", color: .cyan, page: .screen, about: "Distances and sizes in pixels, with a magnifier", words: ["ruler", "pixel", "loupe", "distance"], isOnScreen: true) { ScreenRuler.shared.toggle() },
            Tool(id: "scrollshot", name: "Long Shot", title: "Scrolling Screenshot", symbol: "arrow.up.and.down.text.horizontal", color: .cyan, page: .screen, about: "Scroll, and everything becomes one picture", words: ["scroll capture", "full page", "long screenshot"], isOnScreen: true) { ScrollShot.shared.begin() },
            Tool(id: "font", name: "Which Font", title: "Which Font Is This?", symbol: "textformat", color: .cyan, page: .screen, about: "Point at words on the screen", words: ["identify font", "typeface"], isOnScreen: true) { FontFinder.begin() },
            Tool(id: "palette", name: "Colours", title: "Colours & Contrast", symbol: "swatchpalette.fill", color: .cyan, page: .screen, about: "Your palettes, and whether text on a colour can be read", words: ["palette", "wcag", "contrast checker", "hex", "colors"]) { ColourDesk.show() },
            Tool(id: "float", name: "Float Window", title: "Float the Front Window", symbol: "pip.enter", color: .cyan, page: .screen, about: "A live copy of a window that stays on top, as see-through as you like", words: ["always on top", "picture in picture", "pin window", "opacity"], isOnScreen: true) { FloatingWindows.shared.floatFront() },
            Tool(id: "bubble", name: "Camera Bubble", title: "Camera Bubble", symbol: "person.crop.circle.fill", color: .cyan, page: .screen, about: "Your face in a corner while you record", words: ["webcam", "facecam", "presenter"], isOn: { CameraBubble.shared.isOpen }) { CameraBubble.shared.toggle() },
            Tool(id: "keys", name: "Show Keys", title: "Show Keys and Clicks", symbol: "keyboard.fill", color: .cyan, page: .screen, about: "For demonstrations: what you press, where you click", words: ["keystrokes", "keycastr", "presentation", "click highlight"], isOn: { box.s.showsKeys }) { if box.s.showsKeys || box.mayReachApps() { box.s.showsKeys.toggle() } },
            Tool(id: "dim", name: "Dim Others", title: "Dim Everything Else", symbol: "circle.bottomhalf.filled.inverse", color: .cyan, page: .screen, about: "Only the window you’re in stays bright", words: ["focus", "hazeover", "spotlight"], isOn: { box.s.dims }) { box.s.dims.toggle() },
            Tool(id: "trim", name: "Trim Film", title: "Trim a Film or Make a GIF", symbol: "scissors", color: .cyan, page: .screen, about: "Your latest recording, or any other film", words: ["cut video", "gif"]) { TrimDesk.show() },
            Tool(id: "zoom", name: "Zoom Clicks", title: "Zoom In on Clicks", symbol: "plus.magnifyingglass", color: .cyan, page: .screen, about: "Your latest recording, closer wherever you clicked", words: ["auto zoom", "screen studio", "demo"]) { ZoomDesk.make() },

            // Text and words
            Tool(id: "writing", name: "Writing", title: "Rewrite What’s Selected", symbol: "pencil.and.outline", color: .purple, page: .text, about: "Correct, shorten or change the tone of it, anywhere", words: ["grammar", "proofread", "tone", "writing tools", "ai"], isOnScreen: true) { WritingDesk.shared.begin() },
            Tool(id: "stats", name: "Count Words", title: "Count What’s Selected", symbol: "number", color: .purple, page: .text, about: "Words, letters, reading time", words: ["word count", "characters", "reading time"], isOnScreen: true) { TextDesk.stats() },
            Tool(id: "words", name: "Synonyms", title: "Synonyms, Rhymes and Readability", symbol: "text.book.closed.fill", color: .purple, page: .text, about: "And how easily a text can be read", words: ["thesaurus", "dictionary", "rhyme"]) { TextDesk.words() },
            Tool(id: "diff", name: "Compare", title: "Compare the Last Two Copies", symbol: "arrow.left.arrow.right", color: .purple, page: .text, about: "What’s different between two texts", words: ["diff", "difference"]) { TextDesk.compareCopies() },
            Tool(id: "scratch", name: "Scratchpad", title: "Scratchpad", symbol: "curlybraces", color: .purple, page: .text, about: "Tabs for code and notes, in colour", words: ["code editor", "syntax", "json"]) { ScratchDesk.show() },
            Tool(id: "markdown", name: "To Markdown", title: "Copied Text to Markdown", symbol: "number.square.fill", color: .purple, page: .text, about: "Turns what you copied into Markdown", words: ["html to markdown"]) { TextDesk.markdownFromClipboard() },
            Tool(id: "rich", name: "To Rich Text", title: "Copied Markdown to Rich Text", symbol: "textformat.size", color: .purple, page: .text, about: "Turns Markdown you copied into formatted text", words: ["markdown to html"]) { TextDesk.richFromClipboard() },
            Tool(id: "captions", name: "Captions", title: "Live Captions", symbol: "captions.bubble.fill", color: .purple, page: .text, about: "What’s being said in any film or call, written at the bottom of the screen", words: ["subtitles", "transcribe"], isOn: { LiveCaptions.shared.isOn }) { LiveCaptions.shared.toggle() },
            Tool(id: "meeting", name: "Meeting Notes", title: "Write Down a Meeting", symbol: "waveform", color: .purple, page: .text, about: "Both sides of a call as text, with what’s to do. All of it on this Mac", words: ["transcript", "record meeting", "minutes"], isOn: { MeetingScribe.shared.since != nil }) { MeetingScribe.shared.toggle() },
            Tool(id: "sheet", name: "App Shortcuts", title: "Shortcuts of This App", symbol: "command", color: .purple, page: .text, about: "Every shortcut of the app you’re in", words: ["cheat sheet", "keyboard shortcuts"], isOnScreen: true) { if box.mayReachApps() { box.sheet.showNow() } },

            // Files
            Tool(id: "rename", name: "Rename", title: "Rename Many Files", symbol: "character.cursor.ibeam", color: .orange, page: .files, about: "Numbers, dates, find and replace. You see the names before anything happens", words: ["batch rename"]) { RenameDesk.show(shelf) },
            Tool(id: "space", name: "Free Up Space", title: "Duplicates and Big Files", symbol: "internaldrive.fill", color: .orange, page: .files, about: "Finds what’s there twice and what takes the most room", words: ["disk space", "clean up", "duplicate"]) { SpaceScan.show() },
            Tool(id: "checksum", name: "Checksum", title: "Check a File’s Checksum", symbol: "checkmark.seal.fill", color: .orange, page: .files, about: "Is the download what it should be?", words: ["sha256", "md5", "verify", "hash"]) { if let file = shelf.first ?? RenameDesk.ask("Check", folders: false, many: false).first { Checksum.check(file) } },
            Tool(id: "encrypt", name: "Encrypt", title: "Encrypt Files", symbol: "lock.doc.fill", color: .orange, page: .files, about: "Into a disk image with a password (AES-256)", words: ["password protect", "secure dmg"]) { some("Encrypt", folders: true) { SafeFiles.lock($0) } },
            Tool(id: "scrub", name: "Clean Photos", title: "Remove Place and Camera from Photos", symbol: "location.slash.fill", color: .orange, page: .files, about: "Copies without the place, the camera and the date", words: ["exif", "metadata", "gps"]) { some("Clean", folders: false) { SafeFiles.clean($0) } },
            Tool(id: "share", name: "Share Link", title: "Make a Link to a File", symbol: "link.badge.plus", color: .orange, page: .files, about: "Uploads it and copies the link", words: ["upload", "s3", "r2", "cloud"]) { some("Upload", folders: false) { ShareLinks.make($0) } },
            Tool(id: "grab", name: "Save from Link", title: "Save What’s Behind a Link", symbol: "arrow.down.circle.fill", color: .orange, page: .files, about: "A picture, film or file, straight onto the shelf", words: ["download", "yt-dlp", "media"]) { LinkGrabber.begin() },
            Tool(id: "phone", name: "Phone", title: "Send to or from a Phone", symbol: "iphone", color: .orange, page: .files, about: "iPhone or Android, over your Wi-Fi, without an app", words: ["android", "iphone", "transfer"]) { PhoneDrop.shared.show() },
            Tool(id: "vault", name: "Private Vault", title: "Private Vault", symbol: "lock.square.stack.fill", color: .orange, page: .files, about: "Opens with Touch ID, locks by itself", words: ["touch id", "hide files", "safe"]) { Passwords.shared.showVault() },
            Tool(id: "eject", name: "Eject All", title: "Eject All Drives", symbol: "eject.fill", color: .orange, page: .files, about: "Everything that can be unplugged", words: ["unmount", "usb"]) { Drives.shared.ejectAll() },

            // The Mac itself: these have pages of their own in the module, so only Search lists them.
            Tool(id: "guestwifi", name: "Wi-Fi Code", title: "Wi-Fi Code for Guests", symbol: "qrcode", color: .blue, page: .network, about: "They point their phone at it, and they’re in", words: ["wifi password", "share wifi", "qr"]) { WifiCard.show() },
            Tool(id: "place", name: "My Address", title: "My Internet Address", symbol: "globe", color: .blue, page: .network, about: "And the country it belongs to", words: ["ip address", "vpn", "location"]) { NetDesk.shared.findPlace(tells: true) },
            Tool(id: "password", name: "New Password", title: "Make a Password", symbol: "key.fill", color: .blue, page: .mac, about: "Copied, and gone from the clipboard after 30 seconds", words: ["generate password", "passphrase"]) { let word = box.s.recipe.make(); Passwords.copy(word); box.say("key.fill", "A new password is copied for 30 seconds") },
            Tool(id: "equaliser", name: "Equaliser", title: "Equaliser On or Off", symbol: "slider.vertical.3", color: .pink, page: .mac, about: "For everything you hear", words: ["eq", "equalizer", "bass"], isOn: { box.s.equaliser.isOn }) { box.s.equaliser.isOn.toggle() },
            Tool(id: "pet", name: "Notch Pet", title: "Notch Pet On or Off", symbol: "pawprint.fill", color: .pink, page: .mac, about: "Someone lives beside your notch", words: ["cat", "dog", "pixel"], isOn: { box.s.pet }) { box.s.pet.toggle() }
        ]
    }()

    private static var shelf: [URL] { Toolbox.shared.model?.shelf.items ?? [] }
    /// What's on the shelf, or what you choose.
    private static func some(_ button: String, folders: Bool, _ go: ([URL]) -> Void) {
        let files = shelf.filter { folders || !$0.hasDirectoryPath }, chosen = files.isEmpty ? RenameDesk.ask(button, folders: folders) : files
        if !chosen.isEmpty { go(chosen) }
    }
}
