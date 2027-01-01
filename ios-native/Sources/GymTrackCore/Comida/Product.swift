// Productos propios, de una etiqueta (js/features/food/label.js): lo escrito
// por porción o por 100 g, en kcal o kJ, pasa a un alimento por 100 g.
import Foundation

extension Food {
    public static let ownSource = "De la etiqueta, lo agregaste vos"
    public static let ownUnits = ["porción", "paquete", "unidad", "barra", "lata", "botella", "rebanada"]
    static let kJ = 4.184

    // Un producto guardado. La forma es la de la web: el alimento, más cómo se escribió.
    public struct Product: Codable, Hashable, Identifiable, Sendable {
        public var item: Item
        public var per: Double                // gramos que usaba la etiqueta (100, o el peso de la porción)
        public var createdAt: Double?
        public var id: String { item.id }
        public init(_ item: Item, per: Double, createdAt: Double? = nil) { self.item = item; self.per = per; self.createdAt = createdAt }
        enum K: String, CodingKey { case label, createdAt = "created_at" }
        enum L: String, CodingKey { case per }
        public init(from d: Decoder) throws {
            item = try Item(from: d)
            let c = try d.container(keyedBy: K.self)
            createdAt = try? c.decode(Double.self, forKey: .createdAt)
            per = (try? c.nestedContainer(keyedBy: L.self, forKey: .label).decode(Double.self, forKey: .per)) ?? 100
        }
        public func encode(to e: Encoder) throws {
            try item.encode(to: e)
            var c = e.container(keyedBy: K.self)
            try c.encodeIfPresent(createdAt, forKey: .createdAt)
            var l = c.nestedContainer(keyedBy: L.self, forKey: .label)
            try l.encode(per, forKey: .per)
        }
    }

    // Lo que se ve en los cuadros, todo texto.
    public struct Label: Hashable, Sendable {
        public enum Field: Hashable, Sendable { case name, serving, energy, protein, carbs, fat, unitG }
        public var name = "", portion = true, serving = "", energy = "", kj = false
        public var protein = "", carbs = "", fat = "", unit = "porción", unitG = ""
        public init() {}

        // Un producto guardado, otra vez en los cuadros.
        public init(_ p: Product) {
            let f = p.item, k = p.per / 100
            name = f.n; portion = p.per != 100
            serving = portion ? Num.text(p.per) : ""
            energy = Num.text(f.kcal * k, max: 0)
            protein = Num.text(f.p * k); carbs = Num.text(f.c * k); fat = Num.text(f.f * k)
            guard let u = f.u else { return }
            unit = u.label.hasPrefix("1 ") ? String(u.label.dropFirst(2).prefix { !$0.isWhitespace }) : "porción"
            unitG = portion && unit == "porción" && u.grams == p.per ? "" : Num.text(u.grams)
        }

