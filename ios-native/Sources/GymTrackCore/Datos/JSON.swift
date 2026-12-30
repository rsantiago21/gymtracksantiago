// Un JSON cualquiera. Los ajustes de GymTrack (user_settings.settings) son un
// JSON libre que comparten la web y la app: acá se leen y se cambian claves
// sin perder las que esta versión no conoce.
import Foundation

public enum JSON: Codable, Hashable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSON]), object([String: JSON])

    public init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSON].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSON].self)) }
    }
    public func encode(to e: Encoder) throws {
        var c = e.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v):
            // NaN o infinito no existen en JSON: fallaría TODO lo que se guarda junto.
            if !v.isFinite { try c.encodeNil() } else if v == v.rounded(), abs(v) < 9e15 { try c.encode(Int64(v)) } else { try c.encode(v) }
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    public var string: String? { if case .string(let v) = self { return v }; return nil }
    public var bool: Bool? { if case .bool(let v) = self { return v }; return nil }
    // Como el "+x" de JavaScript: también acepta números escritos como texto.
    public var number: Double? {
        switch self {
        case .number(let v): return v
        case .string(let s): return Double(s.trimmingCharacters(in: .whitespaces))
        case .bool(let b): return b ? 1 : 0
        default: return nil
        }
    }
    public var int: Int? { number.flatMap { $0.isFinite && abs($0) < 9e15 ? Int($0) : nil } }
    public var array: [JSON]? { if case .array(let v) = self { return v }; return nil }
    public var object: [String: JSON]? { if case .object(let v) = self { return v }; return nil }
    public var isNull: Bool { self == .null }

    // j["foodLog"]["2026-12-30"]: leer lo que no existe da .null; escribir crea el camino.
    public subscript(key: String) -> JSON {
        get { object?[key] ?? .null }
        set {
            var o = object ?? [:]
            if newValue == .null { o.removeValue(forKey: key) } else { o[key] = newValue }
            self = .object(o)
        }
    }
    public subscript(index: Int) -> JSON { array.flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? .null }

    // Un objeto que cambió en el teléfono, sobre lo que haya ahora en la cuenta:
    // pasa solo las entradas distintas de base (lo último leído de la cuenta).
    public static func merge(base: JSON, account: JSON, phone: JSON) -> JSON {
        guard let p = phone.object, var out = account.object else { return phone }
        let b = base.object ?? [:]
        for k in Set(b.keys).union(p.keys) where b[k] != p[k] { out[k] = p[k] }
        return .object(out)
    }

    // Pasar entre JSON y un tipo propio.
    public func decode<T: Decodable>(_ type: T.Type) -> T? {
        guard let d = try? JSONEncoder().encode(self) else { return nil }
        return try? JSONDecoder().decode(type, from: d)
    }
    public static func from<T: Encodable>(_ v: T) -> JSON {
        guard let d = try? JSONEncoder().encode(v), let j = try? JSONDecoder().decode(JSON.self, from: d) else { return .null }
        return j
    }
}

extension JSON: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral,
    ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral {
    public init(stringLiteral v: String) { self = .string(v) }
    public init(integerLiteral v: Int) { self = .number(Double(v)) }
    public init(floatLiteral v: Double) { self = .number(v) }
    public init(booleanLiteral v: Bool) { self = .bool(v) }
    public init(arrayLiteral e: JSON...) { self = .array(e) }
    public init(dictionaryLiteral e: (String, JSON)...) { self = .object(Dictionary(e, uniquingKeysWith: { $1 })) }
    public init(nilLiteral: ()) { self = .null }
    public init(_ v: Double?) { self = v.map(JSON.number) ?? .null }
    public init(_ v: Int?) { self = v.map { .number(Double($0)) } ?? .null }
    public init(_ v: String?) { self = v.map(JSON.string) ?? .null }
}
