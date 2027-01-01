// Un plan de comida escrito o pegado → días, comidas y alimentos de la app.
// Versión Swift de js/features/food/plan-text.js: si cambia una, cambia la otra
// (PlanComidaTests compara las dos). Lo que no se reconoce queda a la vista para elegirlo:
// nada se adivina en silencio y nada se guarda hasta tocar "Usar este plan".
import Foundation

extension Food {
    // ---------- Lo que se guarda ----------
    public struct TextPlan: Codable, Hashable, Sendable {
        public struct Meal: Codable, Hashable, Sendable { public var name: String, items: [Eaten] }
        public struct Day: Codable, Hashable, Sendable {
            public var on: [Int]?, label: String, meals: [Meal]          // on: 0 = lunes; nil = se repiten en orden
            public init(on: [Int]?, label: String, meals: [Meal]) { self.on = on; self.label = label; self.meals = meals }
        }
        public var start: String, days: [Day]
        public init(start: String, days: [Day]) { self.start = start; self.days = days }
        // Con días de la semana, el que la nombra; sin ellos, en orden desde que empezó.
        public func day(_ iso: String) -> Day? {
            guard !days.isEmpty else { return nil }
            if days.contains(where: { $0.on != nil }) {
                let dow = (dayNumber(iso) + 3) % 7                        // 1970-01-01 fue jueves
                return days.last { $0.on?.contains(dow) == true }
            }
            return days[((dayNumber(iso) - dayNumber(start)) % days.count + days.count) % days.count]
        }
    }

    // ---------- Lo leído, para revisar ----------
    public struct ReadItem: Hashable, Identifiable, Sendable {
        public var id = UUID()
        public var text: String, food: Item?
        public var sure = false, about = false                           // about: el peso es aproximado
        public var grams: Double?, qty: Double?
        public var hand: Macros?                                         // números puestos a mano
        public var ready: Bool { hand != nil || (food != nil && (grams ?? 0) > 0) }
        public var eaten: Eaten {
            if let h = hand { return Eaten(name: text, protein: h.protein, kcal: h.kcal) }
            guard let f = food else { return Eaten(name: text) }
            return Eaten(f, grams: grams ?? 0, qty: qty)
        }
    }
    public struct ReadMeal: Hashable, Sendable { public var name: String, items: [ReadItem] }
    public struct ReadDay: Hashable, Sendable {
        public var on: [Int]?, label = "", meals: [ReadMeal] = []
        public var title: String {
            let n = ["Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado", "Domingo"]
            guard let on else { return label.isEmpty ? "Todos los días" : label }
            if on.count == 7 { return "Todos los días" }
            if on.count > 2, zip(on, on.dropFirst()).allSatisfy({ $1 == $0 + 1 }) { return "\(n[on[0]]) a \(n[on.last!].lowercased())" }
            let names = on.enumerated().map { $0.offset == 0 ? n[$0.element] : n[$0.element].lowercased() }
            return names.count > 1 ? names.dropLast().joined(separator: ", ") + " y " + names.last! : names.first ?? ""
        }
    }
    public struct ReadPlan: Hashable, Sendable {
        public var days: [ReadDay]
        public init(days: [ReadDay]) { self.days = days }
        public var items: [ReadItem] { days.flatMap(\.meals).flatMap(\.items) }
        public var left: Int { items.filter { !$0.ready }.count }
        public mutating func update(_ change: (inout ReadItem) -> Void) {
            for d in days.indices { for m in days[d].meals.indices { for i in days[d].meals[m].items.indices { change(&days[d].meals[m].items[i]) } } }
        }
        // El mismo texto sin resolver se arregla de una vez en todos los días.
        public mutating func resolve(_ item: ReadItem, _ change: (inout ReadItem) -> Void) {
            let key = item.text.lowercased()
            update { if $0.id == item.id || ($0.text.lowercased() == key && !$0.ready) { change(&$0) } }
        }
        public mutating func remove(_ id: UUID) {
            for d in days.indices {
                for m in days[d].meals.indices { days[d].meals[m].items.removeAll { $0.id == id } }
                days[d].meals.removeAll { $0.items.isEmpty }
            }
            days.removeAll { $0.meals.isEmpty }
        }
        public func plan(start: String = Dates.iso()) -> TextPlan {
            TextPlan(start: start, days: days.map { d in
                TextPlan.Day(on: d.on, label: d.label, meals: d.meals.map { m in TextPlan.Meal(name: m.name, items: m.items.map(\.eaten)) })
            })
        }
    }

