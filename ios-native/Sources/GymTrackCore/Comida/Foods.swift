// Comida: alimentos, búsqueda, unidades y valores por cantidad (foods.js).
import Foundation

public enum Food {
    public static let builtinSource = "USDA FoodData Central (SR Legacy), redondeado"

    // Porción típica: "1 huevo", 50 g. Se guarda como en la web: ["1 huevo", 50].
    public struct Portion: Codable, Hashable, Sendable {
        public var label: String, grams: Double
        public init(_ label: String, _ grams: Double) { self.label = label; self.grams = grams }
        public init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            label = try c.decode(String.self); grams = try c.decode(Double.self)
        }
        public func encode(to e: Encoder) throws {
            var c = e.unkeyedContainer()
            try c.encode(label); try c.encode(grams)
        }
    }

    // Un alimento, con valores por 100 g.
    public struct Item: Codable, Hashable, Identifiable, Sendable {
        public var id: String, n: String
        public var p: Double, c: Double, f: Double, kcal: Double
        public var u: Portion?
        public var note: String?, src: String?
        public init(id: String, n: String, p: Double, c: Double, f: Double, kcal: Double, u: Portion? = nil, note: String? = nil, src: String? = nil) {
            self.id = id; self.n = n; self.p = p; self.c = c; self.f = f; self.kcal = kcal; self.u = u; self.note = note; self.src = src
        }
        public func macros(_ grams: Double) -> Macros {
            let r = grams / 100
            return Macros(protein: r1(p * r), carbs: r1(c * r), fat: r1(f * r), kcal: (kcal * r).rounded())
        }
        // Unidad para anotar por cantidad (2 huevos, 1 bistec), o nil si va solo
        // en gramos. Lo que se mide en taza (arroz, frijoles) queda en gramos.
        public var unit: Unit? {
            guard let u = u ?? Food.byId[id]?.u, u.grams > 0, u.label.hasPrefix("1 ") else { return nil }
            let one = String(u.label.dropFirst(2).prefix { $0.isLetter })
            guard !one.isEmpty, one != "taza" else { return nil }
            return Unit(g: u.grams, one: one)
        }
    }
    public struct Macros: Hashable, Sendable { public var protein, carbs, fat, kcal: Double }
    public struct Unit: Hashable, Sendable {
        public var g: Double, one: String
        public var many: String { one + "s" }
        public var short: String { one == "cucharada" ? "cda." : one }
    }

    public static let foods: [Item] = raw.map {
        Item(id: $0.id, n: $0.n, p: $0.p, c: $0.c, f: $0.f, kcal: $0.kcal, u: $0.u.isEmpty ? nil : Portion($0.u, $0.g), note: $0.note.isEmpty ? nil : $0.note)
    }
    public static let byId: [String: Item] = Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    private static let hay: [(item: Item, name: String, text: String)] = zip(foods, raw).map { ($0, searchKey($0.n), searchKey($0.n + " " + $1.k)) }

    static func words(_ q: String) -> [String] { searchKey(q).split(whereSeparator: \.isWhitespace).map(String.init) }

    // Todas las palabras, sin tildes. Primero los que empiezan con lo escrito.
    public static func search(_ query: String, limit: Int = 8) -> [Item] {
        let w = words(query)
        guard let first = w.first else { return [] }
        let hits = hay.filter { h in w.allSatisfy { h.text.contains($0) } }
        let sorted = hits.filter { $0.name.hasPrefix(first) } + hits.filter { !$0.name.hasPrefix(first) }
        return sorted.prefix(limit).map(\.item)
    }

    // ---------- Números ----------
    public static func r1(_ v: Double) -> Double { Units.round(v, 1) }
    // Como toFixed de JavaScript (para que las metas den igual que en la web).
    static func fixed(_ v: Double, _ d: Int) -> Double {
        let k = pow(10, Double(d)), half = v * pow(2, Double(d + 1))
        if half == half.rounded() { return (v * k).rounded() / k }
        return Double(String(format: "%.\(d)f", v)) ?? v
    }
    // "2,5" "150": gramos y cantidades.
    public static func text(_ v: Double) -> String { Num.text(v) }
    public static func qtyText(_ v: Double) -> String { Num.text(v, max: 2) }
    // Con miles separados: "2 400", "1 234,5".
    public static func big(_ v: Double, max d: Int = 1) -> String {
        let r = Units.round(v, d), whole = r.rounded(.towardZero), part = abs(r - whole)
        guard part > 0 else { return Num.grouped(whole) }
        let tail = String(Num.text(part, max: d).dropFirst())                // ",5"
        return (r < 0 && whole == 0 ? "-" : "") + Num.grouped(whole) + tail
    }
}
