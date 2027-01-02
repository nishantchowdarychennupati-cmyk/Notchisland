import AppKit
import CryptoKit
import SwiftUI
import Vision

/// Codes for signing in, new passwords, and a locked place for files.
final class Passwords: ObservableObject {
    static let shared = Passwords()
    @Published private(set) var codes: [OneTimeCode] = []
    @Published private(set) var isOpen = false
    @Published private(set) var made = ""
    @Published private(set) var isVaultOpen = false
    @Published private(set) var isVaultBusy = false
    private static let name = "one-time-codes"
    private var lockAgain: DispatchWorkItem?
    private var lockVault: DispatchWorkItem?
    private var tokens: [NSObjectProtocol] = []

    init() {
        made = Toolbox.shared.s.recipe.make()
        // Whoever sits down at your Mac later must not find it open.
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] { tokens.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.lock(); self?.closeVault() }) }
        tokens.append(DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.lock(); self?.closeVault() })
        isVaultOpen = FileManager.default.fileExists(atPath: Self.vaultPlace.path)
    }

    // MARK: Codes

    static func sign(_ hash: OneTimeCode.Hash, _ key: [UInt8], _ text: [UInt8]) -> [UInt8] {
        let key = SymmetricKey(data: key)
        switch hash {
        case .sha1: return Array(HMAC<Insecure.SHA1>.authenticationCode(for: text, using: key))
        case .sha256: return Array(HMAC<SHA256>.authenticationCode(for: text, using: key))
        case .sha512: return Array(HMAC<SHA512>.authenticationCode(for: text, using: key))
        }
    }

    func unlock(_ then: @escaping () -> Void = {}) {
        if isOpen { staysOpen(); return then() }
        Secrets.prove("show your codes") { ok in
            guard ok else { return }
            switch Secrets.ask(Self.name) {
            case .none: self.codes = []
            case .data(let data):
                guard let list = try? JSONDecoder().decode([OneTimeCode].self, from: data) else { return Toolbox.shared.say("exclamationmark.triangle.fill", "The codes can’t be read") }
                self.codes = list
            // (Not an empty list: saving over it would throw your codes away.)
            case .refused: return Toolbox.shared.say("lock.fill", "The Keychain didn’t allow it")
            }
            self.isOpen = true
            self.staysOpen()
            then()
        }
    }
    private func staysOpen() {
        lockAgain?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.lock() }
        lockAgain = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 300, execute: work)
    }
    func lock() { lockAgain?.cancel(); if isOpen { (isOpen, codes) = (false, []) } }

    private func save(_ new: [OneTimeCode]) {
        guard isOpen, let data = try? JSONEncoder().encode(new) else { return }
        guard Secrets.write(Self.name, data) else { return Toolbox.shared.say("exclamationmark.triangle.fill", "The Keychain didn’t take it") }
        codes = new
    }

    func add(_ text: String) {
        unlock {
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let code = OneTimeCode(link: clean) {
                guard !self.codes.contains(where: { $0.secret == code.secret }) else { return Toolbox.shared.say("checkmark", "It’s already here") }
                self.save(self.codes + [code])
                return Toolbox.shared.say("checkmark.circle.fill", "\(code.title) added", for: 3)
            }
            guard OneTimeCode.bytes(clean) != nil else { return Toolbox.shared.say("qrcode", "That isn’t a code for signing in", for: 3) }
            guard let name = Ask.words("Whose code is it?", "The name of the website or app.", start: "") else { return }
            self.save(self.codes + [OneTimeCode(issuer: name, account: "", secret: clean)])
        }
    }
    func typeIn() { if let text = Ask.words("Add a code", "The setup key the website shows, or its otpauth:// link.", start: "") { add(text) } }

    /// The QR code a website shows when you switch on signing in with two steps.
    private let chooser = AreaSelector()
    func scan() {
        guard ScreenPicture.isAllowed() else { return }
        Toolbox.shared.model?.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            self.chooser.begin("Drag over the QR code") { rect, screen in
                guard let rect, let screen, rect.width > 20 else { return }
                let part = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY, width: rect.width, height: rect.height), id = screen.number, scale = screen.backingScaleFactor
                Task {
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    guard let filter = try? await ScreenPicture.filter(id), let image = try? await ScreenPicture.take(filter, part: part, scale: scale) else { return }
                    let look = VNDetectBarcodesRequest()
                    look.symbologies = [.qr]
                    try? VNImageRequestHandler(cgImage: image).perform([look])
                    let text = look.results?.compactMap(\.payloadStringValue).first
                    await MainActor.run { if let text { self.add(text) } else { Toolbox.shared.say("qrcode", "No QR code there") } }
                }
            }
        }
    }

    func remove(_ code: OneTimeCode) {
        let alert = NSAlert()
        alert.messageText = "Remove \(code.title)?"
        alert.informativeText = "Without its code you can’t sign in there any more, unless you have it in another app, too."
        alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: "Remove")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn { save(codes.filter { $0.id != code.id }) }
    }
    func copy(_ code: OneTimeCode) {
        guard let text = code.code(at: Date(), sign: Self.sign) else { return }
        staysOpen()
        Self.copy(text, seconds: 60)
        Toolbox.shared.say("checkmark", "\(code.title): \(OneTimeCode.spaced(text)) copied")
    }

    // MARK: New passwords

    func fresh() { made = Toolbox.shared.s.recipe.make() }

    private static var erase: DispatchWorkItem?
    /// Marked as a secret, so no clipboard history keeps it, and gone from the clipboard after a while.
    static func copy(_ text: String, seconds: TimeInterval = 30) {
        let board = NSPasteboard.general, item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        board.clearContents()
        board.writeObjects([item])
        let count = board.changeCount
        erase?.cancel()
        let work = DispatchWorkItem { if board.changeCount == count { board.clearContents() } }
        erase = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    // MARK: The vault

    /// An encrypted disk image like any other: with its password it opens on every Mac, with or without NotchIsland.
    static var vaultFile: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Private Vault.sparsebundle") }
    private static let vaultPlace = URL(fileURLWithPath: "/Volumes/Private Vault")
    private static let vaultKey = "vault-password"
    var hasVault: Bool { FileManager.default.fileExists(atPath: Self.vaultFile.path) }

    func toggleVault() { isVaultOpen ? closeVault(tells: true) : openVault() }

    private func openVault(then: (() -> Void)? = nil) {
        guard !isVaultBusy else { return }
        if !hasVault {
            guard let word = Ask.password(isNew: true, for: "Private Vault") else { return }
            isVaultBusy = true
            DispatchQueue.global(qos: .userInitiated).async {
                let made = Toolbox.run("/usr/bin/hdiutil", ["create", "-size", "200g", "-type", "SPARSEBUNDLE", "-fs", "APFS", "-encryption", "AES-256", "-stdinpass", "-volname", "Private Vault", Self.vaultFile.path], input: word + "\0")
                DispatchQueue.main.async {
                    guard made.ok else { self.isVaultBusy = false; return Ask.sorry("The vault couldn’t be made", ConvertTrouble(made.text)) }
                    Secrets.write(Self.vaultKey, Data(word.utf8))
                    self.attach(word, then)
                }
            }
            return
        }
        Secrets.prove("open your private vault") { ok in
            guard ok else { return }
            if let data = Secrets.read(Self.vaultKey), let word = String(data: data, encoding: .utf8) { self.isVaultBusy = true; return self.attach(word, then) }
            guard let word = Ask.password(isNew: false, for: "Private Vault") else { return }
            self.isVaultBusy = true
            self.attach(word, then)
        }
    }

    private func attach(_ word: String, _ then: (() -> Void)?) {
        DispatchQueue.global(qos: .userInitiated).async {
            let done = Toolbox.run("/usr/bin/hdiutil", ["attach", "-stdinpass", "-nobrowse", Self.vaultFile.path], input: word + "\0")
            DispatchQueue.main.async {
                self.isVaultBusy = false
                guard done.ok else {
                    Secrets.write(Self.vaultKey, nil)
                    return Toolbox.shared.say("lock.trianglebadge.exclamationmark", "That didn’t open it. Try again with its password", for: 4)
                }
                Secrets.write(Self.vaultKey, Data(word.utf8))
                self.isVaultOpen = true
                self.vaultStaysOpen()
                if let then { then() } else { NSWorkspace.shared.open(Self.vaultPlace) }
            }
        }
    }
    private func vaultStaysOpen() {
        lockVault?.cancel()
        let minutes = Toolbox.shared.s.vaultMinutes
        guard minutes > 0 else { return }
        let work = DispatchWorkItem { [weak self] in self?.closeVault() }
        lockVault = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(minutes) * 60, execute: work)
    }

    func showVault() { if isVaultOpen { vaultStaysOpen(); NSWorkspace.shared.open(Self.vaultPlace) } else { openVault() } }

    /// NotchIsland is quitting, and nobody would be left to lock it. (Doesn't wait: macOS finishes it alone.)
    static func lockForGood() {
        guard FileManager.default.fileExists(atPath: vaultPlace.path) else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = ["detach", vaultPlace.path]
        (process.standardOutput, process.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice)
        try? process.run()
    }

    func closeVault(tells: Bool = false) {
        guard isVaultOpen else { return }
        lockVault?.cancel()
        isVaultBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let done = Toolbox.run("/usr/bin/hdiutil", ["detach", Self.vaultPlace.path])
            DispatchQueue.main.async {
                self.isVaultBusy = false
                self.isVaultOpen = FileManager.default.fileExists(atPath: Self.vaultPlace.path)
                if done.ok { if tells { Toolbox.shared.say("lock.fill", "Locked") } }
                else if self.isVaultOpen {
                    // (A file from it is still open. Nothing is torn away from you: it tries again in a minute.)
                    if tells { Toolbox.shared.say("lock.open.fill", "A file from it is still open", for: 4) }
                    let work = DispatchWorkItem { [weak self] in self?.closeVault() }
                    self.lockVault = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: work)
                }
            }
        }
    }

    /// Moves files into the vault: they're only taken away from their old place once they're safely in.
    func store(_ files: [URL]) {
        let work = {
            DispatchQueue.global(qos: .userInitiated).async {
                var count = 0, trouble: Error?
                for file in files {
                    var place = Self.vaultPlace.appendingPathComponent(file.lastPathComponent), n = 2
                    while FileManager.default.fileExists(atPath: place.path) { place = Self.vaultPlace.appendingPathComponent(file.deletingPathExtension().lastPathComponent + " \(n)").appendingPathExtension(file.pathExtension); n += 1 }
                    do { try FileManager.default.copyItem(at: file, to: place); try FileManager.default.trashItem(at: file, resultingItemURL: nil); count += 1 } catch { trouble = error }
                }
                if let trouble { Ask.sorry("Not everything went into the vault", trouble) }
                if count > 0 { Toolbox.shared.say("lock.doc.fill", "\(count == 1 ? "It’s" : "\(count) files are") in the vault. Empty the Trash to get rid of the originals", for: 5) }
            }
        }
        if isVaultOpen { vaultStaysOpen(); work() } else { openVault(then: work) }
    }
}
