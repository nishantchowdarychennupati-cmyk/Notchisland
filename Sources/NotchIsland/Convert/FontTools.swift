import Foundation

/// Fonts for computers (TTF, OTF) and for websites (WOFF, WOFF2, EOT), there and back, with every table as it was.
struct FontFile {
    struct Table { var tag: String; var data: Data }

    /// "\0\1\0\0", "true" for TrueType outlines, "OTTO" for PostScript ones.
    var flavour: Data
    var tables: [Table]

    var ending: String { flavour == Data("OTTO".utf8) ? "otf" : "ttf" }

    subscript(_ tag: String) -> Data? { tables.first { $0.tag == tag }?.data }

    /// One of its names, as Windows has them: 1 family, 2 style, 4 all of it, 5 version. Two bytes a letter, small end first.
    private func windowsName(_ id: Int) -> Data {
        guard let names = self["name"], names.count > 6 else { return Data() }
        let r = Reader(names), start = r.u16(4)
        for i in 0..<r.u16(2) {
            let at = 6 + i * 12, length = r.u16(at + 8), offset = start + r.u16(at + 10)
            guard r.u16(at) == 3, r.u16(at + 6) == id, offset + length <= names.count else { continue }
            var out = Data()
            for k in stride(from: 0, to: length - 1, by: 2) { out += [UInt8(r.u8(offset + k + 1)), UInt8(r.u8(offset + k))] }
            return out
        }
        return Data()
    }

    /// What it's called, for the files of a collection.
    var name: String? {
        guard let names = self["name"], names.count > 6 else { return nil }
        let r = Reader(names), count = r.u16(2), start = r.u16(4)
        var best: (Int, String)?
        for i in 0..<count {
            let at = 6 + i * 12, platform = r.u16(at), id = r.u16(at + 6), length = r.u16(at + 8), offset = start + r.u16(at + 10)
            guard id == 4 || id == 6, offset + length <= names.count else { continue }
            let raw = names.subdata(in: (names.startIndex + offset)..<(names.startIndex + offset + length)), text = platform == 1 ? String(data: raw, encoding: .macOSRoman) : String(data: raw, encoding: .utf16BigEndian)
            let rank = (id == 4 ? 2 : 0) + (platform == 3 && r.u16(at + 4) == 0x409 ? 1 : 0)
            if let text, !text.isEmpty, rank >= best?.0 ?? 0 { best = (rank, text) }
        }
        return best?.1
    }

    fileprivate struct Reader {
        let b: Data
        init(_ data: Data) { b = data.startIndex == 0 ? data : Data(data) }
        func u8(_ i: Int) -> Int { i >= 0 && i < b.count ? Int(b[i]) : 0 }
        func u16(_ i: Int) -> Int { u8(i) << 8 | u8(i + 1) }
        func u32(_ i: Int) -> Int { u16(i) << 16 | u16(i + 2) }
        func i16(_ i: Int) -> Int { Int(Int16(truncatingIfNeeded: u16(i))) }
    }

    private static func big(_ value: Int, _ size: Int) -> Data { Data((0..<size).map { UInt8(truncatingIfNeeded: value >> (8 * (size - 1 - $0))) }) }
    private static let broken = Tree.Trouble(words: "The font is damaged")

    // MARK: Reading

    /// Every font in the file: a collection (.ttc) has several.
    static func read(_ data: Data) throws -> [FontFile] {
        let data = Data(data), r = Reader(data), mark = data.prefix(4)
        switch String(decoding: mark, as: UTF8.self) {
        case "wOFF": return [try woff(data, r)]
        case "wOF2": return [try WOFF2.read(data)]
        case "ttcf": return try (0..<min(r.u32(8), 256)).map { try plain(data, r, at: r.u32(12 + $0 * 4)) }
        case _ where data.count > 82 && data[34] == 0x4C && data[35] == 0x50 && data[8] <= 2 && data[9] == 0:
            // Internet Explorer's: a desktop font behind a head of its own.
            func small(_ at: Int) -> Int { r.u8(at) | r.u8(at + 1) << 8 | r.u8(at + 2) << 16 | r.u8(at + 3) << 24 }
            let length = small(4), flags = small(12)
            guard flags & 4 == 0 else { throw Tree.Trouble(words: "This EOT font is packed in a way only Internet Explorer knows") }
            guard length > 12, length <= data.count else { throw broken }
            let inside = data.suffix(length)
            return try read(flags & 0x1000_0000 == 0 ? Data(inside) : Data(inside.map { $0 ^ 0x50 }))
        default:
            guard mark == Data([0, 1, 0, 0]) || ["OTTO", "true", "typ1"].contains(String(decoding: mark, as: UTF8.self)) else { throw Tree.Trouble(words: "It isn't a font") }
            return [try plain(data, r, at: 0)]
        }
    }

