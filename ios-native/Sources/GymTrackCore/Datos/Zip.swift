// Escribir y leer un .zip, igual que js/core/zip.js. Al escribir no comprime:
// lo que pesa son fotos, que ya vienen comprimidas.
import Foundation

public enum Zip {
    private static let table: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
    }
    public static func crc32(_ bytes: some Sequence<UInt8>) -> UInt32 {
        ~bytes.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }

    public static func pack(_ files: [(name: String, data: Data)], now: Date = Date()) -> Data {
        var out = Data(), index = Data()
        func le(_ d: inout Data, _ v: Int, _ n: Int) { for i in 0..<n { d.append(UInt8(truncatingIfNeeded: v >> (8 * i))) } }
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        let time = c.hour! << 11 | c.minute! << 5 | c.second! >> 1, day = max(0, c.year! - 1980) << 9 | c.month! << 5 | c.day!
        for f in files {
            let name = Data(f.name.utf8), at = out.count
            var common = Data()
            le(&common, 20, 2); le(&common, 0x0800, 2); le(&common, 0, 2); le(&common, time, 2); le(&common, day, 2)
            le(&common, Int(crc32(f.data)), 4); le(&common, f.data.count, 4); le(&common, f.data.count, 4); le(&common, name.count, 2); le(&common, 0, 2)
            le(&out, 0x04034B50, 4); out.append(common); out.append(name); out.append(f.data)
            le(&index, 0x02014B50, 4); le(&index, 20, 2); index.append(common)
            le(&index, 0, 2); le(&index, 0, 2); le(&index, 0, 2); le(&index, 0, 4); le(&index, at, 4); index.append(name)
        }
        let at = out.count
        out.append(index)
        le(&out, 0x06054B50, 4); le(&out, 0, 2); le(&out, 0, 2); le(&out, files.count, 2); le(&out, files.count, 2)
        le(&out, index.count, 4); le(&out, at, 4); le(&out, 0, 2)
        return out
    }

    // Abre el índice; cada archivo se saca recién cuando se pide.
    public struct Reader {
        private let b: [UInt8]
        private var at: [String: Int] = [:]
        public private(set) var names: [String] = []
        private static let bad = APIText("El archivo está dañado.")
        public init(_ data: Data) throws {
            b = [UInt8](data)
            var e = b.count - 22
            while e >= 0, e > b.count - 66000, u32(e) != 0x06054B50 { e -= 1 }
            guard e >= 0, u32(e) == 0x06054B50 else { throw APIText("El archivo está dañado o no es un .zip.") }
            var i = u32(e + 16)
            for _ in 0..<u16(e + 10) {
                guard u32(i) == 0x02014B50, i + 46 + u16(i + 28) <= b.count else { break }
                let n = String(decoding: b[(i + 46)..<(i + 46 + u16(i + 28))], as: UTF8.self)
                names.append(n); at[n] = i
                i += 46 + u16(i + 28) + u16(i + 30) + u16(i + 32)
            }
        }
        private func u16(_ i: Int) -> Int { i >= 0 && i + 2 <= b.count ? Int(b[i]) | Int(b[i + 1]) << 8 : 0 }
        private func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        public func data(_ name: String) throws -> Data {
            guard let c = at[name] else { throw Self.bad }
            let size = u32(c + 20), local = u32(c + 42), start = local + 30 + u16(local + 26) + u16(local + 28)
            guard u32(local) == 0x04034B50, start + size <= b.count else { throw Self.bad }
            let out: [UInt8]
            switch u16(c + 10) {
            case 0: out = Array(b[start..<(start + size)])
            case 8: out = try Unpack.inflate(b, start, start + size)
            default: throw Self.bad
            }
            guard Int(Zip.crc32(out)) == u32(c + 16) else { throw Self.bad }
            return Data(out)
        }
    }
}

// Un error con su explicación para mostrar.
public struct APIText: LocalizedError, Equatable {
    public let text: String
    public init(_ text: String) { self.text = text }
    public var errorDescription: String? { text }
}
