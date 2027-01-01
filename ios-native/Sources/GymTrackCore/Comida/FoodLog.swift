// Lo que se come: qué se guarda, los tiempos de comida y las cuentas del día
// (js/features/food/data.js). El archivo tiene la misma forma que en la web.
import Foundation

extension Food {
    // Un alimento con su cantidad. En lo que se anotó por cantidad, qty tiene el
    // número (2 huevos); countable recuerda que se eligió entre peso y cantidad.
    public struct Eaten: Codable, Hashable, Sendable {
        public var name: String
        public var grams: Double?
        public var protein: Double, kcal: Double
        public var carbs: Double?, fat: Double?
        public var food: Item?
        public var qty: Double?
        public var countable: Bool
        public init(name: String, grams: Double? = nil, protein: Double = 0, kcal: Double = 0, carbs: Double? = nil, fat: Double? = nil,
                    food: Item? = nil, qty: Double? = nil, countable: Bool = false) {
            self.name = name; self.grams = grams; self.protein = protein; self.kcal = kcal
            self.carbs = carbs; self.fat = fat; self.food = food; self.qty = qty; self.countable = countable
        }
        // Cantidad de un alimento de la lista.
        public init(_ f: Item, grams: Double, qty: Double? = nil) {
            let m = f.macros(grams)
            self.init(name: f.n, grams: Food.r1(grams), protein: m.protein, kcal: m.kcal, carbs: m.carbs, fat: m.fat,
                      food: f, qty: qty, countable: f.unit != nil)
        }
        enum K: String, CodingKey { case name, grams, protein = "protein_g", kcal, carbs = "carbs_g", fat = "fat_g", food, qty }
        public init(from d: Decoder) throws {
            let c = try d.container(keyedBy: K.self)
            name = (try? c.decode(String.self, forKey: .name)) ?? ""
            grams = try? c.decode(Double.self, forKey: .grams)
            protein = (try? c.decode(Double.self, forKey: .protein)) ?? 0
            kcal = (try? c.decode(Double.self, forKey: .kcal)) ?? 0
            carbs = try? c.decode(Double.self, forKey: .carbs)
            fat = try? c.decode(Double.self, forKey: .fat)
            food = try? c.decode(Item.self, forKey: .food)
            qty = try? c.decode(Double.self, forKey: .qty)
            countable = c.contains(.qty)
        }
        public func encode(to e: Encoder) throws {
            var c = e.container(keyedBy: K.self)
            try c.encode(name, forKey: .name); try c.encode(grams, forKey: .grams)
            try c.encode(protein, forKey: .protein); try c.encode(kcal, forKey: .kcal)
            try c.encode(carbs, forKey: .carbs); try c.encode(fat, forKey: .fat)
            try c.encode(food, forKey: .food)
            if countable { try c.encode(qty, forKey: .qty) }
        }
        // Cuánto se comió, como se anotó: "2 huevos", "150 g" o nada (a mano).
        public var amountText: String {
            if let q = qty, q != 0, let u = food?.unit { return "\(Food.qtyText(q)) \(q <= 1 ? u.one : u.many)" }
            if let g = grams, g != 0 { return "\(Food.text(g)) g" }
            return ""
        }
    }

    public struct Entry: Codable, Hashable, Identifiable, Sendable {
        public var id: String
        public var date: String                // "AAAA-MM-DD"
        public var meal: String?
        public var createdAt: Double?          // milisegundos, como en la web
        public var what: Eaten
        public init(id: String = Food.newId(), date: String, meal: String?, createdAt: Double?, what: Eaten) {
            self.id = id; self.date = date; self.meal = meal; self.createdAt = createdAt; self.what = what
        }
        enum K: String, CodingKey { case id, date, meal, createdAt = "created_at" }
        public init(from d: Decoder) throws {
            let c = try d.container(keyedBy: K.self)
            id = try c.decode(String.self, forKey: .id); date = try c.decode(String.self, forKey: .date)
            meal = try? c.decode(String.self, forKey: .meal); createdAt = try? c.decode(Double.self, forKey: .createdAt)
            what = try Eaten(from: d)
        }
        public func encode(to e: Encoder) throws {
            try what.encode(to: e)
            var c = e.container(keyedBy: K.self)
            try c.encode(id, forKey: .id); try c.encode(date, forKey: .date)
            try c.encodeIfPresent(meal, forKey: .meal); try c.encodeIfPresent(createdAt, forKey: .createdAt)
        }
        public var mealName: String { Food.standard(meal) ?? Food.guessMeal(createdAt.map(Food.date) ?? Date()) }
    }