    public enum MealText {
        typealias Rx = RoutineText.Rx
        static let dayNames = ["lunes", "martes", "miercoles", "jueves", "viernes", "sabado", "domingo"]
        static let mealWords: [(String, String)] = [
            ("media manana", "Media mañana"), ("merienda de la manana", "Media mañana"), ("merienda am", "Media mañana"), ("snack am", "Media mañana"), ("snack de la manana", "Media mañana"),
            ("desayuno", "Desayuno"), ("almuerzo", "Almuerzo"), ("merienda", "Merienda"), ("cafe de la tarde", "Merienda"), ("media tarde", "Merienda"), ("snack", "Merienda"), ("colacion", "Merienda"),
            ("cena", "Cena"), ("comida", "Almuerzo"), ("pre entreno", "Pre-entreno"), ("preentreno", "Pre-entreno"), ("post entreno", "Post-entreno"), ("postentreno", "Post-entreno"), ("antes de dormir", "Antes de dormir"),
            ("breakfast", "Desayuno"), ("lunch", "Almuerzo"), ("dinner", "Cena"),
        ]
        struct Measure { let rx: Rx, grams: Double, about: Bool; init(_ p: String, _ g: Double, _ about: Bool = false) { rx = Rx(p); grams = g; self.about = about } }
        static let measures: [Measure] = [
            .init("^(?:kg|kilos?|kilogramos?)$", 1000), .init("^(?:g|gr|grs|gramos?)$", 1), .init("^(?:ml|mililitros?|cc)$", 1), .init("^(?:l|litros?)$", 1000),
            .init("^(?:oz|onzas?)$", 28.35), .init("^(?:lb|lbs|libras?)$", 453.6),
            .init("^(?:cucharaditas?|cdtas?|cditas?|tsp)$", 5, true), .init("^(?:cucharadas?|cdas?|tbsp)$", 15, true),
            .init("^(?:tazas?|cups?)$", 160, true), .init("^(?:vasos?)$", 250, true), .init("^(?:punos?|punados?)$", 30, true),
            .init("^(?:rebanadas?|tajadas?|lonjas?|latas?|unidades?|unidad|uds?|piezas?|porcion|porciones|filetes?|scoops?|medidas?)$", 0),
        ]
        static let numbers: [String: Double] = ["un": 1, "una": 1, "uno": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7, "ocho": 8, "nueve": 9, "diez": 10, "medio": 0.5, "media": 0.5]
        static let fractions: [(String, String)] = [("½", " 1/2 "), ("¼", " 1/4 "), ("¾", " 3/4 "), ("⅓", " 1/3 "), ("⅔", " 2/3 ")]
        static let skip = Set(("de del la el los las con sin y o a al en un una unos unas para por mas tipo estilo plancha horno vapor hervido hervida hervidos hervidas cocido cocida cocidos cocidas " +
            "asado asada asados asadas fresco fresca frescos frescas natural naturales picado picada picados picadas mediano mediana medianos medianas grande grandes pequeno pequena pequenos pequenas " +
            "rallado rallada sal limon gusto opcional aprox aproximadamente cada").split(separator: " ").map(String.init))

