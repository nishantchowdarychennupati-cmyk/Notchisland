import Foundation

/// Land as a grid of dots, 128 across and 56 down, from 80° north to 56° south. Made from Natural Earth's
/// public-domain coastlines.
enum WorldDots {
    static let columns = 128, rows = 56
    static let land: [(x: Int, y: Int)] = {
        var list: [(x: Int, y: Int)] = []
        for (y, row) in data.enumerated() {
            for (i, digit) in row.enumerated() {
                let value = digit.hexDigitValue ?? 0
                for bit in 0..<4 where value & (8 >> bit) != 0 { list.append((i * 4 + bit, y)) }
            }
        }
        return list
    }()

    static func latitude(_ y: Int) -> Double { 80 - (Double(y) + 0.5) / Double(rows) * 136 }
    static func longitude(_ x: Int) -> Double { (Double(x) + 0.5) / Double(columns) * 360 - 180 }

    private static let data = [
        "00000083f9ffff800f80000000000000",
        "00000649e1ffff80000000001f000000",
        "00000c02e00fff8000001807ff000000",
        "00000be6fc07ff00000010fffffdfc00",
        "07fffff76f07fe0003f807ffffffffff",
        "e7ffffffe3c7f00007ffffffffffffff",
        "03ffffffc387c0c01effffffffffffff",
        "07fffffe040380003dfffffffffffffc",
        "0383fffe0f0000003cfffffffffffa40",
        "00007fff07c000020dffffffffff81c0",
        "00003fffeff0000513ffffffffff8180",
        "00003fffeff00003ffffffffffffe000",
        "00001fffffd00000ffffffffffffe000",
        "00000fffff800001ffffffffffff8000",
        "00000fffffc00001ffc3bfffffff0000",
        "00000ffffe0000078bc19ffffffc2000",
        "00000ffffc000007057fdffffffc0000",
        "00000ffff8000007003fdfffffe44000",
        "000007fff8000003f007ffffffe5c000",
        "000003ffe0000007f90fffffffe20000",
        "000001ff6000000fffffffffffe00000",
        "000001f80000001fffffbfffffe00000",
        "000000780000001ffff7c7ffffe00000",
        "000000380000003ffffbf8ffff800000",
        "0000003c8000003ffffbf87e7c000000",
        "0000001f8000003ffffdf03c7c000000",
        "00000001c000003ffffdc0381e000000",
        "00000000c000003fffff00181e100000",
        "000000004740001fffffc01004000000",
        "000000001fe0001fffffc00810080000",
        "000000000ff8000f7fff800000400000",
        "000000000ffc00001fff800028c00000",
        "000000000ffc00001fff000019c00000",
        "000000001fff00001ffe000009a10000",
        "000000001fffc0000ffc00000c00e000",
        "000000001ffff0000ffc000000007000",
        "000000000ffff00007fc000000002800",
        "000000000fffe00007fc000000000000",
        "0000000007ffc0000ffc400000032000",
        "0000000003ffc0000ffcc000000fb000",
        "0000000001ffc0000ff8c000001ff000",
        "0000000001ffc00007f08000007ff800",
        "0000000001ff000007f9800000fffc00",
        "0000000001fe000007f0000000fffc00",
        "0000000001fe000003f00000007ffe00",
        "0000000001fc000003e00000007ffc00",
        "0000000003f8000003c000000070fc00",
        "0000000003f000000000000000007c00",
        "0000000003e000000000000000003802",
        "0000000003c000000000000000000002",
        "00000000038000000000000000000804",
        "00000000070000000000000000000018",
        "00000000070000000000000000000000",
        "00000000070000000000000000000000",
        "00000000060000000000000000000000",
        "00000000010000000000000000000000"
    ]
}