        public struct Result: Hashable, Sendable {
            public var item: Item?, per: Double = 100
            public var error: String?, field: Field?, warning: String?
            public var missing = false         // falta algo, todavía no es un error
            // Lo que no cuadra con lo ya escrito.
            public var odd: String? { warning ?? (missing ? nil : error) }
        }
        // El alimento listo para guardar, o lo que falta. warning avisa, pero deja guardar.
        public func read(id: String = "propio-" + Food.newId()) -> Result {
            func num(_ s: String) -> Double? { Num.parse(s).map { max(0, $0) } }
            func fail(_ t: String, _ f: Field) -> Result { Result(error: t, field: f, missing: t.hasPrefix("Poné")) }
            let clean = String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(60))
            if clean.isEmpty { return fail("Poné el nombre del producto.", .name) }
            let base = portion ? num(serving) ?? 0 : 100
            guard base > 0 else { return fail("Poné cuánto pesa la porción, en gramos.", .serving) }
            guard let e = num(energy) else { return fail("Poné las calorías.", .energy) }
            let p = num(protein) ?? 0, c = num(carbs) ?? 0, f = num(fat) ?? 0
            let kcal = kj ? e / Food.kJ : e, what = portion ? "el peso de la porción" : "los números"
            if p + c + f > base * 1.03 + 1 { return fail("Proteína, carbos y grasa suman más de \(Num.text(base)) g. Revisá \(what).", portion ? .serving : .protein) }
            let warn = Self.warning(kj, e, 4 * p + 4 * c + 9 * f)
            if kcal / base * 100 > 950 {
                return fail(warn?.contains("kJ") == true ? warn! : "Son demasiadas calorías para \(Num.text(base)) g. Revisá \(what) y si son kcal o kJ.", .energy)
            }
            let k = 100 / base
            var item = Item(id: id, n: clean, p: Units.round(p * k, 2), c: Units.round(c * k, 2), f: Units.round(f * k, 2), kcal: Units.round(kcal * k, 1), src: Food.ownSource)
            // Sin peso de la unidad, se anota por porción.
            if let g = num(unitG), g > 0 { item.u = Portion("1 \(Food.ownUnits.contains(unit) ? unit : "porción")", Units.round(g, 1)) }
            else if portion { item.u = Portion("1 porción", Units.round(base, 1)) }
            return Result(item: item, per: portion ? Units.round(base, 1) : 100, warning: warn)
        }
        // Las calorías salen de la proteína, los carbos y la grasa: si no dan ni cerca, algo se leyó mal.
        static func warning(_ kj: Bool, _ energy: Double, _ est: Double) -> String? {
            func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= max(0.2 * max(a, b), 10) }
            if near(kj ? energy / Food.kJ : energy, est) { return nil }
            if !kj, near(energy / Food.kJ, est) { return "Ese número parece estar en kJ. Si la etiqueta dice kJ, tocá “kJ”." }
            if kj, near(energy, est) { return "Ese número parece estar en kcal. Si la etiqueta dice kcal, tocá “kcal”." }
            return "No cuadra: con esa proteína, carbos y grasa darían cerca de \(Int(est.rounded())) kcal. Revisalo con la etiqueta."
        }
    }

    // ---------- Leer la foto ----------
    // Un pedazo de texto de la foto, con su lugar (y desde arriba; cualquier medida).
    public struct Scrap: Hashable, Sendable {
        public var text: String, x, y, h: Double      // y = la mitad de su alto
        public init(_ text: String, x: Double, y: Double, h: Double) { self.text = text; self.x = x; self.y = y; self.h = h }
    }
    // Los pedazos que están a la misma altura son un renglón de la tabla.
    static func rows(_ scraps: [Scrap]) -> [String] {
        var out: [[Scrap]] = []
        for s in scraps.sorted(by: { $0.y < $1.y }) {
            if let last = out.last?.last, abs(last.y - s.y) < 0.5 * min(last.h, s.h) { out[out.count - 1].append(s) } else { out.append([s]) }
        }
        return out.map { r in searchKey(r.sorted { $0.x < $1.x }.map(\.text).joined(separator: "  ")) }
    }

    enum Key { case serving, pack, energy, protein, carbs, fat, other }
    // Cada palabra de la etiqueta abre un tramo que llega hasta la siguiente:
    // así se leen también las tablas con dos datos en el mismo renglón.
    private static let keys: [(Key, String)] = [
        (.other, "(porciones|raciones|servings?) (por|per) (envase|empaque|paquete|container)|porciones aprox"),
        (.other, "(calorias|energia|calories) (de|from|provenientes de) (la )?(grasas?|fat)"),
        (.other, "grasas? (saturadas?|trans|mono\\w*|poli\\w*|insaturadas?)|acidos? grasos?|saturated fat|trans fat|saturadas?"),
        (.other, "sodio|sodium|sal\\b|colesterol|cholesterol|fibra|(dietary )?fiber|azucar(es)?|(total |added )?sugars?|vitamina|vitamin|calcio|calcium|hierro|iron|potasio|potassium|zinc|valor diario|daily value|ingredientes|ingredients"),
        (.serving, "(tamano|tamanio|medida) (de |por )?(la )?(porcion|racion)|serving size|porcion\\b(?! *[0-9]* *%)|racion\\b"),
        (.pack, "(peso|contenido|cont\\.?) neto|net wt|net weight"),
        (.energy, "(valor|contenido|aporte) (energetico|calorico)|energia|energy|calorias|calories"),
        (.fat, "grasas? totales|grasa total|total fat|lipidos|grasas?\\b|fat\\b"),
        (.carbs, "carbohidratos?( totales| disponibles| total)?|hidratos de carbono|total carb\\w*\\.?|carbohydrates?|glucidos"),
        (.protein, "proteinas?|proteins?")
    ]
    private static func match(_ re: String, _ s: String) -> [(NSRange, [String?])] {
        guard let r = try? NSRegularExpression(pattern: re) else { return [] }
        let ns = s as NSString
        return r.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (m.range, (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? nil : ns.substring(with: m.range(at: $0)) })
        }
    }
    static func parts(_ row: String) -> [(key: Key, text: String)] {
        var marks: [(key: Key, at: NSRange)] = []
        for (k, re) in keys { for (r, _) in match(re, row) where !marks.contains(where: { NSIntersectionRange($0.at, r).length > 0 }) { marks.append((k, r)) } }
        marks.sort { $0.at.location < $1.at.location }
        let ns = row as NSString
        return marks.enumerated().map { i, m in
            let from = m.at.location + m.at.length, to = i + 1 < marks.count ? marks[i + 1].at.location : ns.length
            return (m.key, ns.substring(with: NSRange(location: from, length: max(0, to - from))))
        }
    }
    // Números con su unidad. Los % (valor diario) no cuentan.
    static func numbers(_ s: String) -> [(v: Double, unit: String)] {
        // "O g" es un cero mal leído
        let t = s.replacingOccurrences(of: "\\bo(?= ?m?g\\b)", with: "0", options: .regularExpression)
        return match("([0-9]+(?:[.,][0-9]+)?) *(kcal|kj|cal|mg|mcg|kg|ml|g|gr|l|%)?(?![a-z])", t).compactMap { _, g in
            guard let n = g[1].flatMap({ Double($0.replacingOccurrences(of: ",", with: ".")) }) else { return nil }
            return (n, g[2] ?? "")
        }.filter { $0.1 != "%" }
    }

    // Llena los cuadros con lo que se leyó, o nil si no parece una tabla nutricional.
    public static func label(from scraps: [Scrap], into old: Label = Label()) -> Label? {
        let list = rows(scraps)
        // ¿Qué columnas tiene? "Por 100 g" y "Por porción", en cualquier orden.
        var hundred: Int?, portion: Int?
        for r in list {
            guard let h = match("100 ?(g|gr|ml)\\b", r).first?.0.location, match("tamano|tamanio|size|neto", r).isEmpty else { continue }
            if let p = match("porcion|racion|serving|\\bpor +[0-9]+(?<!100) ?(g|ml)\\b", r).first(where: { $0.0.location != h })?.0.location {
                if match("porcion *(de)? *:? *100 ?(g|ml)", r).isEmpty { hundred = h < p ? 0 : 1; portion = h < p ? 1 : 0; break }
            } else if hundred == nil, match("[0-9][.,]?[0-9]* ?(g|kcal|kj)", r).count <= 1 { hundred = 0 }
        }
        var found: [Key: [(v: Double, unit: String)]] = [:], energyText = ""
        for (i, r) in list.enumerated() {
            for p in parts(r) where p.key != .other && found[p.key] == nil {
                var n = numbers(p.text)
                if p.key == .serving {
                    n = n.filter { ["g", "gr", "ml"].contains($0.unit) }
                    if n.isEmpty, i + 1 < list.count, parts(list[i + 1]).isEmpty { n = numbers(list[i + 1]).filter { ["g", "gr", "ml"].contains($0.unit) } }
                    if portion != nil, hundred != nil, n.first?.v == 100, n.count == 1 { continue }       // era el título de las columnas
                } else if p.key == .pack {
                    n = n.compactMap { ["kg", "l"].contains($0.unit) ? ($0.v * 1000, "g") : ["g", "gr", "ml"].contains($0.unit) ? $0 : nil }
                } else if p.key == .energy { energyText = p.text } else { n = n.filter { ["", "g", "gr"].contains($0.unit) } }
                if !n.isEmpty { found[p.key] = n }
            }
        }
        guard [Key.energy, .protein, .carbs, .fat].filter({ found[$0] != nil }).count >= 2 else { return nil }
        let serving = found[.serving]?.first?.v
        // Con las dos columnas se usa la de la porción, si dice cuánto pesa.
        let usePortion = portion != nil ? serving != nil : hundred == nil
        let column = usePortion ? portion ?? 0 : hundred ?? 0
        func pick(_ l: [(v: Double, unit: String)]?) -> Double? {
            guard let l, !l.isEmpty else { return nil }
            return l[min(column, l.count - 1)].v
        }
        var out = old
        out.portion = usePortion
        out.serving = serving.map { Num.text($0) } ?? ""
        out.protein = pick(found[.protein]).map { Num.text($0) } ?? ""
        out.carbs = pick(found[.carbs]).map { Num.text($0) } ?? ""
        out.fat = pick(found[.fat]).map { Num.text($0) } ?? ""
        out.energy = ""; out.kj = false
        if let e = found[.energy] {
            let kcal = e.filter { ["kcal", "cal"].contains($0.unit) }, kj = e.filter { $0.unit == "kj" }, plain = e.filter { $0.unit.isEmpty }
            if let v = pick(kcal) { out.energy = Num.text(v) }
            else if !plain.isEmpty, kj.isEmpty || energyText.contains("cal") {
                // "Energía kJ / kcal  586 / 140": el chico son las kcal
                if plain.count >= 2, abs(max(plain[0].v, plain[1].v) / max(1, min(plain[0].v, plain[1].v)) - kJ) < 0.15 { out.energy = Num.text(min(plain[0].v, plain[1].v)) }
                else if let v = pick(plain) { out.energy = Num.text(v); out.kj = energyText.contains("kj") && !energyText.contains("cal") }
            } else if let v = pick(kj) { out.energy = Num.text(v); out.kj = true }
        }
        // Una bolsa grande no se come entera: ahí conviene anotar por porción.
        if let g = found[.pack]?.first?.v, g > 0, g <= 120 { out.unit = "paquete"; out.unitG = Num.text(g) }
        else { out.unit = "porción"; out.unitG = usePortion ? "" : out.serving }
        return out
    }
}
