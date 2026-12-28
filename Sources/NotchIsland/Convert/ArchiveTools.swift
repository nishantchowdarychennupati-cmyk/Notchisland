import AppKit
import CommonCrypto

/// Packing and unpacking with macOS's own `tar`, which knows far more than .tar: ZIP, 7-Zip, RAR, ISO and others.
enum ArchiveTools {
    static func pack(_ urls: [URL], as format: String, to result: URL, work: Work) throws {
        var arguments = ["--no-mac-metadata", "--exclude", ".DS_Store", "--exclude", "Thumbs.db"]
        switch format {
        case "zip": arguments += ["--format", "zip"]
        case "cbz": arguments += ["--format", "zip", "--options", "zip:compression=store"]
        case "7z": arguments += ["--format", "7zip"]
        case "tar.gz": arguments += ["--gzip"]
        case "tar.xz": arguments += ["--xz", "--options", "xz:threads=0"]
        case "tar.bz2": arguments += ["--bzip2"]
        case "tar.zst": arguments += ["--zstd", "--options", "zstd:threads=0"]
        default: break
        }
        var files = urls
        // Two files of the same name from different folders both go in, one of them under another name.
        var staging: URL?
        defer { if let staging { try? FileManager.default.removeItem(at: staging) } }
        if Set(urls.map { $0.lastPathComponent.lowercased() }).count < urls.count {
            let folder = try DocumentTools.temporaryFolder()
            staging = folder
            files = try urls.map { url in
                let place = DropAction.unique(folder.appendingPathComponent(url.lastPathComponent))
                try FileManager.default.copyItem(at: url, to: place)
                return place
            }
        }
        arguments += ["-cf", result.path]
        for url in files { arguments += ["-C", url.deletingLastPathComponent().path, "./" + url.lastPathComponent] }
        guard Shell.run("/usr/bin/tar", arguments, limit: 7200, isCancelled: { work.isCancelled }) else {
            try? FileManager.default.removeItem(at: result)
            try work.check()
            throw ConvertTrouble("The archive can't be written")
        }
    }

    /// The archive repacked in another format. What's in it stays the same.
    static func repack(_ url: URL, as format: String, to result: URL, password: (Bool) -> String?, work: Work) throws {
        let folder = try DocumentTools.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try open(url, into: folder, password: password, work: work)
        let inside = try contents(folder)
        guard !inside.isEmpty else { throw ConvertTrouble("The archive is empty") }
        try pack(inside, as: format, to: result, work: work)
    }

    /// Takes everything out: a single file or folder lands beside the archive, several in a folder named after it.
    static func unpack(_ url: URL, beside home: URL, password: (Bool) -> String?, work: Work) throws -> URL {
        // On the same disk, so that moving it into place is only a new name.
        let folder = try (try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: home, create: true)) ?? DocumentTools.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let inner = folder.appendingPathComponent(name(url), isDirectory: true)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try open(url, into: inner, password: password, work: work)
        let inside = try contents(inner)
        guard !inside.isEmpty else { throw ConvertTrouble("The archive is empty") }
        makeSafe(inner, like: url)
        let one = inside.count == 1 ? inside[0] : inner, place = DropAction.unique(home.appendingPathComponent(one.lastPathComponent))
        try FileManager.default.moveItem(at: one, to: place)
        return place
    }

    /// "photos.tar.gz" → "photos".
    static func name(_ url: URL) -> String {
        let base = url.deletingPathExtension().lastPathComponent
        return base.lowercased().hasSuffix(".tar") ? String(base.dropLast(4)) : base
    }

    private static func contents(_ folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { ![".DS_Store", "__MACOSX"].contains($0.lastPathComponent) }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static func open(_ url: URL, into folder: URL, password: (Bool) -> String?, work: Work) throws {
        if let locked = LockedZip.isLocked(url), locked {
            // Three tries: fingers slip.
            for attempt in 0..<3 {
                guard let words = password(attempt > 0) else { throw CancellationError() }
                do { return try LockedZip.unpack(url, password: words, into: folder, work: work) } catch let trouble as ConvertTrouble where trouble.errorDescription == LockedZip.wrong && attempt < 2 { continue }
            }
        }
        let ending = url.pathExtension.lowercased(), isTar = url.deletingPathExtension().pathExtension.lowercased() == "tar"
        // A single packed file, not an archive.
        if ["gz", "bz2", "z"].contains(ending), !isTar {
            let place = folder.appendingPathComponent(url.deletingPathExtension().lastPathComponent)
            guard Shell.run("/bin/sh", ["-c", "\(ending == "bz2" ? "/usr/bin/bunzip2" : "/usr/bin/gunzip") -c < \"$0\" > \"$1\"", url.path, place.path], limit: 3600, isCancelled: { work.isCancelled || isFull(folder) }) else { try work.check(); throw ConvertTrouble("The file is damaged") }
            return
        }
        // (Something small can unpack to more than the disk holds: that's stopped in time.)
        guard Shell.run("/usr/bin/tar", ["-xf", url.path, "-C", folder.path], limit: 7200, isCancelled: { work.isCancelled || isFull(folder) }) else {
            try work.check()
            throw ConvertTrouble(isFull(folder) ? "There isn't enough room on the disk" : ["7z", "rar"].contains(ending) ? "The archive is damaged or locked" : "The archive is damaged, or of a kind macOS doesn't know")
        }
    }

    private static func isFull(_ folder: URL) -> Bool { ((try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity ?? .max) < 400_000_000 }

    /// Links that lead out of the folder go, and what came from the internet stays marked as such, so that macOS
    /// checks programs in it before they first open.
    private static func makeSafe(_ folder: URL, like archive: URL) {
        let mark = "com.apple.quarantine", size = getxattr(archive.path, mark, nil, 0, 0, 0)
        var value = [UInt8](repeating: 0, count: max(size, 0))
        if size > 0 { getxattr(archive.path, mark, &value, size, 0, 0) }
        let root = folder.resolvingSymlinksInPath().path + "/"
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey]) else { return }
        for case let file as URL in all {
            if (try? file.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
                let target = (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) ?? "/", whole = target.hasPrefix("/") ? target : URL(fileURLWithPath: target, relativeTo: file.deletingLastPathComponent()).standardizedFileURL.path
                if !(whole + "/").hasPrefix(root) && !(whole + "/").hasPrefix(folder.path + "/") { try? FileManager.default.removeItem(at: file) }
            } else if size > 0 { setxattr(file.path, mark, value, size, 0, 0) }
        }
    }
}

