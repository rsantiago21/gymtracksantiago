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
    public struct Macros: Hashable, Sendable {
        public var protein, carbs, fat, kcal: Double
        public init(protein: Double, carbs: Double = 0, fat: Double = 0, kcal: Double) { self.protein = protein; self.carbs = carbs; self.fat = fat; self.kcal = kcal }
    }
    public struct Unit: Hashable, Sendable {
        public var g: Double, one: String
        public var many: String { Food.plural(one) }
        public var short: String { ["cucharada": "cda.", "rebanada": "reb."][one] ?? one }
    }

    // La lista viene de la web: FoodsData.swift.
    private struct Indexed { var item: Item, hay: String, words: [String], own = false }
    private static let list: [Indexed] = table.split(separator: "\n").map { line in
        let c = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        func n(_ i: Int) -> Double { Double(c[i]) ?? 0 }
        func s(_ i: Int) -> String? { c[i].isEmpty ? nil : c[i] }
        let item = Item(id: c[0], n: c[1], p: n(3), c: n(4), f: n(5), kcal: n(6), u: s(7).map { Portion($0, n(8)) },
                        note: s(9), src: Int(c[10]).map { sources[$0] })
        return indexed(item, c[1] + " " + c[2])
    }
    private static func indexed(_ item: Item, _ text: String, own: Bool = false) -> Indexed {
        let hay = searchKey(text)
        return Indexed(item: item, hay: hay, words: hay.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) && $0 != "%" }.map(String.init), own: own)
    }
    public static let foods: [Item] = list.map(\.item)
    public static let byId: [String: Item] = Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    // Nombre y palabras de búsqueda de cada uno, sin tildes.
    static let hayById: [String: String] = Dictionary(list.map { ($0.item.id, $0.hay) }, uniquingKeysWith: { a, _ in a })

    static func words(_ q: String) -> [String] { searchKey(q).split(whereSeparator: \.isWhitespace).map(String.init) }
    static func plural(_ w: String) -> String {
        if w.hasSuffix("ón") { return String(w.dropLast(2)) + "ones" }
        if w.hasSuffix("z") { return String(w.dropLast()) + "ces" }
        return w + (w.last.map { "aeiouáéóc".contains($0) } == true ? "s" : "es")
    }
    // Palabras que no ayudan a buscar: "leche con chocolate" = "leche chocolate"
    private static let skip: Set<String> = ["de", "del", "con", "sin", "y", "en", "al", "la", "el"]
    // "huevos" también encuentra "huevo", y "panes", "pan"
    private static func forms(_ w: String) -> [String] {
        var out = [w]
        if w.count > 3, w.hasSuffix("s") { out.append(String(w.dropLast())) }
        if w.count > 4, w.hasSuffix("es") { out.append(String(w.dropLast(2))) }
        return out
    }

    // Por todas las palabras, sin tildes y por el comienzo de cada una; si así no hay nada, en cualquier parte.
    // Primero lo que se llama como lo escrito ("papa" antes que "papaya"), después lo que empieza así.
    // own: productos propios, van primero.
    public static func search(_ query: String, limit: Int = 20, own: [Item] = []) -> [Item] {
        let all = words(query), useful = all.filter { !skip.contains($0) }
        let want = (useful.isEmpty ? all : useful).map(forms)
        guard let first = want.first else { return [] }
        let list = own.map { indexed($0, $0.n, own: true) } + Food.list
        var hits = list.filter { e in want.allSatisfy { f in f.contains { w in e.words.contains { $0.hasPrefix(w) } } } }
        if hits.isEmpty { hits = list.filter { e in want.allSatisfy { f in f.contains { e.hay.contains($0) } } } }
        func rank(_ e: Indexed) -> Int {
            let name = e.words.first ?? ""
            return (first.contains(name) ? 0 : first.contains { name.hasPrefix($0) } ? 1 : 2) - (e.own ? 3 : 0)
        }
        let ranked = hits.map { ($0.item, rank($0)) }
        return (-3...2).flatMap { r in ranked.filter { $0.1 == r }.map(\.0) }.prefix(limit).map { $0 }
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