    private static func plain(_ data: Data, _ r: Reader, at start: Int) throws -> FontFile {
        guard start + 12 <= data.count else { throw broken }
        var font = FontFile(flavour: data.subdata(in: start..<(start + 4)), tables: [])
        for i in 0..<r.u16(start + 4) {
            let at = start + 12 + i * 16, offset = r.u32(at + 8), length = r.u32(at + 12)
            guard at + 16 <= data.count, offset + length <= data.count else { throw broken }
            font.tables.append(Table(tag: String(decoding: data[at..<(at + 4)], as: UTF8.self), data: data.subdata(in: offset..<(offset + length))))
        }
        return font
    }

    private static func woff(_ data: Data, _ r: Reader) throws -> FontFile {
        var font = FontFile(flavour: data.subdata(in: 4..<8), tables: [])
        for i in 0..<r.u16(12) {
            let at = 44 + i * 20, offset = r.u32(at + 4), packed = r.u32(at + 8), size = r.u32(at + 12)
            guard at + 20 <= data.count, offset + packed <= data.count, size < 60_000_000 else { throw broken }
            let body = data.subdata(in: offset..<(offset + packed))
            guard let whole = packed == size ? body : Deflate.unzlib(body, size: size) else { throw broken }
            font.tables.append(Table(tag: String(decoding: data[at..<(at + 4)], as: UTF8.self), data: whole))
        }
        return font
    }

    // MARK: Writing

    static func checksum(_ data: Data) -> Int {
        var sum: UInt32 = 0, word: UInt32 = 0, n = 0
        for byte in data { word = word << 8 | UInt32(byte); n += 1; if n == 4 { sum = sum &+ word; (word, n) = (0, 0) } }
        if n > 0 { sum = sum &+ word << UInt32(8 * (4 - n)) }
        return Int(sum)
    }

    /// As a computer wants it: tables sorted by name, checksums right.
    func desktop() -> Data {
        let sorted = tables.sorted { $0.tag < $1.tag }.map { table -> Table in
            guard table.tag == "head", table.data.count >= 12 else { return table }
            // (The checksum of it all goes in here, and counts as zero until then.)
            var head = Data(table.data)
            head.replaceSubrange(8..<12, with: Data(count: 4))
            return Table(tag: "head", data: head)
        }
        var power = 1, exponent = 0
        while power * 2 <= sorted.count { power *= 2; exponent += 1 }
        var list = flavour, body = Data(), at = 12 + sorted.count * 16, headAt: Int?
        for value in [sorted.count, power * 16, exponent, sorted.count * 16 - power * 16] { list += Self.big(value, 2) }
        for table in sorted {
            list += table.tag.utf8.prefix(4)
            for value in [Self.checksum(table.data), at + body.count, table.data.count] { list += Self.big(value, 4) }
            if table.tag == "head" { headAt = at + body.count }
            body += table.data
            while body.count % 4 != 0 { body.append(0) }
        }
        var out = list + body
        at = out.count
        if let headAt { out.replaceSubrange((headAt + 8)..<(headAt + 12), with: Self.big(0xB1B0_AFBA &- Self.checksum(out) & 0xFFFF_FFFF, 4)) }
        return out
    }

    func woff() -> Data {
        // The checksums are those of the desktop font, which this one becomes again.
        let whole = desktop(), r = Reader(whole), count = r.u16(4)
        var list = Data(), body = Data(), start = 44 + count * 20
        while start % 4 != 0 { start += 1 }
        for i in 0..<count {
            let at = 12 + i * 16, offset = r.u32(at + 8), size = r.u32(at + 12), data = whole.subdata(in: offset..<(offset + size)), small = Deflate.zlib(data).flatMap { $0.count < size ? $0 : nil } ?? data
            list += whole[at..<(at + 4)]
            for value in [start + body.count, small.count, size] { list += Self.big(value, 4) }
            list += whole[(at + 4)..<(at + 8)]
            body += small
            while body.count % 4 != 0 { body.append(0) }
        }
        var out = Data("wOFF".utf8) + flavour
        out += Self.big(start + body.count, 4) + Self.big(count, 2) + Data(count: 2)
        out += Self.big(whole.count, 4) + Data([0, 1, 0, 0]) + Data(count: 20)
        return out + list + body
    }