/// ZIP archives with a password: written with AES-256 the way WinZip, 7-Zip and Keka do, read with that or the old lock.
enum LockedZip {
    /// Nil when it isn't a ZIP.
    static func isLocked(_ url: URL) -> Bool? {
        guard ["zip", "zipx", "cbz"].contains(url.pathExtension.lowercased()), let list = try? Index(url) else { return nil }
        return list.entries.contains { $0.flags & 1 == 1 }
    }

    struct Entry { var name = "", flags = 0, method = 0, crc: UInt32 = 0, packed = 0, size = 0, start = 0, extra = Data(), time = 0, mode = 0 }

    /// The list of contents at the end of a ZIP.
    struct Index {
        var entries: [Entry] = []
        let data: Data

        init(_ url: URL) throws {
            data = try Data(contentsOf: url, options: .alwaysMapped)
            let data = data, count = data.count
            func u16(_ i: Int) -> Int { i + 1 < count ? Int(data[i]) | Int(data[i + 1]) << 8 : 0 }
            func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
            guard count >= 22 else { throw MiniZip.Trouble.notAZip }
            var end = count - 22
            while end > 0, end > count - 65_558, u32(end) != 0x0605_4b50 { end -= 1 }
            guard u32(end) == 0x0605_4b50 else { throw MiniZip.Trouble.notAZip }
            var at = u32(end + 16)
            for _ in 0..<u16(end + 10) {
                guard at + 46 <= count, u32(at) == 0x0201_4b50 else { throw MiniZip.Trouble.damaged }
                let name = u16(at + 28), extra = u16(at + 30), local = u32(at + 42)
                guard at + 46 + name + extra <= count, local + 30 <= count else { throw MiniZip.Trouble.damaged }
                entries.append(Entry(name: String(decoding: data[(at + 46)..<(at + 46 + name)], as: UTF8.self), flags: u16(at + 8), method: u16(at + 10), crc: UInt32(u32(at + 16)), packed: u32(at + 20), size: u32(at + 24),
                                     start: local + 30 + u16(local + 26) + u16(local + 28), extra: data.subdata(in: (at + 46 + name)..<(at + 46 + name + extra)), time: u16(at + 12), mode: u32(at + 38) >> 16))
                at += 46 + name + extra + u16(at + 32)
            }
        }
    }

    // MARK: Writing

