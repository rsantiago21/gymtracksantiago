// Metas diarias de calorías y proteína según el cuerpo y el objetivo, y
// escaneos corporales (targets.js).
//  - Con escaneo: Katch-McArdle, reposo = 370 + 21,6 × masa libre de grasa.
//  - Sin escaneo: Mifflin-St Jeor (peso, altura, edad y sexo).
//  - Gasto diario = reposo × actividad. Definir −20 %, Mantener 0, Subir +10 %.
//  - Un corte puede llevar su propio déficit y una fecha de fin (lo propone el coach
//    y se aplica con un toque): al pasar la fecha vuelve la meta anterior. Nunca más
//    de maxDeficit ni por debajo del gasto en reposo.
import Foundation

extension Food {
    public enum GoalKind: String, Codable, CaseIterable, Identifiable, Sendable {
        case cut, maintain, bulk
        public var id: String { rawValue }
        public var label: String { switch self { case .cut: return "Definir"; case .maintain: return "Mantener"; case .bulk: return "Subir" } }
        var adj: Double { switch self { case .cut: return -0.20; case .maintain: return 0; case .bulk: return 0.10 } }
        var perLean: Double { self == .cut ? 2.6 : 2.2 }
        var perWeight: Double { switch self { case .cut: return 2.0; case .maintain: return 1.6; case .bulk: return 1.8 } }
        // Objetivo del Perfil → el de comida.
        static func from(profile goal: String?) -> GoalKind {
            if goal == "lose_fat" { return .cut }
            return ["build_muscle", "powerbuilding", "gain_strength"].contains(goal ?? "") ? .bulk : .maintain
        }
    }
    public static let activities: [(id: String, label: String, factor: Double)] = [
        ("sedentary", "Sedentario", 1.2), ("light", "Ligero", 1.375), ("moderate", "Moderado", 1.55), ("active", "Activo", 1.725), ("very_active", "Muy activo", 1.9),
    ]

    public struct TargetSettings: Codable, Hashable, Sendable {
        public var goal: String?, activity: String?
        // Corte con fecha: kcal de déficit por día, último día, objetivo que vuelve
        // después y si antes las metas eran a mano.
        public var deficit: Double?, until: String?, next: String?, manual: Bool?
        public init(goal: String? = nil, activity: String? = nil, deficit: Double? = nil, until: String? = nil, next: String? = nil, manual: Bool? = nil) {
            self.goal = goal; self.activity = activity; self.deficit = deficit; self.until = until; self.next = next; self.manual = manual
        }
        // Qué vale en una fecha: un corte con fin deja de valer al pasar ese día.
        func on(_ day: String) -> (settings: TargetSettings, ended: Bool) {
            guard let u = until, day > u else { return (self, false) }
            return (TargetSettings(goal: next, activity: activity, manual: manual), true)
        }
    }

