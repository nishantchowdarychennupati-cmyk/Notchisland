import Foundation
/// On Linux, in place of macOS's Compression framework: the same container, with nothing made smaller inside.
/// (What macOS's own makes and reads is tried on a real Mac: see HANDOFF.md.)
enum Deflate {
    static func pack(_ data: Data) -> Data? {
        var out = Data(), rest = data[...]
        repeat {
            let part = rest.prefix(65_535), n = part.count
            rest = rest.dropFirst(n)
            out += [rest.isEmpty ? 1 : 0, UInt8(n & 255), UInt8(n >> 8), UInt8(~n & 255), UInt8((~n >> 8) & 255)]
            out += part
        } while !rest.isEmpty
        return out
    }
    static func unpack(_ data: Data, size: Int) -> Data? {
        let b = [UInt8](data); var out = Data(), at = 0
        while at + 5 <= b.count { let n = Int(b[at + 1]) | Int(b[at + 2]) << 8, isLast = b[at] == 1; guard b[at] < 2, at + 5 + n <= b.count else { return nil }; out += b[(at + 5)..<(at + 5 + n)]; at += 5 + n; if isLast { break } }
        return out.count == size ? out : nil
    }
    static func zlib(_ data: Data) -> Data? { nil }
    static func unzlib(_ data: Data, size: Int) -> Data? { nil }
    static func brotli(_ data: Data) -> Data? { nil }
    static func unbrotli(_ data: Data, size: Int) -> Data? { nil }
}