    // Una comida guardada en "Mis comidas" para repetirla.
    public struct Saved: Codable, Hashable, Identifiable, Sendable {
        public var id: String, name: String, items: [Eaten], createdAt: Double?
        public init(id: String = Food.newId(), name: String, items: [Eaten], createdAt: Double?) {
            self.id = id; self.name = name; self.items = items; self.createdAt = createdAt
        }
        enum CodingKeys: String, CodingKey { case id, name, items, createdAt = "created_at" }
        public var kcal: Double { items.reduce(0) { $0 + $1.kcal }.rounded() }
    }

    // Metas puestas a mano, o auto = las calculadas (Targets.swift).
    public struct Goals: Codable, Hashable, Sendable {
        public var protein: Double?, kcal: Double?, auto: Bool?
        public init(protein: Double? = nil, kcal: Double? = nil, auto: Bool? = nil) { self.protein = protein; self.kcal = kcal; self.auto = auto }
        enum CodingKeys: String, CodingKey { case protein = "protein_g", kcal, auto }
    }

    // Todo lo de comida que se guarda en el teléfono.
    public struct Log: Codable, Hashable, Sendable {
        public var entries: [Entry] = []
        public var goals = Goals()
        public var saved: [Saved] = []
        public var foods: [Product] = []       // productos propios, de una etiqueta
        public var targets = TargetSettings()
        public var scans: [Scan] = []
        public var plan: MealPlan?
        public init() {}
        enum K: String, CodingKey { case entries, goals, saved, foods, targets, scans, plan }
        private struct Safe<T: Codable>: Decodable { let v: T?; init(from d: Decoder) throws { v = try? T(from: d) } }
        // Si algo suelto viene mal, no se pierde lo demás.
        public init(from d: Decoder) throws {
            let c = try d.container(keyedBy: K.self)
            func list<T: Codable>(_ k: K, _ t: T.Type) -> [T] { ((try? c.decode([Safe<T>].self, forKey: k)) ?? []).compactMap(\.v) }
            entries = list(.entries, Entry.self); saved = list(.saved, Saved.self); foods = list(.foods, Product.self); scans = list(.scans, Scan.self)
            goals = (try? c.decode(Goals.self, forKey: .goals)) ?? Goals()
            targets = (try? c.decode(TargetSettings.self, forKey: .targets)) ?? TargetSettings()
            plan = try? c.decode(MealPlan.self, forKey: .plan)
        }
        public func encode(to e: Encoder) throws {
            var c = e.container(keyedBy: K.self)
            try c.encode(entries, forKey: .entries); try c.encode(goals, forKey: .goals); try c.encode(saved, forKey: .saved); try c.encode(foods, forKey: .foods)
            try c.encode(targets, forKey: .targets); try c.encode(scans, forKey: .scans)
            try c.encodeIfPresent(plan, forKey: .plan)
        }
    }