    // Escaneo corporal (InBody o similar). Pesos en kg.
    public struct Scan: Codable, Hashable, Identifiable, Sendable {
        public var id: String, date: String
        public var weight, bodyFat, lean, muscle, visceral, water: Double?
        public var note: String?, createdAt: Double?
        public init(id: String = "s" + Food.newId().dropFirst(), date: String, weight: Double? = nil, bodyFat: Double? = nil, lean: Double? = nil,
                    muscle: Double? = nil, visceral: Double? = nil, water: Double? = nil, note: String? = nil, createdAt: Double? = nil) {
            self.id = id; self.date = date; self.weight = weight; self.bodyFat = bodyFat; self.lean = lean
            self.muscle = muscle; self.visceral = visceral; self.water = water; self.note = note; self.createdAt = createdAt
        }
        enum CodingKeys: String, CodingKey {
            case id, date, weight = "weight_kg", bodyFat = "body_fat_pct", lean = "lean_kg", muscle = "muscle_kg", visceral, water = "water_pct", note, createdAt = "created_at"
        }
        // Masa libre de grasa: la anotada o peso × (1 − % de grasa).
        public var leanMass: Double? {
            if let l = lean, l > 0 { return l }
            if let w = weight, let bf = bodyFat, w > 0, bf > 0, bf < 70 { return Food.fixed(w * (1 - bf / 100), 1) }
            return nil
        }
        public func summary(_ u: Units) -> String {
            var bits: [String] = []
            if let w = weight { bits.append(u.full(w)) }
            if let b = bodyFat { bits.append("\(Food.big(b)) % grasa") }
            if let l = leanMass { bits.append("libre de grasa \(u.full(l))") }
            if let m = muscle { bits.append("músculo \(u.full(m))") }
            if let v = visceral { bits.append("visceral \(Food.big(v))") }
            if let w = water { bits.append("agua \(Food.big(w)) %") }
            if let n = note, !n.isEmpty { bits.append(n) }
            return bits.joined(separator: " · ")
        }
    }
    // Lo escrito en el formulario (en la unidad que se ve) → escaneo o error.
    public static func makeScan(date: String, weight: Double?, bodyFat: Double?, lean: Double?, muscle: Double?, visceral: Double?, water: Double?,
                                note: String, units: Units) -> Result<Scan, Problem> {
        let all = [weight, bodyFat, lean, muscle, visceral, water]
        if all.allSatisfy({ $0 == nil }) { return .failure(.init("Anotá al menos un dato del escaneo.")) }
        if all.contains(where: { ($0 ?? 0) < 0 }) { return .failure(.init("Los números no pueden ser negativos.")) }
        if let b = bodyFat, b >= 70 { return .failure(.init("Revisá el % de grasa.")) }
        if let w = water, w > 100 { return .failure(.init("Revisá el % de agua.")) }
        func pos(_ v: Double?) -> Double? { v.flatMap { $0 > 0 ? $0 : nil } }
        func kg(_ v: Double?) -> Double? { pos(v).map { fixed(units.toKg($0), 1) } }
        let text = note.trimmingCharacters(in: .whitespaces)
        let s = Scan(date: date, weight: kg(weight), bodyFat: pos(bodyFat), lean: kg(lean), muscle: kg(muscle), visceral: pos(visceral), water: pos(water),
                     note: text.isEmpty ? nil : text, createdAt: Date().timeIntervalSince1970 * 1000)
        if let l = s.lean, let w = s.weight, l >= w { return .failure(.init("La masa libre de grasa debe ser menor que el peso.")) }
        return .success(s)
    }
    public struct Problem: Error, Hashable, Sendable {
        public var text: String, row: String?
        public init(_ text: String, row: String? = nil) { self.text = text; self.row = row }
    }

    // ---------- Cálculo ----------
    public struct Targets: Hashable, Sendable {
        public var goal: GoalKind, activity: String?, factor: Double?, age: Int?
        public var weight: Double?, scan: Scan?, lean: Double?, profile: UserProfile
        public var byScan: Bool
        public var missing: [String]
        public var ree = 0.0, tdee = 0.0, kcal = 0.0, protein = 0.0
        public var floored = false
        public var proteinPerKg = 0.0, proteinBase = 0.0
        public var weeklyKg = 0.0, targetKg: Double?, weeks: Int?
        public var deficit: Double?, limit = 0.0                 // el del corte, y lo más que se permite
        public var until: String?, next: GoalKind?, manualAfter = false
        public var ok: Bool { missing.isEmpty }
    }

    static func age(_ birthdate: String?, today: String) -> Int? {
        guard let b = birthdate?.prefix(10).split(separator: "-").compactMap({ Int($0) }), b.count == 3 else { return nil }
        let t = today.split(separator: "-").compactMap { Int($0) }
        guard t.count == 3 else { return nil }
        return t[0] - b[0] - ((t[1], t[2]) < (b[1], b[2]) ? 1 : 0)
    }

    // Lo más que se puede bajar por día: 750 kcal o un cuarto del gasto diario, lo que sea
    // menos. Nada si es menor de edad o su peso ya está bajo.
    static func maxDeficit(tdee: Double, age: Int?, weight: Double?, height: Double?) -> Double {
        if let age, age < 18 { return 0 }
        if let w = weight, let h = height, h > 0, w / ((h / 100) * (h / 100)) < 18.5 { return 0 }
        return min(750, (tdee * 0.25 / 10).rounded(.down) * 10)
    }

