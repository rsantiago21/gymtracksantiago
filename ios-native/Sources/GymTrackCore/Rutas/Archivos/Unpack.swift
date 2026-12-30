// Descomprimir .kmz, .zip y .gz (deflate) sin librerías de afuera.
import Foundation

enum Unpack {
    static let limit = 150 * 1024 * 1024
    private static let bad = RouteFileError("El archivo comprimido está dañado.")

    static func gzip(_ b: [UInt8]) throws -> [UInt8] {
        guard b.count > 18, b[2] == 8 else { throw bad }
        let flags = b[3]
        var i = 10
        if flags & 4 != 0 { i += 2 + Int(b[10]) + Int(b[11]) << 8 }
        for f in [UInt8(8), 16] where flags & f != 0 {          // nombre y comentario
            while i < b.count, b[i] != 0 { i += 1 }
            i += 1
        }
        if flags & 2 != 0 { i += 2 }
        guard i < b.count else { throw bad }
        return try inflate(b, i, b.count)
    }

    // El primer archivo de ruta que haya adentro, y su extensión.
    static func routeInZip(_ b: [UInt8]) throws -> ([UInt8], String) {
        func u16(_ i: Int) -> Int { i >= 0 && i + 2 <= b.count ? Int(b[i]) | Int(b[i + 1]) << 8 : 0 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        // El índice está al final, después de un comentario de hasta 64 KB.
        var e = b.count - 22
        while e >= 0, e > b.count - 66000, u32(e) != 0x06054B50 { e -= 1 }
        guard e >= 0, u32(e) == 0x06054B50 else { throw bad }
        var at = u32(e + 16), best: (rank: Int, at: Int, ext: String)?
        for _ in 0..<u16(e + 10) {
            guard u32(at) == 0x02014B50, at + 46 + u16(at + 28) <= b.count else { break }
            let name = String(decoding: b[(at + 46)..<(at + 46 + u16(at + 28))], as: UTF8.self).lowercased()
            let ext = (name as NSString).pathExtension
            if ["kml", "gpx", "fit"].contains(ext), !name.hasPrefix("__macosx") {
                let rank = name == "doc.kml" ? 0 : name.contains("/") ? 2 : 1
                if best == nil || rank < best!.rank { best = (rank, at, ext) }
            }
            at += 46 + u16(at + 28) + u16(at + 30) + u16(at + 32)
        }
        guard let c = best?.at, let ext = best?.ext else { throw RouteFileError("El archivo comprimido no trae ninguna ruta.") }
        let size = u32(c + 20), local = u32(c + 42), start = local + 30 + u16(local + 26) + u16(local + 28)
        guard u32(local) == 0x04034B50, start + size <= b.count, u16(c + 8) & 1 == 0 else { throw bad }
        switch u16(c + 10) {
        case 0: return (Array(b[start..<(start + size)]), ext)
        case 8: return (try inflate(b, start, start + size), ext)
        default: throw bad
        }
    }

    // ---------- Deflate (RFC 1951) ----------
    private struct Huffman {
        var count = [Int](repeating: 0, count: 16), symbol: [Int] = []
        init(_ lengths: ArraySlice<Int>) {
            for l in lengths { count[l] += 1 }
            var offs = [Int](repeating: 0, count: 16)
            for i in 1..<15 { offs[i + 1] = offs[i] + count[i] }
            symbol = [Int](repeating: 0, count: lengths.count)
            for (s, l) in lengths.enumerated() where l != 0 { symbol[offs[l]] = s; offs[l] += 1 }
        }
    }
    private static let lenBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let lenExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let distBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    private static let distExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    private static let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
    private static let fixedLen: Huffman = {
        let l: [Int] = (0..<288).map { (i: Int) -> Int in i < 144 ? 8 : i < 256 ? 9 : i < 280 ? 7 : 8 }
        return Huffman(l[...])
    }()
    private static let fixedDist = Huffman([Int](repeating: 5, count: 30)[...])

    static func inflate(_ src: [UInt8], _ from: Int, _ end: Int) throws -> [UInt8] {
        try src.withUnsafeBufferPointer { b in
            var out: [UInt8] = []
            out.reserveCapacity(min(limit, (end - from) * 6))
            var pos = from, bits = 0, held = 0
            func take(_ n: Int) throws -> Int {
                while held < n {
                    guard pos < end else { throw bad }
                    bits |= Int(b[pos]) << held; pos += 1; held += 8
                }
                let v = bits & ((1 << n) - 1)
                bits >>= n; held -= n
                return v
            }
            func decode(_ h: Huffman) throws -> Int {
                var code = 0, first = 0, index = 0
                for l in 1...15 {
                    code |= try take(1)
                    let c = h.count[l]
                    if code - c < first { return h.symbol[index + code - first] }
                    index += c; first = (first + c) << 1; code <<= 1
                }
                throw bad
            }
            var last = false
            while !last {
                last = try take(1) == 1
                let type = try take(2)
                if type == 0 {
                    bits = 0; held = 0
                    guard pos + 4 <= end else { throw bad }
                    let n = Int(b[pos]) | Int(b[pos + 1]) << 8
                    pos += 4
                    guard pos + n <= end, out.count + n <= limit else { throw bad }
                    out.append(contentsOf: b[pos..<(pos + n)]); pos += n
                    continue
                }
                var lens = fixedLen, dists = fixedDist
                if type == 2 {
                    let nl = try take(5) + 257, nd = try take(5) + 1, nc = try take(4) + 4
                    var l = [Int](repeating: 0, count: 19)
                    for i in 0..<nc { l[order[i]] = try take(3) }
                    let codes = Huffman(l[...])
                    var all: [Int] = []
                    while all.count < nl + nd {
                        let s = try decode(codes)
                        if s < 16 { all.append(s); continue }
                        guard s != 16 || !all.isEmpty else { throw bad }
                        let v = s == 16 ? all[all.count - 1] : 0
                        let n = s == 16 ? 3 + (try take(2)) : s == 17 ? 3 + (try take(3)) : 11 + (try take(7))
                        all += [Int](repeating: v, count: n)
                    }
                    guard all.count == nl + nd else { throw bad }
                    lens = Huffman(all[..<nl]); dists = Huffman(all[nl...])
                } else if type == 3 { throw bad }
                while true {
                    let s = try decode(lens)
                    if s < 256 { out.append(UInt8(s)); continue }
                    if s == 256 { break }
                    guard s - 257 < 29 else { throw bad }
                    let n = lenBase[s - 257] + (try take(lenExtra[s - 257]))
                    let ds = try decode(dists)
                    guard ds < 30 else { throw bad }
                    let d = distBase[ds] + (try take(distExtra[ds]))
                    guard d <= out.count, out.count + n <= limit else { throw bad }
                    for _ in 0..<n { out.append(out[out.count - d]) }
                }
            }
            return out
        }
    }
}