    public static func newId() -> String {
        "f" + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36) + String(UInt32.random(in: 0...1_679_615), radix: 36)
    }
    static func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }

    // ---------- Tiempos de comida ----------
    // La hora típica: ordena los tiempos del día y es la que se anota en Salud.
    public static let meals: [(name: String, at: Double)] = [("Desayuno", 8), ("Almuerzo", 12.5), ("Merienda", 16), ("Cena", 19.5)]
    static func hour(_ d: Date) -> Double {
        let c = Dates.calendar.dateComponents([.hour, .minute], from: d)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
    }
    public static func guessMeal(_ d: Date = Date()) -> String {
        let h = hour(d)
        if h < 4 { return "Cena" }
        if h < 10.5 { return "Desayuno" }
        if h < 15 { return "Almuerzo" }
        return h < 18 ? "Merienda" : "Cena"
    }
    public static func cleanMeal(_ name: String?) -> String {
        let v = String((name ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(30))
        return v.prefix(1).uppercased() + v.dropFirst()
    }
    // Nombre ordenado ("cena" → "Cena"), o nil si está vacío.
    public static func standard(_ name: String?) -> String? {
        let m = cleanMeal(name)
        return m.isEmpty ? nil : meals.first { $0.name.lowercased() == m.lowercased() }?.name ?? m
    }
    public static func sameMeal(_ a: String?, _ b: String?) -> Bool { (a ?? "").lowercased() == (b ?? "").lowercased() }
    // Para los botones: "Guardar cena"; un nombre propio queda como se escribió.
    public static func mealWord(_ name: String) -> String { meals.contains { $0.name == name } ? name.lowercased() : name }

    public struct Meal: Hashable, Identifiable, Sendable {
        public var name: String, items: [Entry], at: Double
        public var id: String { name.lowercased() }
        public var protein: Double { items.reduce(0) { $0 + $1.what.protein } }
        public var kcal: Double { items.reduce(0) { $0 + $1.what.kcal } }
    }
    public static func groupByMeal(_ list: [Entry]) -> [Meal] {
        var out: [Meal] = []
        for e in list {
            let name = e.mealName
            if let i = out.firstIndex(where: { $0.id == name.lowercased() }) { out[i].items.append(e) } else { out.append(Meal(name: name, items: [e], at: 24)) }
        }
        for i in out.indices {
            if let std = meals.first(where: { $0.name == out[i].name }) { out[i].at = std.at }
            else if let first = out[i].items.compactMap(\.createdAt).min() {
                let h = hour(date(first))
                out[i].at = h < 4 ? h + 24 : h                        // lo de madrugada va al final del día
            }
        }
        return out.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element)
    }

    // ---------- Resúmenes ----------
    public struct DayGoals: Hashable, Sendable {
        public var protein: Double?, kcal: Double?, auto: Bool
        public init(protein: Double? = nil, kcal: Double? = nil, auto: Bool = false) { self.protein = protein; self.kcal = kcal; self.auto = auto }
        public var isEmpty: Bool { (protein ?? 0) <= 0 && (kcal ?? 0) <= 0 }
    }
    public struct Day: Hashable, Sendable {
        public var day: String, items: [Entry], meals: [Meal], goals: DayGoals
        public var protein, kcal, carbs, fat: Double
        public var hasMacros: Bool { items.contains { $0.what.carbs != nil || $0.what.fat != nil } }
        public var kcalLeft: Double? { goals.kcal.map { ($0 - kcal).rounded() } }
    }
    public struct DayTotal: Hashable, Identifiable, Sendable {
        public var day: String, protein, kcal: Double, count: Int
        public var id: String { day }
    }

    // Totales y metas de un día. targets: las metas calculadas (computeTargets).
    public static func daySummary(_ log: Log, day: String = Dates.iso(), targets: Targets? = nil) -> Day {
        let items = entries(log, day)
        func sum(_ f: (Eaten) -> Double) -> Double { items.reduce(0) { $0 + f($1.what) } }
        return Day(day: day, items: items, meals: groupByMeal(items), goals: effectiveGoals(log.goals, targets),
                   protein: sum(\.protein), kcal: sum(\.kcal), carbs: sum { $0.carbs ?? 0 }, fat: sum { $0.fat ?? 0 })
    }
    static func entries(_ log: Log, _ day: String) -> [Entry] {
        log.entries.enumerated().filter { $0.element.date == day }
            .sorted { ($0.element.createdAt ?? 0, $0.offset) < ($1.element.createdAt ?? 0, $1.offset) }.map(\.element)
    }
    // Proteína y kcal de los últimos n días (el último es hoy).
    public static func lastDays(_ log: Log, _ n: Int = 7, today: String = Dates.iso()) -> [DayTotal] {
        let first = shift(today, -(n - 1))
        let by = Dictionary(grouping: log.entries.filter { $0.date >= first && $0.date <= today }, by: \.date)
        return (0..<n).map { i in
            let d = shift(first, i), items = by[d] ?? []
            return DayTotal(day: d, protein: items.reduce(0) { $0 + $1.what.protein }, kcal: items.reduce(0) { $0 + $1.what.kcal }, count: items.count)
        }
    }
    // Lo último que se comió, sin repetir nombres.
    public static func recent(_ log: Log, limit: Int = 6) -> [Entry] {
        var seen = Set<String>(), out: [Entry] = []
        for e in log.entries.sorted(by: { ($0.createdAt ?? 0) > ($1.createdAt ?? 0) }) {
            let k = e.what.name.trimmingCharacters(in: .whitespaces).lowercased()
            if !k.isEmpty, seen.insert(k).inserted { out.append(e) }
            if out.count == limit { break }
        }
        return out
    }

    // ---------- Fechas ----------
    public static func shift(_ iso: String, _ days: Int) -> String { Dates.day(iso).map { Dates.iso(Dates.addDays($0, days)) } ?? iso }
    public static func dateLabel(_ iso: String, today: String = Dates.iso()) -> String {
        if iso == today { return "Hoy" }
        if iso == shift(today, -1) { return "Ayer" }
        return Dates.day(iso).map(Dates.weekDayMonth) ?? iso
    }
}
