import Compression
import Foundation

/// The compression inside ZIP, PNG and web fonts, done by macOS.
enum Deflate {
    /// Without a header, as in ZIP.
    static func pack(_ data: Data) -> Data? { run(data, COMPRESSION_ZLIB, encode: true, room: data.count + data.count / 100 + 1024) }
    static func unpack(_ data: Data, size: Int) -> Data? { size == 0 ? Data() : run(data, COMPRESSION_ZLIB, encode: false, room: size).flatMap { $0.count == size ? $0 : nil } }

    /// With zlib's two bytes in front and checksum behind, as in WOFF.
    static func zlib(_ data: Data) -> Data? {
        guard let body = pack(data) else { return nil }
        var a: UInt32 = 1, b: UInt32 = 0
        for byte in data { a = (a + UInt32(byte)) % 65521; b = (b + a) % 65521 }
        let sum = b << 16 | a
        return Data([0x78, 0x9C]) + body + Data([24, 16, 8, 0].map { UInt8(truncatingIfNeeded: sum >> $0) })
    }
    static func unzlib(_ data: Data, size: Int) -> Data? { data.count > 6 ? unpack(data.dropFirst(2).dropLast(4), size: size) : nil }

    static func brotli(_ data: Data) -> Data? { run(data, COMPRESSION_BROTLI, encode: true, room: data.count + data.count / 50 + 4096) }
    static func unbrotli(_ data: Data, size: Int) -> Data? { run(data, COMPRESSION_BROTLI, encode: false, room: size).flatMap { $0.count == size ? $0 : nil } }

    private static func run(_ data: Data, _ kind: compression_algorithm, encode: Bool, room: Int) -> Data? {
        guard !data.isEmpty, room > 0 else { return nil }
        var out = Data(count: room)
        let input = Data(data)
        let count = out.withUnsafeMutableBytes { (to: UnsafeMutableRawBufferPointer) -> Int in
            input.withUnsafeBytes { (from: UnsafeRawBufferPointer) -> Int in
                guard let to = to.bindMemory(to: UInt8.self).baseAddress, let from = from.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return encode ? compression_encode_buffer(to, room, from, input.count, nil, kind) : compression_decode_buffer(to, room, from, input.count, nil, kind)
            }
        }
        guard count > 0 else { return nil }
        return out.prefix(count)
    }
}
