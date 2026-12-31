// FIT: el formato binario de los relojes Garmin. Versión Swift de parseFit.
// Un archivo cortado a la mitad da los puntos que alcanzó a guardar.
import Foundation

enum FitReader {
    static func isFit(_ b: [UInt8]) -> Bool { b.count >= 12 && b[8] == 0x2E && b[9] == 0x46 && b[10] == 0x49 && b[11] == 0x54 }

    private struct Field { var num: Int, size: Int, base: UInt8 }
    private struct Def { var global: Int, little: Bool, fields: [Field], extra: Int }
    private static let epoch = 631065600.0            // 1989-12-31 en segundos Unix
    private static let semi = 180.0 / 2147483648.0
    private static let sports: [Int: String] = [1: "correr", 2: "bici", 11: "caminata", 17: "senderismo"]
    private static let points: [Int: WaypointType] = [1: .mirador, 2: .agua, 3: .peligro, 6: .cruce]

    static func read(_ b: [UInt8]) throws -> RouteFile {
        guard b.count >= 14, isFit(b) else { throw RouteFileError("El archivo no es un FIT válido.") }
        let damaged = RouteFileError("El FIT está dañado.")
        let head = Int(b[0])
        let end = min(b.count, head + int(b, 4, 4, true))
        guard head >= 12, head < end else { throw damaged }
        var defs: [Int: Def] = [:], track: [GeoPoint] = [], file = RouteFile()
        var lastTs = 0, pos = head, broken = false

        // Un mensaje de datos. false: el archivo termina a la mitad.
        func data(_ d: Def, _ compressed: Int?) -> Bool {
            var v: [Int: Int] = [:], text: [Int: String] = [:], at = pos
            for f in d.fields {
                guard at + f.size <= b.count else { return false }
                if f.base & 0x1F == 7 {
                    text[f.num] = String(decoding: b[at..<(at + f.size)].prefix { $0 != 0 }, as: UTF8.self)
                } else if f.size == 1 || f.size == 2 || f.size == 4 {
                    let u = int(b, at, f.size, d.little), t = f.base & 0x1F
                    v[f.num] = t == 1 && f.size == 1 ? Int(Int8(truncatingIfNeeded: u)) : t == 3 && f.size == 2 ? Int(Int16(truncatingIfNeeded: u))
                        : t == 5 && f.size == 4 ? Int(Int32(truncatingIfNeeded: u)) : u
                }
                at += f.size
            }
            pos = at + d.extra
            func unix(_ t: Int) -> Double { (Double(t) + epoch) * 1000 }
            func place(_ a: Int, _ o: Int) -> (Double, Double)? {
                guard let la = v[a], let lo = v[o], la != 0x7FFFFFFF, lo != 0x7FFFFFFF else { return nil }
                let lat = Double(la) * semi, lon = Double(lo) * semi
                return abs(lat) <= 90 && abs(lon) <= 180 ? (lat, lon) : nil
            }
            let own = v[253].flatMap { $0 == 0xFFFFFFFF ? nil : $0 }
            if let t = own { lastTs = t }
            switch d.global {
            case 20:                                          // punto grabado
                guard let (lat, lon) = place(0, 1) else { break }
                var ele: Double?
                if let e = v[78], e != 0xFFFFFFFF { ele = Double(e) / 5 - 500 } else if let e = v[2], e != 0xFFFF { ele = Double(e) / 5 - 500 }
                track.append(GeoPoint(lat, lon, ele, (own ?? compressed).map(unix)))
            case 32:                                          // punto con nombre
                guard let (lat, lon) = place(2, 3) else { break }
                let name = text[6] ?? "", t = v[1].flatMap { $0 == 0xFFFFFFFF ? nil : $0 }
                file.waypoints.append(Waypoint(lat: lat, lon: lon, time: t.map(unix), name: name,
                                               type: v[5].flatMap { points[$0] } ?? WaypointType(rawValue: name) ?? .otro))
            case 18: if let s = v[5], let n = sports[s] { file.typeHint = n }
            default: break
            }
            return true
        }

        while pos < end {
            let h = b[pos]; pos += 1
            if h & 0x80 != 0 {                                // hora comprimida
                let offset = Int(h & 0x1F)
                var ts = (lastTs & ~0x1F) + offset
                if offset < lastTs & 0x1F { ts += 0x20 }
                lastTs = ts
                guard let d = defs[Int(h >> 5) & 3], data(d, ts) else { broken = true; break }
            } else if h & 0x40 != 0 {                         // definición
                guard pos + 5 <= b.count else { broken = true; break }
                let little = b[pos + 1] == 0, global = int(b, pos + 2, 2, little), n = Int(b[pos + 4])
                pos += 5
                guard pos + n * 3 <= b.count else { broken = true; break }
                let fields = (0..<n).map { Field(num: Int(b[pos + $0 * 3]), size: Int(b[pos + $0 * 3 + 1]), base: b[pos + $0 * 3 + 2]) }
                pos += n * 3
                var extra = 0
                if h & 0x20 != 0 {
                    guard pos < b.count else { broken = true; break }
                    let nd = Int(b[pos]); pos += 1
                    guard pos + nd * 3 <= b.count else { broken = true; break }
                    for i in 0..<nd { extra += Int(b[pos + i * 3 + 1]) }
                    pos += nd * 3
                }
                defs[Int(h & 0x0F)] = Def(global: global, little: little, fields: fields, extra: extra)
            } else {
                guard let d = defs[Int(h & 0x0F)], data(d, nil) else { broken = true; break }
            }
        }
        if track.isEmpty && file.waypoints.isEmpty { throw broken ? damaged : RouteFileError("El FIT no tiene puntos con GPS.") }
        file.segments = track.isEmpty ? [] : [track]
        return file
    }

    private static func int(_ b: [UInt8], _ at: Int, _ n: Int, _ little: Bool) -> Int {
        var v = 0
        for i in 0..<n where at + i < b.count { v |= Int(b[at + i]) << (8 * (little ? i : n - 1 - i)) }
        return v
    }
}