        // Una palabra sola que nombra varios: el de siempre. Un suplemento no está en la lista.
        static let usual = ["pollo": "pollo-pechuga-cocida", "carne": "res-magra-cocida", "bistec": "res-magra-cocida", "pescado": "tilapia-cocida", "atun": "atun-agua", "avena": "avena",
                            "queso": "queso-fresco", "leche": "leche-entera", "yogur": "yogur-natural", "jamon": "jamon-pavo", "pan": "pan-blanco"]
        static let notFood = ["proteina", "protein", "whey", "batido", "suplemento"]
        // Cuánto pesa uno, pelado, si el alimento no lo dice. Es aproximado.
        static let one: [String: Double] = ["aguacate": 150, "papa-cocida": 150, "papa-horno": 170, "camote": 130, "tomate": 120, "platano-maduro": 150, "naranja": 130, "mandarina": 90,
                                            "pera": 170, "kiwi": 70, "melocoton": 150, "ciruela": 65, "zanahoria": 60, "guayaba": 90, "chile-dulce": 120]

        static func bare(_ w: String) -> String? {
            var s = w
            if s.hasSuffix("s") { s.removeLast() }
            guard let l = s.last, "aeo".contains(l) else { return nil }
            return String(s.dropLast())
        }
        static func near(_ a: String, _ b: String) -> Bool {
            if sameWord(a, b) { return true }
            guard a.count > 3, b.count > 3, let x = bare(a) else { return false }
            return x == (bare(b) ?? b)
        }
        static func has(_ list: [String], _ w: String) -> Bool { list.contains { near($0, w) } }

        // ---------- Qué alimento es ----------
        struct Indexed { let f: Item, at: Int, own: Bool, name, brand, all: [String] }
        private static let paren = Rx("\\(([^)]*)\\)")
        static let list = index([])
        // own: los productos propios, que van primero.
        static func index(_ own: [Item]) -> [Indexed] { (own + foods).enumerated().map { i, f in
            var seen = Set<String>()
            return Indexed(f: f, at: i, own: i < own.count, name: tokens(f.n), brand: tokens(paren.first(f.n)?[1] ?? ""), all: (i < own.count ? tokens(f.n) : wordsOf(f)).filter { seen.insert($0).inserted })
        }.filter { !$0.name.isEmpty } }
        static func find(_ words: String, _ all: [Indexed]) -> (food: Item, sure: Bool)? {
            let raw = tokens(words), want = raw.filter { w in !skip.contains(w) && !w.allSatisfy(\.isNumber) }
            guard !want.isEmpty else { return nil }
            let index = want.allSatisfy(notFood.contains) ? all.filter(\.own) : all       // un suplemento, solo si agregó el suyo
            let isRaw = raw.contains { ["crudo", "cruda", "crudos", "crudas"].contains($0) }
            if want.count == 1, !isRaw, let id = usual.first(where: { sameWord($0.key, want[0]) })?.value, let f = byId[id] { return (f, true) }
            var best: (Item, Int)?, top = 0.0
            for x in index {
                let hit = want.filter { has(x.all, $0) }.count
                if hit == 0 || (hit < want.count && !has(x.all, want[0])) { continue }
                let inName = want.filter { has(x.name, $0) }.count, first = near(x.name[0], want[0]) ? 1 : 0
                let rawFood = has(x.name, "crudo") || has(x.name, "cruda")
                var score = Double(1000 * hit + 60 * inName + 40 * first - 4 * x.name.count)
                if rawFood != isRaw && rawFood { score -= 30 }
                if !x.brand.isEmpty, !want.contains(where: { has(x.brand, $0) }) { score -= 50 }
                score -= Double(x.at) / 10
                if score > top { top = score; best = (x.f, hit) }
            }
            guard let b = best, b.1 * 2 >= want.count else { return nil }
            return (b.0, b.1 == want.count)
        }

