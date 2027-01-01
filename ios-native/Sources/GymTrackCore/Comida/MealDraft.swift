// La ventana "Añadir comida" sin pantalla (meal.js): se arma la lista de
// alimentos con su peso o cantidad y todo se guarda junto. Nada queda anotado
// hasta commit().
import Foundation

extension Food {
    public struct Row: Hashable, Identifiable, Sendable {
        public var id: String                 // llave de la fila
        public var entryId: String?           // ya anotado
        public var meal: String?              // nil = alimento nuevo: va al tiempo elegido
        public var touched = false, gone = false
        public var what: Eaten
        public var unit: Unit?
        public var byQty: Bool
        public var amount: String             // lo escrito: gramos, o cantidad si byQty
        public var proteinText: String, kcalText: String
        var base: Eaten?                      // con gramos pero sin valores por 100 g: en proporción

        public init(_ w: Eaten, entryId: String? = nil, meal: String? = nil, empty: Bool = false) {
            id = entryId ?? Food.newId(); self.entryId = entryId; self.meal = meal
            what = w; unit = w.food?.unit
            byQty = (w.qty ?? 0) != 0 && unit != nil
            amount = byQty ? Food.qtyText(w.qty ?? 0) : w.grams.map(Food.text) ?? ""
            proteinText = empty ? "" : Food.text(w.protein); kcalText = empty ? "" : Food.text(w.kcal)
            base = w.food == nil && (w.grams ?? 0) > 0 ? w : nil
        }
        public var byAmount: Bool { what.food != nil || base != nil }
        public var blank: Bool { !byAmount && what.name.trimmingCharacters(in: .whitespaces).isEmpty && proteinText.isEmpty && kcalText.isEmpty }
        public var title: String {
            let n = what.name.trimmingCharacters(in: .whitespaces)
            return n.isEmpty ? (byAmount ? "Alimento" : "Alimento a mano") : n
        }
        // "100 g · 12,6 g proteína · 143 kcal"
        public var macrosText: String {
            ([byQty ? "\(Food.text(what.grams ?? 0)) g" : "", "\(Food.text(what.protein)) g proteína", "\(Food.big(what.kcal)) kcal"])
                .filter { !$0.isEmpty }.map { $0.replacingOccurrences(of: " ", with: "\u{00a0}") }.joined(separator: " · ")
        }
        // Recalcula con lo escrito.
        public mutating func recalc() {
            touched = true
            guard byAmount else {
                what.protein = min(9_999, max(0, Num.parse(proteinText) ?? 0))      // un número enorme cerraría la app
                what.kcal = min(99_999, max(0, Num.parse(kcalText) ?? 0)).rounded()
                return
            }
            let n = max(0, Num.parse(amount) ?? 0)
            let g = byQty ? n * (unit?.g ?? 0) : n
            what.grams = r1(g)
            if unit != nil { what.qty = byQty ? n : nil; what.countable = true }
            if let f = what.food {
                let m = f.macros(g)
                what.protein = m.protein; what.kcal = m.kcal; what.carbs = m.carbs; what.fat = m.fat
            } else if let b = base, let bg = b.grams, bg > 0 {
                let k = g / bg
                what.protein = r1(b.protein * k); what.kcal = (b.kcal * k).rounded()
                what.carbs = b.carbs.map { r1($0 * k) }; what.fat = b.fat.map { r1($0 * k) }
            }
        }
        // Peso ↔ cantidad: lo que se comió queda igual, cambia cómo se escribe.
        public mutating func setMode(byQty on: Bool) {
            guard let unit, on != byQty else { return }
            byQty = on; touched = true
            if (Num.parse(amount) ?? 0) > 0 {
                let g = what.grams ?? 0
                amount = on ? Food.qtyText(max(0.1, r1(g / unit.g))) : Food.text(g)
                what.qty = on ? Num.parse(amount) : nil
            } else { amount = ""; what.qty = nil }
            what.countable = true
        }
        // Lo que se guarda.
        var data: Eaten {
            var w = what
            let n = w.name.trimmingCharacters(in: .whitespaces)
            w.name = n.isEmpty ? "Comida" : String(n.prefix(80))
            w.countable = unit != nil
            w.qty = unit != nil && byQty ? w.qty : nil
            return w
        }
    }

    public struct Draft: Hashable, Sendable {
        public static let otherName = "Otra comida"
        public let day: String
        public private(set) var meal: String
        public var isOther = false            // un tiempo con nombre propio
        public var otherName = ""
        public var rows: [Row]
        // Al cambiar un tiempo ya anotado, el nombre queda fijo.
        public let locked: Bool