    func woff2() -> Data? { WOFF2.write(self) }

    /// For Internet Explorer 6 to 11 (Embedded OpenType, as Microsoft gave it to the W3C).
    func eot() -> Data {
        let font = desktop(), look = Reader(self["OS/2"] ?? Data()), head = Reader(Data(font))
        func small(_ value: Int, _ size: Int) -> Data { Data((0..<size).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }) }
        var sum = 0
        for i in 0..<head.u16(4) where head.u32(12 + i * 16) == 0x6865_6164 { sum = head.u32(head.u32(12 + i * 16 + 8) + 8) }
        var rest = small(font.count, 4) + small(0x0002_0001, 4) + small(0, 4)
        rest += Data((0..<10).map { UInt8(look.u8(32 + $0)) }) + [1, look.u16(62) & 1 == 1 ? 1 : 0]
        rest += small(look.u16(4), 4) + small(look.u16(8), 2) + small(0x504C, 2)
        for at in [42, 46, 50, 54, 78, 82] { rest += small(look.u32(at), 4) }
        rest += small(sum, 4) + Data(count: 16)
        for id in [1, 2, 5, 4] { let name = windowsName(id); rest += Data(count: 2) + small(name.count, 2) + name }
        rest += Data(count: 4) + font  // (No list of websites it's meant for.)
        return small(rest.count + 4, 4) + rest
    }

    // MARK: WOFF2

    /// Everything in one go with Brotli, and outlines taken apart so that they pack better.
    private enum WOFF2 {
        static let tags = "cmap head hhea hmtx maxp name OS/2 post cvt  fpgm glyf loca prep CFF  VORG EBDT EBLC gasp hdmx kern LTSH PCLT VDMX vhea vmtx BASE GDEF GPOS GSUB EBSC JSTF MATH CBDT CBLC COLR CPAL SVG  sbix acnt avar bdat bloc bsln cvar fdsc feat fmtx fvar gvar hsty just lcar mort morx opbd prop trak Zapf Silf Glat Gloc Feat Sill"
        static let known: [String] = stride(from: 0, to: tags.utf8.count, by: 5).map { String(tags.dropFirst($0).prefix(4)) }

        // MARK: Writing

        static func number(_ value: Int) -> Data {
            var out = [UInt8(value & 127)], rest = value >> 7
            while rest > 0 { out.insert(UInt8(rest & 127) | 128, at: 0); rest >>= 7 }
            return Data(out)
        }

        static func write(_ font: FontFile) -> Data? {
            // (loca has to follow glyf.)
            var tables = font.tables.sorted { $0.tag < $1.tag }.filter { $0.tag != "DSIG" }
            if let loca = tables.firstIndex(where: { $0.tag == "loca" }), let glyf = tables.firstIndex(where: { $0.tag == "glyf" }) { let table = tables.remove(at: loca); tables.insert(table, at: (glyf < loca ? glyf : glyf - 1) + 1) }
            var list = Data(), body = Data()
            let apart = takenApart(font)
            for table in tables {
                let place = known.firstIndex(of: table.tag) ?? 63, isOutline = table.tag == "glyf" || table.tag == "loca"
                // Outlines are taken apart ("0") or as they are ("3"). For all others "0" is as they are.
                list.append(UInt8(place | (isOutline && apart == nil ? 3 << 6 : 0)))
                if place == 63 { list += Data(table.tag.utf8.prefix(4)) }
                list += number(table.data.count)
                var data = table.data
                if isOutline, let apart { data = table.tag == "glyf" ? apart : Data(); list += number(data.count) }
                // (A bit in "head" says that the outlines were written anew.)
                if table.tag == "head", apart != nil, data.count > 18 { data = Data(data); data[16] |= 8 }
                body += data
            }
            guard let packed = Deflate.brotli(body) else { return nil }
            let size = 12 + tables.count * 16 + tables.reduce(0) { $0 + ($1.data.count + 3) / 4 * 4 }
            var out = Data("wOF2".utf8) + font.flavour, length = 48 + list.count + packed.count
            while length % 4 != 0 { length += 1 }
            out += big(length, 4) + big(tables.count, 2) + Data(count: 2)
            out += big(size, 4) + big(packed.count, 4) + Data([0, 1, 0, 0]) + Data(count: 20)
            out += list + packed
            return out + Data(count: length - out.count)
        }

        /// The outlines in seven streams, each of one kind of number: that packs a good deal better. Nil when something about
        /// them is unusual.
        static func takenApart(_ font: FontFile) -> Data? {
            guard let glyf = font["glyf"], let loca = font["loca"], let head = font["head"], let maxp = font["maxp"], head.count >= 54 else { return nil }
            let g = Reader(glyf), l = Reader(loca), count = Reader(maxp).u16(4), isLong = Reader(head).u16(50) == 1
            guard count > 0, loca.count >= (count + 1) * (isLong ? 4 : 2) else { return nil }
            var contours = Data(), points = Data(), flags = Data(), glyphs = Data(), parts = Data(), boxes = Data(), programs = Data(), hasBox = Data(count: (count + 31) / 32 * 4), overlap = Data(count: (count + 7) / 8), overlaps = false
            func short(_ v: Int, to data: inout Data) {
                switch v {
                case 0..<253: data.append(UInt8(v))
                case 253..<506: data += [255, UInt8(v - 253)]
                case 506..<762: data += [254, UInt8(v - 506)]
                default: data.append(253); data += big(v, 2)
                }
            }
            for i in 0..<count {
                let start = isLong ? l.u32(i * 4) : l.u16(i * 2) * 2, end = isLong ? l.u32(i * 4 + 4) : l.u16(i * 2 + 2) * 2
                guard start <= end, end <= glyf.count else { return nil }
                if end - start < 10 { contours += big(0, 2); continue }
                let n = g.i16(start)
                if n == 0 { contours += big(0, 2); continue }
                contours += big(n, 2)
                var at = start + 10
                if n < 0 {
                    var more = true, hasProgram = false
                    while more {
                        guard at + 4 <= end else { return nil }
                        let f = g.u16(at)
                        at += 4 + (f & 1 != 0 ? 4 : 2) + (f & 8 != 0 ? 2 : f & 0x40 != 0 ? 4 : f & 0x80 != 0 ? 8 : 0)
                        if f & 0x100 != 0 { hasProgram = true }
                        more = f & 0x20 != 0
                    }
                    guard at <= end else { return nil }
                    parts += g.b[(start + 10)..<at]
                    if hasProgram {
                        let length = g.u16(at)
                        guard at + 2 + length <= end else { return nil }
                        short(length, to: &glyphs)
                        programs += g.b[(at + 2)..<(at + 2 + length)]
                    }
                    hasBox[i >> 3] |= 0x80 >> UInt8(i & 7)
                    boxes += g.b[(start + 2)..<(start + 10)]
                    continue
                }
                var total = 0
                for c in 0..<n { let last = g.u16(at + c * 2) + 1; guard last > total || (c == 0 && last >= 1) else { return nil }; short(last - total, to: &points); total = last }
                at += n * 2
                let length = g.u16(at), program = at + 2
                at = program + length
                guard at <= end, total < 65_536 else { return nil }
                var marks: [Int] = []
                while marks.count < total {
                    guard at < end else { return nil }
                    let f = g.u8(at)
                    at += 1
                    marks.append(f)
                    if f & 8 != 0 { let again = g.u8(at); at += 1; for _ in 0..<again { marks.append(f) } }
                }
                guard marks.count == total else { return nil }
                if marks[0] & 0x40 != 0 { overlap[i >> 3] |= 0x80 >> UInt8(i & 7); overlaps = true }
                func steps(_ small: Int, _ same: Int) -> [Int] {
                    marks.map { f in
                        if f & small != 0 { at += 1; return f & same != 0 ? g.u8(at - 1) : -g.u8(at - 1) }
                        if f & same != 0 { return 0 }
                        at += 2
                        return g.i16(at - 2)
                    }
                }
                let across = steps(2, 0x10), up = steps(4, 0x20)
                guard at <= end else { return nil }
                var x = 0, y = 0, box = [Int.max, Int.max, Int.min, Int.min]
                for p in 0..<total {
                    let dx = across[p], dy = up[p], ax = abs(dx), ay = abs(dy), on = marks[p] & 1 != 0 ? 0 : 128, sx = dx < 0 ? 0 : 1, sy = dy < 0 ? 0 : 1, both = sx + 2 * sy
                    x += dx
                    y += dy
                    box = [min(box[0], x), min(box[1], y), max(box[2], x), max(box[3], y)]
                    if dx == 0, ay < 1280 { flags.append(UInt8(on + (ay & 0xF00) >> 7 + sy)); glyphs.append(UInt8(ay & 255)) } else if dy == 0, ax < 1280 { flags.append(UInt8(on + 10 + (ax & 0xF00) >> 7 + sx)); glyphs.append(UInt8(ax & 255)) } else if ax < 65, ay < 65 {
                        let wide = (ax - 1) & 0x30, tall = ((ay - 1) & 0x30) >> 2
                        flags.append(UInt8(on + 20 + wide + tall + both))
                        glyphs.append(UInt8(((ax - 1) & 15) << 4 | (ay - 1) & 15))
                    } else if ax < 769, ay < 769 {
                        let wide = ((ax - 1) & 0x300) >> 8, tall = ((ay - 1) & 0x300) >> 6
                        flags.append(UInt8(on + 84 + 12 * wide + tall + both))
                        glyphs += [UInt8((ax - 1) & 255), UInt8((ay - 1) & 255)]
                    } else if ax < 4096, ay < 4096 {
                        flags.append(UInt8(on + 120 + both))
                        glyphs += [UInt8(ax >> 4), UInt8((ax & 15) << 4 | ay >> 8), UInt8(ay & 255)]
                    } else {
                        flags.append(UInt8(on + 124 + both))
                        glyphs += big(ax, 2) + big(ay, 2)
                    }
                }
                short(length, to: &glyphs)
                programs += g.b[program..<(program + length)]
                // The box can be worked out from the points. It's only written when it's another one.
                if (0..<4).contains(where: { g.i16(start + 2 + $0 * 2) != box[$0] }) { hasBox[i >> 3] |= 0x80 >> UInt8(i & 7); boxes += g.b[(start + 2)..<(start + 10)] }
            }
            var out = big(0, 2) + big(overlaps ? 1 : 0, 2) + big(count, 2) + big(isLong ? 1 : 0, 2)
            for part in [contours, points, flags, glyphs, parts, hasBox + boxes, programs] { out += big(part.count, 4) }
            out += contours + points + flags
            out += glyphs + parts + hasBox
            return out + boxes + programs + (overlaps ? overlap : Data())
        }

        // MARK: Reading

        struct Stream {
            let r: Reader
            var at = 0
            init(_ data: Data) { r = Reader(data) }
            var isOver: Bool { at > r.b.count }
            mutating func u8() -> Int { defer { at += 1 }; return r.u8(at) }
            mutating func u16() -> Int { defer { at += 2 }; return r.u16(at) }
            mutating func u32() -> Int { defer { at += 4 }; return r.u32(at) }
            mutating func base128() throws -> Int {
                var value = 0
                for i in 0..<5 {
                    let byte = u8()
                    if i == 0, byte == 0x80 { throw broken }
                    value = value << 7 | byte & 127
                    if byte & 128 == 0 { return value }
                }
                throw broken
            }
            /// "255UInt16": small numbers in one byte.
            mutating func short() -> Int { let code = u8(); switch code { case 253: return u16(); case 255: return u8() + 253; case 254: return u8() + 506; default: return code } }
            mutating func bytes(_ count: Int) throws -> Data { guard count >= 0, at + count <= r.b.count else { throw broken }; defer { at += count }; return r.b.subdata(in: at..<(at + count)) }
        }

        static func read(_ data: Data) throws -> FontFile {
            var s = Stream(data)
            s.at = 4
            let flavour = try s.bytes(4)
            guard String(decoding: flavour, as: UTF8.self) != "ttcf" else { throw Tree.Trouble(words: "Collections packed as WOFF2 can't be read") }
            _ = s.u32()
            let count = s.u16()
            _ = s.u16(); _ = s.u32()
            let packed = s.u32()
            s.at = 48
            var list: [(tag: String, size: Int, isChanged: Bool)] = [], total = 0
            for _ in 0..<count {
                let flags = s.u8(), tag = flags & 63 == 63 ? String(decoding: try s.bytes(4), as: UTF8.self) : known[flags & 63], version = flags >> 6, size = try s.base128()
                let isChanged = tag == "glyf" || tag == "loca" ? version == 0 : version != 0, length = isChanged ? try s.base128() : size
                list.append((tag, length, isChanged))
                total += length
            }
            guard total < 120_000_000, let body = Deflate.unbrotli(try s.bytes(packed), size: total) else { throw broken }
            var font = FontFile(flavour: flavour, tables: []), at = 0, changed: [String: Data] = [:]
            for table in list {
                let part = body.subdata(in: at..<(at + table.size))
                at += table.size
                if table.isChanged { changed[table.tag] = part }
                font.tables.append(Table(tag: table.tag, data: table.isChanged ? Data() : part))
            }
            func set(_ tag: String, _ data: Data) { if let i = font.tables.firstIndex(where: { $0.tag == tag }) { font.tables[i].data = data } }
            var lefts: [Int] = []
            if let glyf = changed["glyf"] {
                let (outlines, places, isLong, starts) = try outlines(glyf)
                set("glyf", outlines)
                set("loca", places)
                lefts = starts
                // How the places are written is said in "head".
                if var head = font["head"], head.count >= 52 { head = Data(head); head[50] = 0; head[51] = isLong ? 1 : 0; set("head", head) }
            }
            if let widths = changed["hmtx"], let hhea = font["hhea"], let maxp = font["maxp"] {
                var w = Stream(widths)
                let flags = w.u8(), count = Reader(hhea).u16(34), glyphs = Reader(maxp).u16(4)
                guard count > 0, count <= glyphs, lefts.count >= glyphs else { throw broken }
                let advances = (0..<count).map { _ in w.u16() }, first = (0..<count).map { flags & 1 == 0 ? w.u16() : lefts[$0] }, rest = (count..<glyphs).map { flags & 2 == 0 ? w.u16() : lefts[$0] }
                var out = Data()
                for i in 0..<count { out += big(advances[i], 2) + big(first[i], 2) }
                for left in rest { out += big(left, 2) }
                set("hmtx", out)
            }
            return font
        }

        /// Puts the outlines together again from their seven streams.
        private static func outlines(_ data: Data) throws -> (Data, Data, Bool, [Int]) {
            var s = Stream(data)
            _ = s.u16()
            let options = s.u16(), count = s.u16(), isLong = s.u16() == 1, sizes = (0..<7).map { _ in s.u32() }
            var parts: [Stream] = []
            // (The boxes come with a bit for every glyph in front.)
            for (i, size) in sizes.enumerated() { _ = i; parts.append(Stream(try s.bytes(size))) }
            let bits = (count + 31) / 32 * 4, hasBox = try parts[5].bytes(bits), overlap = options & 1 == 1 ? try s.bytes((count + 7) >> 3) : Data()
            var out = Data(), places = Data(), lefts: [Int] = []
            func note(_ place: Int) { places += isLong ? big(place, 4) : big(place / 2, 2) }
            for glyph in 0..<count {
                note(out.count)
                let contours = Int(Int16(truncatingIfNeeded: parts[0].u16())), box = hasBox[glyph >> 3] & (0x80 >> UInt8(glyph & 7)) != 0
                if contours == 0 { lefts.append(0); continue }
                if contours < 0 {
                    // Made of other glyphs.
                    let start = parts[4].at
                    var more = true, hasProgram = false
                    while more {
                        let flags = parts[4].u16()
                        guard !parts[4].isOver else { throw broken }
                        parts[4].at += 2 + (flags & 1 != 0 ? 4 : 2) + (flags & 8 != 0 ? 2 : flags & 0x40 != 0 ? 4 : flags & 0x80 != 0 ? 8 : 0)
                        if flags & 0x100 != 0 { hasProgram = true }
                        more = flags & 0x20 != 0
                    }
                    let end = parts[4].at
                    parts[4].at = start
                    let body = try parts[4].bytes(end - start), frame = try parts[5].bytes(8)
                    lefts.append(Reader(frame).i16(0))
                    out += big(contours, 2) + frame + body
                    if hasProgram { let length = parts[3].short(); out += big(length, 2) + (try parts[6].bytes(length)) }
                } else {
                    var ends: [Int] = [], total = 0
                    for _ in 0..<contours { total += parts[1].short(); ends.append(total - 1) }
                    guard total < 100_000, !parts[1].isOver else { throw broken }
                    var xs = [Int](repeating: 0, count: total), ys = xs, on = [Bool](repeating: false, count: total), x = 0, y = 0
                    for i in 0..<total {
                        let raw = parts[2].u8(), flag = raw & 127
                        func sign(_ flag: Int, _ value: Int) -> Int { flag & 1 != 0 ? value : -value }
                        let dx: Int, dy: Int
                        switch flag {
                        case 0..<10: dx = 0; dy = sign(flag, (flag & 14) << 7 + parts[3].u8())
                        case 10..<20: dx = sign(flag, ((flag - 10) & 14) << 7 + parts[3].u8()); dy = 0
                        case 20..<84: let a = flag - 20, b = parts[3].u8(); dx = sign(flag, 1 + (a & 0x30) + b >> 4); dy = sign(flag >> 1, 1 + (a & 0x0C) << 2 + b & 0x0F)
                        case 84..<120: let a = flag - 84, b = parts[3].u8(), c = parts[3].u8(); dx = sign(flag, 1 + (a / 12) << 8 + b); dy = sign(flag >> 1, 1 + ((a % 12) >> 2) << 8 + c)
                        case 120..<124: let a = parts[3].u8(), b = parts[3].u8(), c = parts[3].u8(); dx = sign(flag, a << 4 + b >> 4); dy = sign(flag >> 1, (b & 0x0F) << 8 + c)
                        default: let a = parts[3].u8(), b = parts[3].u8(), c = parts[3].u8(), d = parts[3].u8(); dx = sign(flag, a << 8 + b); dy = sign(flag >> 1, c << 8 + d)
                        }
                        x += dx
                        y += dy
                        (xs[i], ys[i], on[i]) = (x, y, raw & 128 == 0)
                    }
                    let length = parts[3].short(), program = try parts[6].bytes(length)
                    guard !parts[3].isOver, !parts[2].isOver else { throw broken }
                    let frame = box ? try parts[5].bytes(8) : big(xs.min() ?? 0, 2) + big(ys.min() ?? 0, 2) + big(xs.max() ?? 0, 2) + big(ys.max() ?? 0, 2)
                    lefts.append(Reader(frame).i16(0))
                    out += big(contours, 2) + frame
                    for end in ends { out += big(end, 2) }
                    out += big(length, 2) + program
                    // Points as TrueType keeps them: flags with repeats, then the steps across, then the steps up.
                    var flags: [UInt8] = [], across = Data(), up = Data(), lastX = 0, lastY = 0
                    for i in 0..<total {
                        let dx = xs[i] - lastX, dy = ys[i] - lastY
                        var flag: UInt8 = on[i] ? 1 : 0
                        if i == 0, glyph >> 3 < overlap.count, overlap[glyph >> 3] & (0x80 >> UInt8(glyph & 7)) != 0 { flag |= 0x40 }
                        if dx == 0 { flag |= 0x10 } else if abs(dx) < 256 { flag |= 2 | (dx > 0 ? 0x10 : 0); across.append(UInt8(abs(dx))) } else { across += big(dx, 2) }
                        if dy == 0 { flag |= 0x20 } else if abs(dy) < 256 { flag |= 4 | (dy > 0 ? 0x20 : 0); up.append(UInt8(abs(dy))) } else { up += big(dy, 2) }
                        flags.append(flag)
                        (lastX, lastY) = (xs[i], ys[i])
                    }
                    var i = 0
                    while i < flags.count {
                        var n = 0
                        while i + n + 1 < flags.count, flags[i + n + 1] == flags[i], n < 255 { n += 1 }
                        if n > 0 { out.append(flags[i] | 8); out.append(UInt8(n)) } else { out.append(flags[i]) }
                        i += n + 1
                    }
                    out += across + up
                }
                while out.count % 4 != 0 { out.append(0) }
            }
            note(out.count)
            return (out, places, isLong, lefts)
        }
    }
}