    // settings: probar otras metas sin guardarlas (lo que propone el coach).
    public static func computeTargets(_ log: Log, db: Database, today: String = Dates.iso(), day: String? = nil, settings other: TargetSettings? = nil) -> Targets {
        let p = db.profile, scans = sortedScans(log)
        let (set, ended) = (other ?? log.targets).on(day ?? today)
        let goal = set.goal.flatMap(GoalKind.init) ?? .from(profile: p.goal)
        let activity = set.activity ?? p.activityLevel
        let factor = activities.first { $0.id == activity }?.factor
        let years = age(p.birthdate, today: today)
        // El peso más nuevo: anotado en Progreso o en un escaneo.
        let weights = db.bodyweight.reversed().filter { $0.weight > 0 }.map { ($0.date, $0.weight) } + scans.filter { ($0.weight ?? 0) > 0 }.map { ($0.date, $0.weight!) }
        var last: (String, Double)?
        for w in weights where last == nil || w.0 > last!.0 { last = w }
        let scan = scans.first { $0.leanMass != nil }, lean = scan?.leanMass

        var t = Targets(goal: goal, activity: activity, factor: factor, age: years, weight: last?.1, scan: scan, lean: lean, profile: p, byScan: lean != nil, missing: [])
        t.until = set.until
        if set.until != nil { t.next = set.next.flatMap(GoalKind.init) ?? .from(profile: p.goal) }
        t.manualAfter = ended && set.manual == true
        if factor == nil { t.missing.append("nivel de actividad") }
        if let lean {
            t.ree = (370 + 21.6 * lean).rounded()
        } else {
            let height = p.heightCm ?? 0, sex = p.sex ?? ""
            if last == nil { t.missing.append("peso") }
            if height <= 0 { t.missing.append("altura") }
            if years == nil { t.missing.append("fecha de nacimiento") }
            if sex.isEmpty { t.missing.append("sexo") }
            if t.missing.isEmpty, let w = last?.1, let years { t.ree = (10 * w + 6.25 * height - 5 * Double(years) + (sex == "m" ? 5 : -161)).rounded() }
        }
        guard t.ok, let factor else { return t }

        t.tdee = (t.ree * factor).rounded()
        t.limit = maxDeficit(tdee: t.tdee, age: years, weight: last?.1, height: p.heightCm)
        if goal == .cut, let d = set.deficit, d > 0 { t.deficit = min(d, t.limit) }
        t.kcal = ((t.deficit.map { t.tdee - $0 } ?? t.tdee * (1 + goal.adj)) / 10).rounded() * 10
        if goal == .cut, t.kcal < t.ree { t.kcal = (t.ree / 10).rounded() * 10; t.floored = true }
        t.proteinPerKg = lean != nil ? goal.perLean : goal.perWeight
        t.proteinBase = lean ?? last?.1 ?? 0
        t.protein = (t.proteinBase * t.proteinPerKg / 5).rounded() * 5
        t.weeklyKg = fixed((t.kcal - t.tdee) * 7 / 7700, 2)            // 7700 kcal ≈ 1 kg
        t.targetKg = db.goals.targetWeightKg
        if let target = t.targetKg, target > 0, let w = last?.1, t.weeklyKg != 0 {
            let diff = target - w
            if (diff < 0) == (t.weeklyKg < 0), abs(diff) >= 0.5 { t.weeks = Int((diff / t.weeklyKg).rounded(.up)) }
        }
        return t
    }
    public static func sortedScans(_ log: Log) -> [Scan] {
        log.scans.enumerated().sorted { a, b in a.element.date != b.element.date ? a.element.date > b.element.date : a.offset < b.offset }.map(\.element)
    }

    // Las calculadas si están en automático (o no hay a mano); si no, las de a mano.
    public static func effectiveGoals(_ g: Goals, _ t: Targets?) -> DayGoals {
        let manual = (g.protein ?? 0) > 0 || (g.kcal ?? 0) > 0
        if t?.manualAfter == true, manual { return DayGoals(protein: g.protein, kcal: g.kcal) }
        if g.auto == true || (g.auto != false && !manual), let t, t.ok { return DayGoals(protein: t.protein, kcal: t.kcal, auto: true) }
        return DayGoals(protein: g.protein, kcal: g.kcal)
    }

