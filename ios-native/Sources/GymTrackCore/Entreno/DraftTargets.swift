// Lo que la rutina pide en cada ejercicio, leído de los ajustes:
// settings.routinePlans (plan por ciclos) y settings.routineSets (series y
// reps puestas a mano). Mismas cuentas que routine-plan.js y routine-sets.js.
// TODO (al unir con la rama de rutinas): puede pasar a usar RoutineSets y
// RoutinePlan de Core/Rutinas; mientras tanto lee los ajustes por su cuenta.
import Foundation

// Lo que toca en una serie. El peso va en kg.
public struct DraftTarget: Codable, Hashable, Sendable {
    public var w: Double?, reps: Int?, repsMax: Int?, sec: Int?, secMax: Int?
    public init(w: Double? = nil, reps: Int? = nil, repsMax: Int? = nil, sec: Int? = nil, secMax: Int? = nil) {
        self.w = w; self.reps = reps; self.repsMax = repsMax; self.sec = sec; self.secMax = secMax
    }
    public var repsText: String { reps.map { r in repsMax.map { "\(r)-\($0)" } ?? "\(r)" } ?? "" }
    public var secText: String { sec.map { s in secMax.map { "\(s)-\($0)" } ?? "\(s)" } ?? "" }
    // "60 kg × 8-10", "8-10 reps", "30 s" o "".
    public func text(_ u: Units) -> String {
        if sec != nil { return "\(secText) s" }
        let weight = w.map { $0 > 0 ? u.fine($0) + " " + u.label : "" } ?? ""
        if !weight.isEmpty && !repsText.isEmpty { return "\(weight) × \(repsText)" }
        return !weight.isEmpty ? weight : (repsText.isEmpty ? "" : "\(repsText) reps")
    }
    // Sin escribir nada: lo de la vez anterior si cae dentro de la meta; si no, el número más bajo.
    static func value(_ lo: Int, _ hi: Int?, _ prev: Int?) -> Int {
        if let hi, let prev, prev >= lo, prev <= hi { return prev }
        return lo
    }
}

public extension Units {
    // Para el entreno, sin perder decimales de los discos chicos: 62,25 kg.
    func fineValue(_ kg: Double) -> Double { isLb ? Units.round(kg * Units.lbPerKg, 1) : Units.round(kg, 2) }
    func fine(_ kg: Double) -> String { Num.text(fineValue(kg), max: 2) }
}

public struct PlannedExercise: Hashable, Sendable {
    public var targets: [DraftTarget]?     // una por serie
    public var sets: Int?                  // cuántas series, si la rutina lo dice
    public var planInfo: String?           // "Ciclo 1 de 4 · ..." si viene del plan
    public var label: String               // "4 × 8-10", "3 × 30 s", "4 series" o ""
}

public enum RoutineReader {
    public static func planned(_ ex: Exercise, in routine: Routine, db: Database, settings: Settings, now: Date = Date()) -> PlannedExercise? {
        if let p = plan(routine, settings), let (t, info) = planTargets(p, ex, units: Units(settings.units), now: now) {
            let reps = t.compactMap(\.reps).filter { $0 > 0 }
            let list = Set(reps).count > 1 ? reps.map(String.init).joined(separator: "/") : reps.first.map(String.init) ?? ""
            return PlannedExercise(targets: t, sets: t.count, planInfo: info, label: list.isEmpty ? "\(t.count) series" : "\(t.count) × \(list)")
        }
        guard let e = entry(settings["routineSets"][String(routine.id)]["ex"], ex, db), ex.type != "cardio" else { return nil }
        let sets = e["sets"].number.flatMap { $0 >= 1 ? min(20, Int($0)) : nil }
        let r = range(ex.type == "time" ? e["sec"] : e["reps"])
        if sets == nil && r == nil { return nil }
        var t = DraftTarget()
        if let r {
            if ex.type == "time" { t.sec = r.0; t.secMax = r.1 > r.0 ? r.1 : nil } else { t.reps = r.0; t.repsMax = r.1 > r.0 ? r.1 : nil }
        }
        let goal = t.sec != nil ? "\(t.secText) s" : t.repsText
        let label = sets != nil && !goal.isEmpty ? "\(sets!) × \(goal)"
            : !goal.isEmpty ? (t.sec != nil ? goal : "\(goal) reps") : "\(sets!) \(sets == 1 ? "serie" : "series")"
        return PlannedExercise(targets: [t], sets: sets, planInfo: nil, label: label)
    }