        // ---------- La cantidad ----------
        private static let N = "(\\d+\\s*\\/\\s*\\d+|\\d+(?:[.,]\\d+)?)"
        static let lead = Rx("^\(N)(?:\\s+(\\d+\\s*\\/\\s*\\d+))?(?:\\s*(?:-|–|a)\\s*\(N)(?![\\w/]))?\\s*([a-zñáéíóú]+\\.?)?")
        static let tail = Rx("[\\s:(,–-]+\(N)\\s*(kg|kilos?|g|grs?|gramos?|ml|oz|onzas?|lbs?|libras?|tazas?|cucharadas?|cdas?|cucharaditas?|cdtas?|unidades|unidad|uds?|rebanadas?|tajadas?|latas?|vasos?)\\.?\\)?\\s*$")
        static let kcalNote = Rx("\\(?~?\\s*\\d+(?:[.,]\\d+)?\\s*k?cal(?:or[ií]as)?\\.?\\)?")
        static let spaces = Rx("\\s+"), firstWord = Rx("^([a-z]+)(?=\\s)"), bulletRx = Rx("^[\\s\\-•*·–—>]+"), marks = Rx("\\*\\*|__")
        static func num(_ s: String) -> Double {
            let p = s.split(separator: "/").map { Double($0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) ?? 0 }
            return p.count == 2 ? p[0] / p[1] : p.first ?? 0
        }
        static func measure(_ w: String?) -> Measure? {
            var k = searchKey(w ?? "")
            if k.hasSuffix(".") { k.removeLast() }
            return k.isEmpty ? nil : measures.first { $0.rx.test(k) }
        }
        static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        static func drop(_ s: String, _ n: Int) -> String { (s as NSString).substring(from: n) }
        static func take(_ s: String, _ n: Int) -> String { (s as NSString).substring(to: n) }

        struct Amount { var clean, rest: String, amount: Double?, unit: Measure?, about = false }
        static func amount(_ text: String) -> Amount {
            let clean = trim(marks.replaceAll(bulletRx.replaceFirst(text, "")) { _ in "" })
            var t = clean
            for (a, b) in fractions { t = t.replacingOccurrences(of: a, with: b) }
            t = trim(spaces.replaceAll(kcalNote.replaceAll(t) { _ in " " }) { _ in " " })
            if let w = firstWord.first(t), let n = numbers[w.all.lowercased()] { t = (n == 0.5 ? "0.5" : String(Int(n))) + drop(t, w.range.length) }
            if let m = tail.first(t) {
                var rest = take(t, m.range.location)
                // "1 yogur griego 200 g": manda el peso
                if let l = lead.first(rest), measure(l[4]) == nil { rest = drop(rest, l.range.length - ((l[4] ?? "") as NSString).length) }
                return Amount(clean: clean, rest: rest, amount: num(m[1]!), unit: measure(m[2]))
            }
            guard let m = lead.first(t) else { return Amount(clean: clean, rest: t, amount: nil, unit: nil) }
            var a = num(m[1]!) + (m[2].map(num) ?? 0)
            if let b = m[3] { a = (a + num(b)) / 2 }                       // "150-200 g": la mitad
            let u = measure(m[4])
            return Amount(clean: clean, rest: drop(t, m.range.length - (u == nil ? ((m[4] ?? "") as NSString).length : 0)), amount: a, unit: u, about: m[3] != nil)
        }
        static func read(_ text: String, _ index: [Indexed]) -> ReadItem {
            let a = amount(text), hit = find(a.rest, index)
            return with(a, hit?.food, hit?.sure ?? false)
        }
        // Lo mismo, con el alimento elegido a mano.
        public static func choose(_ text: String, _ food: Item) -> ReadItem { with(amount(text), food, true) }

        private static func with(_ a: Amount, _ food: Item?, _ sure: Bool) -> ReadItem {
            var out = ReadItem(text: a.clean, food: food, sure: sure, about: a.about)
            guard let food, let n = a.amount, n > 0 else { return out }
            let u = food.unit
            var own: (word: String, g: Double, per: Double)?
            if let p = food.u {
                let label = searchKey(p.label), rest = Rx("^\\d+(?:\\/\\d+)?\\s+").replaceFirst(label, "")
                own = (rest.split(separator: " ").first.map(String.init) ?? "", p.grams, label.hasPrefix("1/2") ? 2 : 1)
            }
            if let m = a.unit, m.grams > 0 {
                let name = ["taza", "cucharada", "vaso"].first { m.rx.test($0) }
                // La taza de arroz pesa 160 g: si el alimento dice su medida, vale esa.
                if let name, let o = own, o.word == name { out.grams = r1(n * o.g * o.per); if u != nil { out.qty = n } }
                else { out.grams = r1(n * m.grams); out.about = out.about || m.about }
                return out
            }
            // Por cantidad: "3 huevos", "2 rebanadas de pan"
            if let o = own, o.word != "taza", o.word != "cucharada" { out.grams = r1(n * o.g); if u != nil { out.qty = n } }
            else if n < 20, let g = one[food.id], a.unit == nil || a.unit?.grams == 0 { out.grams = r1(n * g); out.about = true }
            else if a.unit == nil && n >= 20 { out.grams = r1(n); out.about = true }        // "150 arroz": serán gramos
            return out
        }