        public init(_ log: Log, day: String = Dates.iso(), meal: String? = nil, now: Date = Date()) {
            self.day = day
            let m = Food.standard(meal) ?? Food.guessMeal(now)
            self.meal = m
            let list = Food.entries(log, day).map { Row($0.what, entryId: $0.id, meal: $0.mealName) }
            rows = list
            locked = meal != nil && list.contains { Food.sameMeal($0.meal, m) }
        }
        public var current: String { isOther ? (Food.standard(otherName) ?? Draft.otherName) : meal }
        public var word: String { Food.mealWord(current) }
        // Los tiempos para elegir: los de siempre y otros ya usados ese día.
        public var mealNames: [String] {
            var out = Food.meals.map(\.name)
            for n in rows.filter({ $0.entryId != nil }).compactMap(\.meal) + [meal] where !out.contains(where: { Food.sameMeal($0, n) }) { out.append(n) }
            return out
        }
        public mutating func pick(meal name: String) { isOther = false; meal = name }
        public func isHere(_ r: Row) -> Bool { r.meal == nil || Food.sameMeal(r.meal, current) }
        public var shown: [Row] { rows.filter { !$0.gone && isHere($0) } }
        public var filled: [Row] { shown.filter { !$0.blank } }
        public var dirty: Bool { rows.contains { $0.entryId != nil ? $0.gone || $0.touched : !$0.gone && !$0.blank } }
        // Se quitó todo lo que tenía: Guardar pasa a ser Borrar.
        public var wiped: Bool { shown.isEmpty && rows.contains { $0.gone && $0.entryId != nil && Food.sameMeal($0.meal, current) } }
        public var protein: Double { shown.reduce(0) { $0 + $1.what.protein } }
        public var kcal: Double { shown.reduce(0) { $0 + $1.what.kcal } }

        // Nuevo desde la lista o USDA, con el cuadro vacío. Devuelve su llave.
        @discardableResult public mutating func add(_ f: Item, log: Log) -> String {
            var item = f
            if item.src == nil { item.src = Food.builtinSource }
            var r = Row(Eaten(item, grams: 0))
            r.amount = ""
            r.byQty = Draft.startsByQty(item, log)
            rows.append(r)
            return r.id
        }
        // Repetir: con la misma cantidad de la otra vez.
        public mutating func add(_ list: [Eaten]) { rows += list.map { Row($0) } }
        @discardableResult public mutating func addManual(_ name: String) -> String {
            let r = Row(Eaten(name: name.trimmingCharacters(in: .whitespaces)), empty: true)
            rows.append(r)
            return r.id
        }
        // Como se anotó la última vez. La primera: por cantidad, menos la carne,
        // que cambia mucho de tamaño y se pesa.
        static func startsByQty(_ f: Item, _ log: Log) -> Bool {
            guard let u = f.unit else { return false }
            let last = log.entries.filter { $0.what.food?.id == f.id && $0.what.countable }.max { ($0.createdAt ?? 0) < ($1.createdAt ?? 0) }
            if let last { return (last.what.qty ?? 0) != 0 }
            return !["bistec", "pechuga"].contains(u.one)
        }
        public mutating func update(_ id: String, _ change: (inout Row) -> Void) {
            if let i = rows.firstIndex(where: { $0.id == id }) { change(&rows[i]) }
        }
        // Cambió un producto propio: las filas que todavía no se guardaron toman sus datos.
        public mutating func refresh(_ f: Item) {
            for i in rows.indices where rows[i].entryId == nil && !rows[i].gone && rows[i].what.food?.id == f.id {
                let same = rows[i].unit == f.unit
                rows[i].what.food = f; rows[i].what.name = f.n; rows[i].unit = f.unit
                if rows[i].byQty, !same { rows[i].byQty = false; rows[i].amount = rows[i].what.grams.map { $0 > 0 ? Food.text($0) : "" } ?? "" }
                rows[i].recalc()
            }
        }
        public mutating func move(_ id: String, to meal: String) { update(id) { $0.meal = meal; $0.touched = true } }

        // Lo que falta antes de guardar.
        public func problem(_ list: [Row]? = nil) -> Problem? {
            for r in list ?? rows.filter({ !$0.gone && ($0.entryId != nil || !$0.blank) }) {
                if r.entryId != nil && !r.touched { continue }
                if r.byAmount, (Num.parse(r.amount) ?? 0) <= 0 { return Problem("Poné \(r.byQty ? "la cantidad" : "los gramos") de \(r.title).", row: r.id) }
                // Lo más fácil de confundir: escribir los gramos estando en cantidad.
                if r.byQty, (r.what.qty ?? 0) > 30, let u = r.unit { return Problem("¿\(r.amount) \(u.many)? Si es el peso, tocá “g”.", row: r.id) }
                if r.blank { return Problem("Escribí qué comiste o sus números.", row: r.id) }
            }
            return nil
        }
        // Pasa la lista a lo guardado. Solo toca lo que cambió acá.
        public func commit(to log: inout Log, now: Date = Date()) {
            let target = Food.standard(current) ?? Draft.otherName
            let mine = Dictionary(rows.compactMap { r in r.entryId.map { ($0, r) } }, uniquingKeysWith: { a, _ in a })
            log.entries.removeAll { mine[$0.id]?.gone == true }
            for i in log.entries.indices {
                guard let r = mine[log.entries[i].id], r.touched else { continue }
                log.entries[i].what = r.data; log.entries[i].meal = r.meal
            }
            let ms = (now.timeIntervalSince1970 * 1000).rounded()
            for (n, r) in rows.filter({ $0.entryId == nil && !$0.gone && !$0.blank }).enumerated() {
                log.entries.append(Entry(date: day, meal: r.meal ?? target, createdAt: ms + Double(n), what: r.data))
            }
        }
        // "Mis comidas": una con el mismo nombre se reemplaza.
        public func saveTemplate(_ name: String, in log: inout Log, now: Date = Date()) -> String {
            let clean = String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(40))
            let final = clean.isEmpty ? current : clean
            let t = Saved(name: final, items: filled.map(\.data), createdAt: (now.timeIntervalSince1970 * 1000).rounded())
            log.saved = Array(([t] + log.saved.filter { !Food.sameMeal($0.name, final) }).prefix(20))
            return final
        }
    }
}
