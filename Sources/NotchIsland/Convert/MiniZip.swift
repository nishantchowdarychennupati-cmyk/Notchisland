import Foundation

/// Just enough of the ZIP format for Office files and e-books, which are ZIP archives full of XML.
/// (Archives you drop are handled by macOS's own `tar`, see `ArchiveTools`.)
enum MiniZip {
    struct Entry {
        var name: String
        var data: Data
        /// E-books want their first file as it is.
        var isStored = false
    }

    enum Trouble: LocalizedError {
        case notAZip, damaged, locked, tooBig
        var errorDescription: String? {
            switch self {
            case .notAZip, .damaged: return "The file is damaged"
            case .locked: return "The file is locked with a password"
            case .tooBig: return "The file is too big when unpacked"
            }
        }
    }

    // MARK: Reading

    /// The files inside whose names are wanted. `limit`: a small archive can unpack to something enormous.
    static func read(_ zip: Data, limit: Int = 400_000_000, where wanted: (String) -> Bool = { _ in true }) throws -> [String: Data] {
        let bytes = [UInt8](zip), count = bytes.count
        func u16(_ i: Int) -> Int { i + 1 < count ? Int(bytes[i]) | Int(bytes[i + 1]) << 8 : 0 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        // The list of contents is at the end, behind a comment of up to 64 KB.
        guard count >= 22 else { throw Trouble.notAZip }
        var end = count - 22
        while end >= 0, end > count - 22 - 65_536, u32(end) != 0x0605_4b50 { end -= 1 }
        guard end >= 0, u32(end) == 0x0605_4b50 else { throw Trouble.notAZip }
        var at = u32(end + 16), found: [String: Data] = [:], total = 0
        for _ in 0..<u16(end + 10) {
            guard at + 46 <= count, u32(at) == 0x0201_4b50 else { throw Trouble.damaged }
            let flags = u16(at + 8), method = u16(at + 10), packed = u32(at + 20), size = u32(at + 24), nameLength = u16(at + 28), local = u32(at + 42)
            guard at + 46 + nameLength <= count else { throw Trouble.damaged }
            let name = String(decoding: bytes[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            at += 46 + nameLength + u16(at + 30) + u16(at + 32)
            guard !name.hasSuffix("/"), wanted(name) else { continue }
            guard flags & 1 == 0 else { throw Trouble.locked }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard u32(local) == 0x0403_4b50, start + packed <= count else { throw Trouble.damaged }
            total += size
            guard total <= limit else { throw Trouble.tooBig }
            let body = Data(bytes[start..<(start + packed)])
            switch method {
            case 0: found[name] = body
            case 8:
                guard let data = Deflate.unpack(body, size: size) else { throw Trouble.damaged }
                found[name] = data
            default: throw Trouble.damaged
            }
        }
        return found
    }

    // MARK: Writing

    static func write(_ entries: [Entry]) -> Data {
        var out = Data(), list = Data()
        func put(_ value: Int, _ size: Int, to data: inout Data) { for i in 0..<size { data.append(UInt8(truncatingIfNeeded: value >> (8 * i))) } }
        let (time, day) = dosTime(Date())
        for entry in entries {
            let name = Data(entry.name.utf8), crc = Int(CRC32.of(entry.data)), packed = entry.isStored || Self.isPacked(entry.name) ? nil : Deflate.pack(entry.data)
            let isPacked = packed.map { $0.count < entry.data.count } ?? false, body = isPacked ? packed! : entry.data, start = out.count
            func fields(to data: inout Data) {
                for (value, size) in [(20, 2), (0x0800, 2), (isPacked ? 8 : 0, 2), (time, 2), (day, 2), (crc, 4), (body.count, 4), (entry.data.count, 4), (name.count, 2), (0, 2)] { put(value, size, to: &data) }
            }
            put(0x0403_4b50, 4, to: &out)
            fields(to: &out)
            out.append(name)
            out.append(body)
            put(0x0201_4b50, 4, to: &list)
            put(20, 2, to: &list)
            fields(to: &list)
            for (value, size) in [(0, 2), (0, 2), (0, 2), (0, 4), (start, 4)] { put(value, size, to: &list) }
            list.append(name)
        }
        let start = out.count
        out.append(list)
        for (value, size) in [(0x0605_4b50, 4), (0, 2), (0, 2), (entries.count, 2), (entries.count, 2), (list.count, 4), (start, 4), (0, 2)] { put(value, size, to: &out) }
        return out
    }

    /// Pictures and films don't get any smaller.
    private static func isPacked(_ name: String) -> Bool { ["jpg", "jpeg", "png", "gif", "mp4", "m4a", "mp3", "webp", "heic", "zip", "woff2"].contains((name as NSString).pathExtension.lowercased()) }

    private static func dosTime(_ date: Date) -> (Int, Int) {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return ((c.hour ?? 0) << 11 | (c.minute ?? 0) << 5 | (c.second ?? 0) / 2, max((c.year ?? 1980) - 1980, 0) << 9 | (c.month ?? 1) << 5 | (c.day ?? 1))
    }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 } }

    static func step(_ c: UInt32, _ byte: UInt8) -> UInt32 { table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }

    static func of(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in for byte in bytes { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) } }
        return c ^ 0xFFFF_FFFF
    }
}