        // ---------- Renglones ----------
        static let splitRx = Rx("\\s*[;+•]\\s*|(?<!\\d),\\s*|,(?!\\d)\\s*|\\.\\s+(?-i:(?=[A-ZÁÉÍÓÚ\\d]))"), andRx = Rx("\\s+(?:y|con|e|más|mas|and|with)\\s+"), letters = Rx("[a-záéíóúñ]{2}")
        static func line(_ s: String, _ index: [Indexed]) -> [ReadItem] {
            var out: [ReadItem] = [], at = 0
            var parts: [String] = []
            for h in splitRx.hits(s) { parts.append((s as NSString).substring(with: NSRange(location: at, length: h.range.location - at))); at = h.range.location + h.range.length }
            parts.append(drop(s, at))
            next: for part in parts.map(trim) where !part.isEmpty {
                let whole = read(part, index)
                if !whole.sure {
                    for m in andRx.hits(part) {
                        let a = read(take(part, m.range.location), index), rest = line(drop(part, m.range.location + m.range.length), index)
                        if a.food != nil, a.sure, !rest.isEmpty, rest.allSatisfy({ $0.food != nil && $0.sure }) { out.append(a); out += rest; continue next }
                    }
                }
                if letters.test(part) { out.append(whole) }                 // un horario no es comida
            }
            return out
        }

        enum DayHead { case on([Int]), nth(Int) }
        static let nthRx = Rx("^(?:plan |menu )?(?:dia|opcion)\\s*(\\d{1,2})\\b"), allRx = Rx("\\btodos los dias\\b|\\bcada dia\\b|\\bdiario\\b"), endRx = Rx("\\bfin(es)? de semana\\b")
        static func dayHead(_ text: String) -> DayHead? {
            let ws = tokens(text).filter { !["el", "los", "dia", "dias", "y", "plan", "menu"].contains($0) }
            let t = searchKey(text)
            if let m = nthRx.first(t) { return .nth(Int(m[1]!)!) }
            if allRx.test(t) { return .on(Array(0..<7)) }
            if endRx.test(t) && ws.count <= 4 { return .on([5, 6]) }
            if ws.isEmpty { return nil }
            func at(_ w: String) -> Int? { dayNames.firstIndex { $0.hasPrefix(w.prefix(3)) && w.count >= 3 && (w.count == 3 || $0 == w || $0 + "s" == w) } }
            var on: [Int] = [], i = 0
            while i < ws.count {
                guard let d = at(ws[i]) else { return nil }
                if i + 2 < ws.count, ws[i + 1] == "a", let end = at(ws[i + 2]) {
                    var x = d
                    while true { on.append(x); if x == end { break }; x = (x + 1) % 7 }
                    i += 2
                } else { on.append(d) }
                i += 1
            }
            return .on(Array(Set(on)).sorted())
        }

