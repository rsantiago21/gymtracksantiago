// Plan de comida: qué se come cada día para llegar a las calorías y la proteína,
// con los alimentos de la app. Versión Swift de js/features/food/plan-data.js: si
// cambia una, cambia la otra (PlanComidaTests compara las dos). Los platos están en
// MealPlanData.swift, que sale de la web.
import Foundation

extension Food {
    // Lo que se guarda: las respuestas, los cambios de plato y, si se pegó un texto, ese
    // plan. Los platos de cada día no se guardan: salen siempre iguales de la fecha.
    public struct MealPlan: Codable, Hashable, Sendable {
        public enum Kind: String, Codable, Sendable { case auto, text }
        public var kind: Kind
        public var meals = 4, avoid: [String] = [], words = "", easy = false
        public var swaps: [String: [String: String]] = [:]       // día: [comida: plato]
        public var text: TextPlan?
        public init(kind: Kind = .auto, meals: Int = 4, avoid: [String] = [], words: String = "", easy: Bool = false) {
            self.kind = kind; self.meals = meals; self.avoid = avoid; self.words = words; self.easy = easy
        }
        enum CodingKeys: String, CodingKey { case kind, meals, avoid, words, easy, swaps, text }
        public init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            kind = try c.decode(Kind.self, forKey: .kind)
            meals = (try? c.decode(Int.self, forKey: .meals)) ?? 4
            avoid = (try? c.decode([String].self, forKey: .avoid)) ?? []
            words = (try? c.decode(String.self, forKey: .words)) ?? ""
            easy = (try? c.decode(Bool.self, forKey: .easy)) ?? false
            swaps = (try? c.decode([String: [String: String]].self, forKey: .swaps)) ?? [:]
            text = try? c.decode(TextPlan.self, forKey: .text)
        }
        // Los cambios de plato de días que ya pasaron no hacen falta.
        public mutating func tidy(today: String = Dates.iso()) { swaps = swaps.filter { $0.key >= today } }
    }

    struct Dish: Hashable, Sendable {
        struct Part: Hashable, Sendable { let food: String, base, min, max: Double, unit: Bool }
        let id, name: String
        let kind: Character                // D desayuno, F almuerzo o cena, M merienda
        let easy: Bool                     // sin cocinar, o se consigue en una soda
        let plant, vegan: Bool             // sin carne, huevo ni lácteos; solo si no come nada de eso
        let parts: [Part]
    }
    struct Slot: Sendable { let name: String, kind: Character, share: Double }
    public struct AvoidGroup: Identifiable, Hashable, Sendable { public let id, label: String; let words: [String], except: String }
    public static var planMealCounts: [Int] { planMeals.keys.sorted() }

    // ---------- Lo que no se come ----------
    static func sameWord(_ a: String, _ b: String) -> Bool { a == b || a == b + "s" || b == a + "s" || a == b + "es" || b == a + "es" }
    static func tokens(_ s: String) -> [String] {
        searchKey(s).split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init)
    }
    private static let foodWords: [String: [String]] = hayById.mapValues(tokens)
    static func wordsOf(_ f: Item) -> [String] { foodWords[f.id] ?? tokens(f.n) }

    public struct AvoidWord: Hashable, Sendable { public let text: String, foods: [Item] }
    // Lo escrito en "Otros", separado por comas. Sin foods, no coincide con nada.
    public static func avoidWords(_ text: String) -> [AvoidWord] {
        text.split(whereSeparator: { ",;\n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map { t in
            let ws = tokens(t).filter { !["de", "la", "el", "con", "y", "los", "las"].contains($0) }
            guard !ws.isEmpty else { return AvoidWord(text: t, foods: []) }
            return AvoidWord(text: t, foods: foods.filter { f in let h = wordsOf(f); return ws.allSatisfy { w in h.contains { sameWord($0, w) } } })
        }
    }
    static func avoidedFoods(_ p: MealPlan) -> Set<String> {
        var out = Set<String>()
        for g in avoidGroups where p.avoid.contains(g.id) {
            for f in foods {
                let h = wordsOf(f)
                if h.contains(where: { x in g.words.contains { sameWord(x, $0) } }), g.except.isEmpty || !h.contains(g.except) { out.insert(f.id) }
            }
        }
        for w in avoidWords(p.words) { out.formUnion(w.foods.map(\.id)) }
        return out
    }

    // Platos de una clase que se pueden comer. Los dos primeros alimentos mandan: si no se
    // come uno, el plato no va; si es otro, se saca del plato.
    static func dishes(_ kind: Character, _ p: MealPlan, _ bad: Set<String>) -> [Dish] {
        let usable = allDishes.filter { d in d.kind == kind && d.parts.prefix(2).allSatisfy { byId[$0.food] != nil && !bad.contains($0.food) } }
        let whole = usable.filter { d in d.parts.allSatisfy { !bad.contains($0.food) } }
        var list = whole.count >= 3 ? whole : usable
        let strong = list.filter { !(p.meals <= 3 ? $0.plant : $0.vegan) }
        if strong.count >= 3 { list = strong }
        let easy = p.easy ? list.filter(\.easy) : []
        return easy.count >= 2 ? easy : list
    }
    private static func pool(_ kind: Character, _ p: MealPlan, _ bad: Set<String>) -> [Dish] {
        for k in [kind, "F", "D", "M"] { let l = dishes(k, p, bad); if !l.isEmpty { return l } }
        return []
    }

    // ---------- Un día ----------
    public static func dayNumber(_ iso: String) -> Int {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return 0 }
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        let d = c.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) ?? Date(timeIntervalSince1970: 0)
        return Int((d.timeIntervalSince1970 / 86400).rounded())
    }
    struct Chosen { let slot: Slot, dish: Dish?, options: Int }
    static func dayDishes(_ day: String, _ p: MealPlan, _ swaps: [String: String], _ bad: Set<String>) -> [Chosen] {
        let n = dayNumber(day)
        var used: [String] = [], mains: [String] = [], seen: [Character: Int] = [:]
        return (planMeals[p.meals] ?? planMeals[4]!).map { s in
            let pool = pool(s.kind, p, bad)
            guard !pool.isEmpty else { return Chosen(slot: s, dish: nil, options: 0) }
            let nth = (seen[s.kind] ?? -1) + 1
            seen[s.kind] = nth
            let from = ((n + nth * (pool.count / 2)) % pool.count + pool.count) % pool.count
            let turn = pool.indices.map { pool[(from + $0) % pool.count] }
            // Ni el mismo plato ni la misma carne dos veces en el día, si se puede.
            let dish = pool.first { $0.id == swaps[s.name] }
                ?? turn.first { !used.contains($0.id) && !mains.contains($0.parts[0].food) }
                ?? turn.first { !used.contains($0.id) } ?? turn[0]
            used.append(dish.id); mains.append(dish.parts[0].food)
            return Chosen(slot: s, dish: dish, options: pool.count)
        }
    }
    // El plato que sigue al tocar "Cambiar": el próximo que no esté ya ese día.
    public static func nextDish(_ day: String, _ p: MealPlan, meal: String) -> String? {
        let bad = avoidedFoods(p), list = dayDishes(day, p, p.swaps[day] ?? [:], bad)
        guard let i = list.firstIndex(where: { $0.slot.name == meal }), let now = list[i].dish else { return nil }
        let pool = pool(list[i].slot.kind, p, bad)
        let others = list.enumerated().filter { $0.offset != i }.compactMap { $0.element.dish?.id }
        let at = pool.firstIndex { $0.id == now.id } ?? -1
        for k in 1..<max(1, pool.count) {
            let d = pool[(at + k) % pool.count]
            if !others.contains(d.id) { return d.id }
        }
        return nil
    }

    // Ajusta las cantidades para que el día dé las metas. goal: lo que falta por comer;
    // full: la meta del día entero. Prueba subir o bajar cada alimento un paso, y cambiar uno
    // por otro, y se queda con lo que más acerca, hasta que nada mejora.
    struct Fit { let meal: Int, food: Item, unit: Bool, unitG, step: Double; var g: Double; let base, min, max: Double }
    static func fitDay(_ meals: [Chosen], goal: (kcal: Double, protein: Double), full: (kcal: Double, protein: Double), bad: Set<String>) -> [[Fit]] {
        var items: [Fit] = []
        for (mi, m) in meals.enumerated() {
            for x in m.dish?.parts ?? [] {
                guard let food = byId[x.food], !bad.contains(x.food) else { continue }
                let g = x.unit ? food.unit?.g ?? food.u?.grams ?? 50 : 1
                let step = x.unit ? g : x.max <= 50 ? 5 : 10
                items.append(Fit(meal: mi, food: food, unit: x.unit, unitG: g, step: step, g: x.base * g, base: x.base * g, min: x.min * g, max: x.max * g))
            }
        }
        var all = 0.0
        for m in meals { all += m.slot.share }
        if all == 0 { all = 1 }
        var K = [Double](repeating: 0, count: meals.count), P = 0.0
        func k(_ i: Int) -> Double { items[i].food.kcal * items[i].g / 100 }
        func p(_ i: Int) -> Double { items[i].food.p * items[i].g / 100 }
        for i in items.indices { K[items[i].meal] += k(i); P += p(i) }
        func cost() -> Double {
            var sum = 0.0, e = 0.0
            for m in K.indices {
                sum += K[m]
                let d = (K[m] - meals[m].slot.share / all * goal.kcal) / full.kcal
                e += 2 * d * d
            }
            let dk = (sum - goal.kcal) / full.kcal, dp = (P - goal.protein) / full.protein
            let ek = 40 * dk * dk, ep = (dp < 0 ? 20 : 1.5) * dp * dp
            e += ek + ep
            for i in items { let w = i.max - i.min, d = (i.g - i.base) / (w == 0 ? 1 : w); e += 0.03 * d * d }
            return e
        }
        func move(_ i: Int, _ s: Double) {
            K[items[i].meal] -= k(i); P -= p(i)
            items[i].g += s * items[i].step
            K[items[i].meal] += k(i); P += p(i)
        }
        func can(_ i: Int, _ s: Double) -> Bool { let g = items[i].g + s * items[i].step; return g >= items[i].min - 0.001 && g <= items[i].max + 0.001 }
        var now = cost()
        for _ in 0..<400 {
            var best: [(Int, Double)] = [], low = now - 1e-9
            for a in items.indices {
                for s in [1.0, -1.0] where can(a, s) {
                    move(a, s)
                    var c = cost()
                    if c < low { low = c; best = [(a, s)] }
                    for b in items.indices where b != a && can(b, -s) {
                        move(b, -s)
                        c = cost()
                        if c < low { low = c; best = [(a, s), (b, -s)] }
                        move(b, s)
                    }
                    move(a, -s)
                }
            }
            if best.isEmpty { break }
            for (i, s) in best { move(i, s) }
            now = cost()
        }
        return meals.indices.map { m in items.filter { $0.meal == m && $0.g > 0.5 } }
    }

    public struct PlannedMeal: Hashable, Identifiable, Sendable {
        public var name: String, title: String       // title: el plato, o vacío
        public var dish: String?, options = 0, done = false
        public var items: [Eaten]
        public var id: String { name }
        public var kcal: Double { items.reduce(0) { $0 + $1.kcal }.rounded() }
        public var protein: Double { r1(items.reduce(0) { $0 + $1.protein }) }
        public var label: String { title.isEmpty ? items.map(\.name).map(Food.short).joined(separator: ", ") : title }
    }
    // "Arroz blanco, cocido" → "Arroz blanco"
    public static func short(_ name: String) -> String { name.split(separator: ",").first.map(String.init) ?? name }

    public struct PlanGoal: Hashable, Sendable { public var kcal, protein: Double; public var raised: Bool }
    // El plan nunca baja del gasto en reposo, aunque la meta puesta a mano sea menor.
    public static func planGoal(_ g: DayGoals, _ t: Targets) -> PlanGoal? {
        let kcal = (g.kcal ?? 0) > 0 ? g.kcal! : t.ok ? t.kcal : 0, protein = (g.protein ?? 0) > 0 ? g.protein! : t.ok ? t.protein : 0
        guard kcal > 0, protein > 0 else { return nil }
        let least = t.ok ? (t.ree / 10).rounded() * 10 : t.profile.sex == "f" ? 1200 : 1500
        return PlanGoal(kcal: max(kcal, least), protein: protein, raised: kcal < least - 5)
    }

    public struct EatenSoFar: Sendable {
        public var names: [String], kcal, protein: Double
        public init(names: [String] = [], kcal: Double = 0, protein: Double = 0) { self.names = names; self.kcal = kcal; self.protein = protein }
    }
    // El día armado. Lo que ya se anotó no se planea y el resto se ajusta a lo que falta.
    static func buildDay(_ day: String, _ p: MealPlan, _ goal: PlanGoal, eaten: EatenSoFar = .init()) -> [PlannedMeal] {
        let bad = avoidedFoods(p), had = Set(eaten.names.map { $0.lowercased() })
        let list = dayDishes(day, p, p.swaps[day] ?? [:], bad)
        let open = list.filter { !had.contains($0.slot.name.lowercased()) }
        let fit = fitDay(open, goal: (max(0, goal.kcal - eaten.kcal), max(0, goal.protein - eaten.protein)), full: (goal.kcal, goal.protein), bad: bad)
        var at = 0
        return list.map { c in
            let done = had.contains(c.slot.name.lowercased())
            var items: [Eaten] = []
            if !done {
                items = fit[at].map { x in Eaten(x.food, grams: (x.g * 10).rounded() / 10, qty: x.unit ? (x.g / x.unitG).rounded() : nil) }
                at += 1
            }
            // El nombre del plato deja de servir si le falta algo.
            let whole = c.dish.map { d in d.parts.allSatisfy { !bad.contains($0.food) } } ?? false
            return PlannedMeal(name: c.slot.name, title: whole ? c.dish!.name : "", dish: c.dish?.id, options: c.options, done: done, items: items)
        }
    }

    // ---------- Para la pantalla ----------
    public struct PlanDay: Sendable {
        public var meals: [PlannedMeal] = [], missing: [String] = []
        public var goal: PlanGoal?
        public var targets: Targets
        public var auto: Bool
        public var eaten = EatenSoFar()
        init(goal: PlanGoal?, targets: Targets, auto: Bool) { self.goal = goal; self.targets = targets; self.auto = auto }
        public var kcal: Double { meals.reduce(0) { $0 + ($1.done ? 0 : $1.kcal) } + eaten.kcal }
        public var protein: Double { r1(meals.reduce(0) { $0 + ($1.done ? 0 : $1.protein) } + eaten.protein) }
        public var empty: Bool { meals.allSatisfy { $0.items.isEmpty && !$0.done } }
    }
    public static func planDay(_ log: Log, db: Database, day: String = Dates.iso(), today: String = Dates.iso()) -> PlanDay? {
        guard let plan = log.plan else { return nil }
        let t = computeTargets(log, db: db, today: today, day: day), eff = effectiveGoals(log.goals, t)
        var out = PlanDay(goal: planGoal(eff, t), targets: t, auto: eff.auto)
        let logged = entries(log, day)
        var names: [String] = []
        for e in logged where !names.contains(e.mealName) { names.append(e.mealName) }
        out.eaten = EatenSoFar(names: names, kcal: logged.reduce(0) { $0 + $1.what.kcal }.rounded(), protein: r1(logged.reduce(0) { $0 + $1.what.protein }))
        if plan.kind == .text {
            out.meals = (plan.text?.day(day)?.meals ?? []).map { m in PlannedMeal(name: m.name, title: "", done: names.contains { sameMeal($0, m.name) }, items: m.items) }
        } else if let g = out.goal {
            out.meals = buildDay(day, plan, g, eaten: day <= today ? out.eaten : .init())
        } else { out.missing = t.missing }
        return out
    }
    // La comida que toca ahora: la de esta hora si falta, la que sigue, o la última que faltó.
    public static func nextPlanned(_ d: PlanDay, now: Date = Date()) -> PlannedMeal? {
        let h = hour(now)
        var at = 0.0, open: [(PlannedMeal, Double)] = []
        for m in d.meals {
            at = m.name == "Media mañana" ? 10.5 : meals.first { $0.name == m.name }?.at ?? at + 0.1
            if !m.done && !m.items.isEmpty { open.append((m, at)) }
        }
        return (open.first { $0.1 >= h - 2.5 } ?? open.last)?.0
    }
    // Anota una comida del plan. Devuelve los ids, para deshacer.
    public static func logPlanned(_ m: PlannedMeal, in log: inout Log, day: String = Dates.iso(), now: Date = Date()) -> [String] {
        let ms = (now.timeIntervalSince1970 * 1000).rounded()
        let rows = m.items.enumerated().map { n, w -> Entry in
            var w = w
            if w.food != nil, w.food?.src == nil { w.food?.src = builtinSource }
            return Entry(date: day, meal: m.name, createdAt: ms + Double(n), what: w)
        }
        log.entries += rows
        return rows.map(\.id)
    }
}