    static func pack(_ urls: [URL], password: String, to result: URL, work: Work) throws {
        FileManager.default.createFile(atPath: result.path, contents: nil)
        let out = try FileHandle(forWritingTo: result)
        defer { try? out.close() }
        var list = Data(), at = 0, count = 0
        func put(_ value: Int, _ size: Int, to data: inout Data) { for i in 0..<size { data.append(UInt8(truncatingIfNeeded: value >> (8 * i))) } }
        // What's in folders, with their paths.
        var files: [(url: URL, name: String, isFolder: Bool)] = []
        for url in urls {
            let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            files.append((url, url.lastPathComponent, isFolder))
            guard isFolder, let all = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey]) else { continue }
            let root = url.standardizedFileURL.path
            for case let file as URL in all where file.lastPathComponent != ".DS_Store" {
                let values = try? file.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
                guard values?.isDirectory == true || values?.isRegularFile == true else { continue }
                files.append((file, url.lastPathComponent + file.standardizedFileURL.path.dropFirst(root.count), values?.isDirectory == true))
            }
        }
        for (n, file) in files.enumerated() {
            try work.check()
            try autoreleasepool {
                let data = file.isFolder ? Data() : try Data(contentsOf: file.url, options: .mappedIfSafe)
                guard data.count < 2_000_000_000, at < 3_900_000_000 else { throw ConvertTrouble("Locked ZIPs can hold files of up to 2 GB") }
                let packed = data.count > 0 ? Deflate.pack(data) : nil, isPacked = packed.map { $0.count < data.count } ?? false, plain = isPacked ? packed! : data
                let name = Data((file.name + (file.isFolder ? "/" : "")).utf8), date = (try? FileManager.default.attributesOfItem(atPath: file.url.path)[.modificationDate] as? Date) ?? Date(), mode = ((try? FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? Int) ?? 0o644) | (file.isFolder ? 0o040000 : 0o100000)
                let body = file.isFolder ? Data() : try lock(plain, password), c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
                let time = c.hour! << 11 | c.minute! << 5 | c.second! / 2, day = max(c.year! - 1980, 0) << 9 | c.month! << 5 | c.day!
                func fields(to data: inout Data) {
                    // (The real method and the length of the key go in the extra part; the checksum is left out, as it would tell something.)
                    for (value, size) in [(51, 2), (file.isFolder ? 0x0800 : 0x0801, 2), (file.isFolder ? 0 : 99, 2), (time, 2), (day, 2), (0, 4), (body.count, 4), (plainSize, 4), (name.count, 2), (file.isFolder ? 0 : 11, 2)] { put(value, size, to: &data) }
                }
                let plainSize = data.count, start = at
                var extra = Data()
                if !file.isFolder { for (value, size) in [(0x9901, 2), (7, 2), (2, 2), (0x4541, 2), (3, 1), (isPacked ? 8 : 0, 2)] { put(value, size, to: &extra) } }
                var head = Data()
                put(0x0403_4b50, 4, to: &head)
                fields(to: &head)
                head += name + extra
                try out.write(contentsOf: head)
                try out.write(contentsOf: body)
                at += head.count + body.count
                put(0x0201_4b50, 4, to: &list)
                put(3 << 8 | 51, 2, to: &list)
                fields(to: &list)
                for (value, size) in [(0, 2), (0, 2), (0, 2), (mode << 16, 4), (start, 4)] { put(value, size, to: &list) }
                list += name + extra
                count += 1
            }
            work.step(Double(n + 1) / Double(files.count))
        }
        guard count < 65_535 else { throw ConvertTrouble("Locked ZIPs can hold 65,000 files") }
        let start = at
        var end = list
        for (value, size) in [(0x0605_4b50, 4), (0, 2), (0, 2), (count, 2), (count, 2), (list.count, 4), (start, 4), (0, 2)] { put(value, size, to: &end) }
        try out.write(contentsOf: end)
    }

    // MARK: Reading

    static func unpack(_ url: URL, password: String, into folder: URL, work: Work) throws {
        let index = try Index(url), root = folder.standardizedFileURL.path + "/"
        var total = 0
        for (n, entry) in index.entries.enumerated() {
            try work.check()
            // Nothing lands outside the folder, whatever its name says.
            let place = folder.appendingPathComponent(entry.name.replacingOccurrences(of: "\\", with: "/")).standardizedFileURL
            guard (place.path + "/").hasPrefix(root), !entry.name.contains("__MACOSX/") else { continue }
            if entry.name.hasSuffix("/") { try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true); continue }
            try autoreleasepool {
                guard entry.start + entry.packed <= index.data.count, entry.size < 4_000_000_000 else { throw MiniZip.Trouble.damaged }
                total += entry.size
                var body = index.data.subdata(in: entry.start..<(entry.start + entry.packed)), method = entry.method
                if entry.flags & 1 == 1 {
                    if method == 99 { (body, method) = try unlock(body, entry.extra, password) } else { body = try oldUnlock(body, entry, password) }
                }
                let data: Data
                switch method {
                case 0: data = body
                case 8: guard let whole = Deflate.unpack(body, size: entry.size) else { throw MiniZip.Trouble.damaged }; data = whole
                default: throw ConvertTrouble("The archive is packed in a way NotchIsland can't unlock")
                }
                try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: place)
                if entry.mode & 0o777 > 0 { try? FileManager.default.setAttributes([.posixPermissions: entry.mode & 0o777], ofItemAtPath: place.path) }
            }
            work.step(Double(n + 1) / Double(index.entries.count))
        }
    }

    static let wrong = "That isn't the password"

    // MARK: AES

    private static func keys(_ password: String, _ salt: Data, _ length: Int) -> (key: Data, sign: Data, check: Data) {
        var out = [UInt8](repeating: 0, count: length * 2 + 2)
        let words = Array(password.utf8).map { Int8(bitPattern: $0) }
        CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), words, words.count, [UInt8](salt), salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1000, &out, out.count)
        return (Data(out[0..<length]), Data(out[length..<(length * 2)]), Data(out[(length * 2)...]))
    }

    /// Counter mode with the counter's bytes the way round ZIP has them, which macOS doesn't offer.
    private static func crypt(_ data: Data, _ key: Data) throws -> Data {
        var out = data, counter = 1
        let chunk = 1 << 20
        for start in stride(from: 0, to: data.count, by: chunk) {
            let size = min(chunk, data.count - start), blocks = (size + 15) / 16
            var numbers = [UInt8](repeating: 0, count: blocks * 16), mask = [UInt8](repeating: 0, count: blocks * 16), moved = 0
            for b in 0..<blocks { for i in 0..<8 { numbers[b * 16 + i] = UInt8(truncatingIfNeeded: counter >> (8 * i)) }; counter += 1 }
            guard CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode), [UInt8](key), key.count, nil, numbers, numbers.count, &mask, mask.count, &moved) == kCCSuccess else { throw ConvertTrouble("The archive can't be locked") }
            out.withUnsafeMutableBytes { raw in let p = raw.bindMemory(to: UInt8.self); for i in 0..<size { p[start + i] ^= mask[i] } }
        }
        return out
    }

    private static func signature(_ data: Data, _ key: Data) -> Data {
        var out = [UInt8](repeating: 0, count: 20)
        data.withUnsafeBytes { CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA1), [UInt8](key), key.count, $0.baseAddress, data.count, &out) }
        return Data(out[0..<10])
    }

    static func lock(_ data: Data, _ password: String) throws -> Data {
        var salt = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, 16, &salt) == errSecSuccess else { throw ConvertTrouble("The archive can't be locked") }
        let keys = keys(password, Data(salt), 32), body = try crypt(data, keys.key)
        return Data(salt) + keys.check + body + signature(body, keys.sign)
    }

    private static func unlock(_ data: Data, _ extra: Data, _ password: String) throws -> (Data, Int) {
        let x = [UInt8](extra)
        var at = 0
        while at + 11 <= x.count, !(x[at] == 1 && x[at + 1] == 0x99) { at += 4 + Int(x[at + 2]) + Int(x[at + 3]) << 8 }
        guard at + 11 <= x.count, (1...3).contains(x[at + 8]) else { throw MiniZip.Trouble.damaged }
        let length = [16, 24, 32][Int(x[at + 8]) - 1], saltSize = length / 2, method = Int(x[at + 9]) | Int(x[at + 10]) << 8
        guard data.count >= saltSize + 12 else { throw MiniZip.Trouble.damaged }
        let keys = keys(password, data.prefix(saltSize), length), body = data.subdata(in: (data.startIndex + saltSize + 2)..<(data.endIndex - 10))
        guard data.subdata(in: (data.startIndex + saltSize)..<(data.startIndex + saltSize + 2)) == keys.check, signature(body, keys.sign) == data.suffix(10) else { throw ConvertTrouble(wrong) }
        return (try crypt(body, keys.key), method)
    }

    /// The lock of the nineties, still what Finder and Windows write.
    private static func oldUnlock(_ data: Data, _ entry: Entry, _ password: String) throws -> Data {
        var a: UInt32 = 0x1234_5678, b: UInt32 = 0x2345_6789, c: UInt32 = 0x3456_7890
        func turn(_ byte: UInt8) {
            a = CRC32.step(a, byte)
            b = (b &+ (a & 255)) &* 134_775_813 &+ 1
            c = CRC32.step(c, UInt8(b >> 24))
        }
        password.utf8.forEach(turn)
        guard data.count >= 12 else { throw MiniZip.Trouble.damaged }
        var out = [UInt8](data)
        for i in out.indices {
            let t = (c & 0xFFFF) | 2, mask = UInt8(truncatingIfNeeded: (t &* (t ^ 1)) >> 8)
            out[i] ^= mask
            turn(out[i])
        }
        // The last byte of the start tells whether the password is right.
        let check = entry.flags & 8 == 8 ? UInt8(truncatingIfNeeded: entry.time >> 8) : UInt8(entry.crc >> 24)
        guard out[11] == check else { throw ConvertTrouble(wrong) }
        return Data(out[12...])
    }
}