        static let numberedRx = Rx("^\\s*(?:\\d+[.)]\\s+)?"), clockRx = Rx("^\\(?\\d{1,2}(?::\\d{2}|\\s*(?=[ap]\\.?\\s?m))\\s*(?:[ap]\\.?\\s?m\\.?|h|hs)?\\)?\\s*[-–—:|]?\\s*")
        static let hourRx = Rx("^([^:(]+)\\((?:[^)]*)\\)\\s*[:\\-–—]?\\s*"), mealNth = Rx("^comida (\\d)$"), lead2 = Rx("^[\\s\\-–—:]+")
        static func mealHead(_ text: String) -> (name: String, rest: String)? {
            let t = clockRx.replaceFirst(numberedRx.replaceFirst(text, ""), ""), cut = t.firstIndex(of: ":")
            let hour = hourRx.first(t)
            let name = trim(hour?[1] ?? cut.map { String(t[..<$0]) } ?? t)
            let rest = hour.map { drop(t, $0.range.length) } ?? cut.map { String(t[t.index(after: $0)...]) } ?? ""
            let n = tokens(name).joined(separator: " ")
            if let m = mealNth.first(n) { return ("Comida \(m[1]!)", trim(rest)) }
            if let hit = mealWords.first(where: { n == $0.0 || n == $0.0 + "s" }) { return (hit.1, trim(rest)) }
            // "Desayuno 3 huevos", sin dos puntos
            if cut == nil, let open = mealWords.first(where: { $0.0 != "comida" && searchKey(t).hasPrefix($0.0 + " ") }) {
                return (open.1, trim(lead2.replaceFirst(drop(t, open.0.count), "")))
            }
            return nil
        }

        static let headRx = Rx("^[\\s#>]+"), ticks = Rx("\\*\\*|__|`"), endDots = Rx("[:.\\-–—]+$"), bulletLine = Rx("^[-•*·–—]"), bulletOnly = Rx("^[-•*·–—]+\\s*")
        static let noteRx = Rx("^(?:total|calor[ií]as|prote[ií]nas?|macros|kcal|nota|notas|objetivo|meta|plan (?:de comida|alimenticio|alimentario|semanal|nutricional))\\b"), kcalLine = Rx("^\\W*\\d[\\d.,\\s]*k?cal\\b")

        // El texto entero.
        public static func read(plan text: String, own: [Item] = []) -> ReadPlan {
            let index = own.isEmpty ? list : self.index(own)
            var days: [ReadDay] = [], meal: Int?
            func open(_ h: DayHead?) {
                switch h {
                case .on(let d): days.append(ReadDay(on: d))
                case .nth(let n): days.append(ReadDay(on: nil, label: "Día \(n)"))
                case nil: days.append(ReadDay(on: nil))
                }
                meal = nil
            }
            let lines = text.replacingOccurrences(of: "\r", with: "").precomposedStringWithCanonicalMapping.components(separatedBy: "\n")
                .map { trim(ticks.replaceAll(headRx.replaceFirst($0, "")) { _ in "" }) }.filter { !$0.isEmpty }
            for l in lines {
                let bare = trim(endDots.replaceFirst(l, ""))
                if noteRx.test(bare) || kcalLine.test(bare) { continue }
                let bullet = bulletLine.test(l)
                if !bullet, let d = dayHead(bare) { open(d); continue }
                // "Lunes: Desayuno: ..." en el mismo renglón
                var body = l
                if !bullet, let c = l.firstIndex(of: ":"), c > l.startIndex, let d = dayHead(String(l[..<c])) { open(d); body = trim(String(l[l.index(after: c)...])) }
                if let m = mealHead(bulletOnly.replaceFirst(body, "")) {
                    if days.isEmpty { open(nil) }
                    let d = days.count - 1
                    if let i = days[d].meals.firstIndex(where: { $0.name == m.name }) { meal = i } else { days[d].meals.append(ReadMeal(name: m.name, items: [])); meal = days[d].meals.count - 1 }
                    body = m.rest
                }
                // Un renglón suelto antes de la primera comida es el título
                guard !body.isEmpty, let m = meal else { continue }
                days[days.count - 1].meals[m].items += line(body, index)
            }
            for i in days.indices { days[i].meals.removeAll { $0.items.isEmpty } }
            days.removeAll { $0.meals.isEmpty }
            if days.contains(where: { $0.on != nil }) { days.removeAll { $0.on == nil } }
            return ReadPlan(days: days)
        }
    }
}
