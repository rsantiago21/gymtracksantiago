// Lee los pedazos vectoriales de OpenFreeMap (formato MVT de Mapbox, que es
// protobuf). Solo lo que el mapa dibuja: capas, propiedades y trazos.
import Foundation

public struct VectorTile: Sendable {
    public enum Value: Hashable, Sendable {
        case string(String), number(Double), bool(Bool)
        public var text: String? { if case .string(let s) = self { return s }; return nil }
        public var number: Double? { if case .number(let n) = self { return n }; return nil }
    }
    public enum Kind: Int, Sendable { case unknown = 0, point, line, polygon }
    public struct Feature: Sendable {
        public var kind: Kind
        public var props: [String: Value]
        public var parts: [[SIMD2<Float>]]               // en unidades de extent
        public subscript(_ k: String) -> String { props[k]?.text ?? "" }
        public func number(_ k: String) -> Double? { props[k]?.number }
    }
    public struct Layer: Sendable { public var name: String; public var extent: Float; public var features: [Feature] }
    public var layers: [String: Layer] = [:]

    // only: capas que interesan (las demás se saltan, es más rápido).
    public init?(_ data: Data, only: Set<String>) {
        var r = Reader([UInt8](data))
        while let (field, wire) = r.tag() {
            guard field == 3, wire == 2, let end = r.block() else { if !r.skip(wire) { return nil }; continue }
            if let l = Self.layer(&r, end, only) { layers[l.name] = l }
            r.p = end
        }
        if r.bad || (layers.isEmpty && !data.isEmpty && r.p == 0) { return nil }
    }

    private static func layer(_ r: inout Reader, _ end: Int, _ only: Set<String>) -> Layer? {
        var name = "", extent = 4096, keys: [String] = [], values: [Value] = [], features: [(Int, Int)] = []
        while r.p < end, let (field, wire) = r.tag() {
            switch (field, wire) {
            case (1, 2): name = r.string(); if !only.contains(name) { return nil }
            case (2, 2): guard let e = r.block() else { return nil }; features.append((r.p, e)); r.p = e
            case (3, 2): keys.append(r.string())
            case (4, 2): guard let e = r.block() else { return nil }; values.append(value(&r, e)); r.p = e
            case (5, 0): extent = Int(truncatingIfNeeded: r.varint())
            default: if !r.skip(wire) { return nil }
            }
        }
        guard !name.isEmpty, only.contains(name) else { return nil }
        var out = Layer(name: name, extent: Float(max(1, extent)), features: [])
        for (a, b) in features { r.p = a; if let f = feature(&r, b, keys, values) { out.features.append(f) } }
        return out
    }
    private static func value(_ r: inout Reader, _ end: Int) -> Value {
        var v = Value.bool(false)
        while r.p < end, let (field, wire) = r.tag() {
            switch field {
            case 1: v = .string(r.string())
            case 2: v = .number(Double(Float(bitPattern: r.fixed32())))
            case 3: v = .number(Double(bitPattern: r.fixed64()))
            case 4, 5: v = .number(Double(Int64(bitPattern: r.varint())))
            case 6: let z = r.varint(); v = .number(Double(Int64(bitPattern: z >> 1) ^ -Int64(bitPattern: z & 1)))
            case 7: v = .bool(r.varint() != 0)
            default: if !r.skip(wire) { return v }
            }
        }
        return v
    }
    private static func feature(_ r: inout Reader, _ end: Int, _ keys: [String], _ values: [Value]) -> Feature? {
        var f = Feature(kind: .unknown, props: [:], parts: []), geo: (Int, Int)?
        while r.p < end, let (field, wire) = r.tag() {
            switch (field, wire) {
            case (2, 2):
                guard let e = r.block() else { return nil }
                while r.p < e, !r.bad {
                    let k = Int(truncatingIfNeeded: r.varint()), v = Int(truncatingIfNeeded: r.varint())
                    if keys.indices.contains(k), values.indices.contains(v) { f.props[keys[k]] = values[v] }
                }
                r.p = e
            case (3, 0): f.kind = Kind(rawValue: Int(truncatingIfNeeded: r.varint())) ?? .unknown
            case (4, 2): guard let e = r.block() else { return nil }; geo = (r.p, e); r.p = e
            default: if !r.skip(wire) { return nil }
            }
        }
        guard let (a, b) = geo else { return nil }
        r.p = a
        var x: Int32 = 0, y: Int32 = 0, part: [SIMD2<Float>] = []
        func zig(_ v: UInt64) -> Int32 { let u = UInt32(truncatingIfNeeded: v); return Int32(bitPattern: u >> 1) ^ -Int32(bitPattern: u & 1) }
        while r.p < b, !r.bad {
            let c = r.varint(), cmd = c & 7
            if cmd == 7 { if let s = part.first { part.append(s) }; continue }
            guard cmd == 1 || cmd == 2 else { return nil }
            for _ in 0..<min(c >> 3, 1_000_000) where r.p < b {
                x = x &+ zig(r.varint()); y = y &+ zig(r.varint())
                if cmd == 1, !part.isEmpty { f.parts.append(part); part = [] }
                part.append(SIMD2(Float(x), Float(y)))
            }
        }
        if !part.isEmpty { f.parts.append(part) }
        return f
    }

    private struct Reader {
        let b: [UInt8]; var p = 0, bad = false
        init(_ b: [UInt8]) { self.b = b }
        mutating func varint() -> UInt64 {
            var v: UInt64 = 0, s: UInt64 = 0
            while p < b.count, s < 64 { let c = b[p]; p += 1; v |= UInt64(c & 0x7F) << s; if c < 0x80 { return v }; s += 7 }
            bad = true; return 0
        }
        mutating func tag() -> (Int, Int)? {
            guard p < b.count, !bad else { return nil }
            let t = varint(); return bad ? nil : (Int(t >> 3), Int(t & 7))
        }
        mutating func block() -> Int? {
            let n = varint(); guard !bad, n <= UInt64(b.count - p) else { bad = true; return nil }
            return p + Int(n)
        }
        mutating func string() -> String {
            guard let e = block() else { return "" }
            defer { p = e }
            return String(decoding: b[p..<e], as: UTF8.self)
        }
        mutating func fixed32() -> UInt32 { guard p + 4 <= b.count else { bad = true; return 0 }; defer { p += 4 }; return (0..<4).reduce(0) { $0 | UInt32(b[p + $1]) << (8 * UInt32($1)) } }
        mutating func fixed64() -> UInt64 { guard p + 8 <= b.count else { bad = true; return 0 }; defer { p += 8 }; return (0..<8).reduce(0) { $0 | UInt64(b[p + $1]) << (8 * UInt64($1)) } }
        mutating func skip(_ wire: Int) -> Bool {
            switch wire {
            case 0: _ = varint()
            case 1: p += 8
            case 2: if let e = block() { p = e }
            case 5: p += 4
            default: bad = true
            }
            if p > b.count { bad = true }
            return !bad
        }
    }
}