    // ---------- El cálculo, paso a paso ----------
    public struct Step: Hashable, Sendable { public var text: String, value: String, note: String }
    public static func steps(_ t: Targets, units u: Units) -> [Step] {
        guard t.ok, let factor = t.factor else { return [] }
        func num(_ v: Double, _ d: Int = 0) -> String { big(v, max: d) }
        var out: [Step] = []
        if t.byScan, let lean = t.lean, let scan = t.scan {
            out.append(Step(text: "Masa libre de grasa:", value: u.full(lean), note: "(escaneo del \(Dates.day(scan.date).map(Dates.long) ?? scan.date))"))
            out.append(Step(text: "Gasto en reposo (Katch-McArdle): 370 + 21,6 × \(num(lean, 1)) =", value: "\(num(t.ree)) kcal", note: ""))
        } else {
            let man = t.profile.sex == "m"
            out.append(Step(text: "Peso \(u.full(t.weight ?? 0)) · altura \(num(t.profile.heightCm ?? 0, 1)) cm · \(t.age ?? 0) años · \(man ? "hombre" : "mujer")", value: "", note: ""))
            out.append(Step(text: "Gasto en reposo (Mifflin-St Jeor): 10 × peso + 6,25 × altura − 5 × edad \(man ? "+ 5" : "− 161") =", value: "\(num(t.ree)) kcal", note: ""))
        }
        let act = activities.first { $0.id == t.activity }?.label ?? ""
        out.append(Step(text: "Gasto diario: \(num(t.ree)) × \(Num.text(factor, max: 3)) (\(act)) =", value: "\(num(t.tdee)) kcal", note: ""))
        let adj = t.deficit != nil ? "−\(num(t.deficit!)) kcal" : t.goal.adj == 0 ? "sin ajuste" : "\(t.goal.adj > 0 ? "+" : "−")\(Int((abs(t.goal.adj) * 100).rounded())) %"
        out.append(Step(text: "\(t.goal.label): \(adj) =", value: "\(num(t.kcal)) kcal", note: t.floored ? "(subida a tu gasto en reposo para no bajar de ahí)" : ""))
        out.append(Step(text: "Proteína: \(Num.text(t.proteinPerKg)) g × \(num(t.proteinBase, 1)) kg \(t.byScan ? "de masa libre de grasa" : "de peso") =", value: "\(num(t.protein)) g", note: ""))
        return out
    }
    // "Corte de 750 kcal al día hasta el 14 de enero. Después vuelve a Subir."
    private static let monthNames = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]
    public static func cutText(_ t: Targets) -> String {
        if t.deficit == nil && t.until == nil { return "" }
        let what = (t.goal == .cut ? "Corte" : t.goal.label) + (t.deficit.map { " de \(big($0, max: 0)) kcal al día" } ?? "")
        guard let u = t.until?.split(separator: "-").compactMap({ Int($0) }), u.count == 3, (1...12).contains(u[1]) else { return what + "." }
        return "\(what) hasta el \(u[2]) de \(monthNames[u[1] - 1]). Después vuelve a \((t.next ?? .maintain).label)."
    }

    // ---------- Lo que propone el coach ----------
    // Los ajustes que quedarían al aplicarla. today: el primer día del corte.
    public static func proposed(_ p: GoalProposal, _ log: Log, db: Database, today: String = Dates.iso()) -> TargetSettings {
        let now = log.targets
        var s = TargetSettings(goal: p.goal.rawValue, activity: now.activity)
        if p.goal == .cut, p.deficit > 0 { s.deficit = p.deficit }
        if p.days > 0 {
            let (live, ended) = now.on(today), dated = now.until != nil && !ended
            s.until = shift(today, p.days - 1)
            // Si ya había un corte con fecha, lo que vuelve después es lo de antes de ese corte.
            s.next = dated ? now.next : live.goal
            let g = log.goals, hand = (g.protein ?? 0) > 0 || (g.kcal ?? 0) > 0
            if dated ? now.manual == true : hand && !effectiveGoals(g, computeTargets(log, db: db, today: today)).auto { s.manual = true }
        }
        return s
    }
    public static func pace(_ t: Targets, units u: Units) -> String {
        guard t.weeklyKg != 0 else { return "Con esto tu peso debería mantenerse." }
        let week = big(u.isLb ? u.display(abs(t.weeklyKg)) : abs(t.weeklyKg), max: 2)
        var s = "A este ritmo podrías \(t.weeklyKg < 0 ? "bajar" : "subir") cerca de \(week) \(u.label) por semana."
        if let w = t.weeks, let kg = t.targetKg { s += " Para llegar a \(u.full(kg)): \(w == 1 ? "una semana" : "unas \(w) semanas")." }
        return s + " Es una estimación: ajustá si en 2–3 semanas el peso no se mueve como esperás."
    }
}