    // Lo guardado para un ejercicio: por id; si no, el otro con el mismo nombre; si no, por nombre.
    private static func entry(_ saved: JSON, _ ex: Exercise, _ db: Database) -> JSON? {
        guard let map = saved.object, !map.isEmpty else { return nil }
        if let e = map[String(ex.id)] { return e }
        let n = ex.name.lowercased()
        for x in db.exercises where x.name.lowercased() == n { if let e = map[String(x.id)] { return e } }
        return map.first { k, v in v["n"].string == n && !db.exercises.contains { String($0.id) == k } }?.value
    }
    // "8-10" → (8, 10). Acepta también un número suelto.
    static func range(_ j: JSON) -> (Int, Int)? {
        let s = j.string ?? j.int.map(String.init) ?? ""
        let n = s.split { !("0"..."9").contains($0) }.compactMap { Int($0) }.filter { $0 > 0 }.prefix(2)
        guard let lo = n.min(), let hi = n.max() else { return nil }
        return (lo, hi)
    }

    // ---------- Plan por ciclos ----------
    static func plan(_ r: Routine, _ s: Settings) -> JSON? {
        let p = s["routinePlans"][String(r.id)]
        if p["enabled"].bool != true || (p["phases"].array ?? []).isEmpty { return Optional.none }
        return p
    }
    static func list(_ j: JSON) -> [Double] {
        (j.string ?? j.number.map { Num.text($0, max: 4) } ?? "").split(separator: "/").compactMap { Num.parse(String($0)) }.filter { $0 > 0 }
    }
    static func phase(_ plan: JSON, now: Date) -> (index: Int, phase: JSON, total: Int, next: Date, started: Bool) {
        let phases = plan["phases"].array ?? [], len = max(1, Int((plan["cycleDays"].number ?? 15).rounded()))
        let start = Dates.startOfDay(plan["startDate"].string.flatMap(Dates.day) ?? now)
        let days = Dates.calendar.dateComponents([.day], from: start, to: Dates.startOfDay(now)).day ?? 0
        if days < 0 { return (0, phases[0], phases.count, start, false) }
        let n = days / len, i = n % phases.count
        return (i, phases[i], phases.count, Dates.addDays(start, (n + 1) * len), true)
    }
    static func planLabel(_ plan: JSON, now: Date) -> String {
        let c = phase(plan, now: now)
        if !c.started { return "Ciclo 1 de \(c.total) · empieza el \(dayMonth(c.next))" }
        let reps = list(c.phase["reps"]).map { Num.text($0, max: 2) }.joined(separator: "/"), pct = list(c.phase["pct"]).map { Num.text($0, max: 2) }.joined(separator: "/")
        let sets = Num.text(c.phase["sets"].number ?? 1)
        return "Ciclo \(c.index + 1) de \(c.total) · \(sets)×\(reps.isEmpty ? "?" : reps)\(pct.isEmpty ? "" : " al \(pct)%") · cambia el \(dayMonth(c.next))"
    }
    private static let short: DateFormatter = { let f = DateFormatter(); f.locale = Dates.locale; f.dateFormat = "d MMM"; return f }()
    private static func dayMonth(_ d: Date) -> String { short.string(from: d).replacingOccurrences(of: ".", with: "") }

    static func planTargets(_ plan: JSON, _ ex: Exercise, units: Units, now: Date) -> ([DraftTarget], String)? {
        guard ex.type != "time", ex.type != "cardio" else { return nil }
        let p = phase(plan, now: now).phase
        let n = max(1, Int((p["sets"].number ?? 1).rounded())), reps = list(p["reps"]), pct = list(p["pct"])
        let ref = plan["refs"][ex.name.lowercased()].number.flatMap { $0 > 0 ? $0 : nil }
        func pick(_ l: [Double], _ i: Int) -> Double? { l.isEmpty ? nil : l[min(i, l.count - 1)] }
        let targets = (0..<n).map { i -> DraftTarget in
            var w: Double?
            if ex.type == "weight", let ref, let k = pick(pct, i) { w = roundToPlates(ref * k / 100, units) }
            return DraftTarget(w: w, reps: pick(reps, i).map { Int($0.rounded()) })
        }
        var info = planLabel(plan, now: now)
        if ex.type == "weight" && ref == nil { info += " · sin peso de referencia" }
        return (targets, info)
    }
    // Al disco más cercano, en la unidad que se usa.
    static func roundToPlates(_ kg: Double, _ u: Units) -> Double {
        let step = u.isLb ? 5.0 : 2.5
        return u.toKg((u.display(kg) / step).rounded() * step)
    }
}
