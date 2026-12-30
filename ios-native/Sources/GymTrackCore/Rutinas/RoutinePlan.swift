// Plan por ciclos de una rutina (opcional). Versión Swift de routine-plan.js.
// Vive en settings.routinePlans[id de rutina], con la misma forma que la web:
//   { enabled, startDate, cycleDays, phases: [{ sets, reps, pct }], refs: { nombre: kg } }
//
//   if let plan = RoutinePlan.active(for: rutina, settings: store.settings),
//      let t = plan.targets(for: ejercicio, units: store.units) { t.sets ... t.info }
import Foundation

public struct RoutinePlan: Hashable, Sendable {
    public struct Phase: Hashable, Sendable {
        public var sets: Int
        public var reps: String             // "12" o "10/8/6"
        public var pct: String              // "82,5" o "70/75/80"
        public init(sets: Int, reps: String, pct: String) { self.sets = sets; self.reps = reps; self.pct = pct }
        // "4×10 al 70%"
        public var summary: String {
            let r = RoutinePlan.list(reps).map(RoutinePlan.text).joined(separator: "/")
            let p = RoutinePlan.list(pct).map(RoutinePlan.text).joined(separator: "/")
            return "\(sets)×\(r.isEmpty ? "?" : r)\(p.isEmpty ? "" : " al \(p)%")"
        }
    }
    public var enabled: Bool
    public var startDate: String            // "AAAA-MM-DD"
    public var cycleDays: Int
    public var phases: [Phase]
    public var refs: [String: Double]       // nombre en minúsculas → kg (el 100 %)

    public static let defaultPhases = [Phase(sets: 3, reps: "12", pct: "65"), Phase(sets: 4, reps: "10", pct: "70"),
                                       Phase(sets: 4, reps: "8", pct: "75"), Phase(sets: 5, reps: "5", pct: "82,5")]
    public init(enabled: Bool = false, startDate: String = Dates.iso(), cycleDays: Int = 15, phases: [Phase] = RoutinePlan.defaultPhases, refs: [String: Double] = [:]) {
        self.enabled = enabled; self.startDate = startDate; self.cycleDays = cycleDays; self.phases = phases; self.refs = refs
    }

    // MARK: - Leer y guardar

    public init?(json j: JSON) {
        guard j.object != nil else { return nil }
        func text(_ v: JSON) -> String { v.string ?? v.number.map(RoutinePlan.text) ?? "" }
        let start = j["startDate"].string ?? ""
        enabled = j["enabled"].bool ?? false
        startDate = Dates.day(start) == nil ? Dates.iso() : String(start.prefix(10))
        cycleDays = max(1, Int((j["cycleDays"].number.flatMap { $0 == 0 || !$0.isFinite ? nil : min($0, 3650) } ?? 15).rounded()))
        phases = (j["phases"].array ?? []).map { Phase(sets: max(1, min(99, $0["sets"].int ?? 1)), reps: text($0["reps"]), pct: text($0["pct"])) }
        refs = (j["refs"].object ?? [:]).compactMapValues { $0 == "" ? nil : $0.number }
    }
    public var json: JSON {
        ["enabled": .bool(enabled), "startDate": .string(startDate), "cycleDays": .number(Double(cycleDays)),
         "phases": .array(phases.map { ["sets": .number(Double($0.sets)), "reps": .string($0.reps), "pct": .string($0.pct)] }),
         "refs": .object(refs.mapValues(JSON.number))]
    }
    // El plan guardado de una rutina, aunque esté apagado.
    public static func saved(for routineId: Int?, settings: Settings) -> RoutinePlan? {
        guard let id = routineId else { return nil }
        return RoutinePlan(json: settings["routinePlans"][String(id)])
    }
    // El plan que manda hoy: encendido y con ciclos. nil = rutina normal.
    public static func active(for routine: Routine?, settings: Settings) -> RoutinePlan? {
        guard let p = saved(for: routine?.id, settings: settings), p.enabled, !p.phases.isEmpty else { return nil }
        return p
    }

    // MARK: - En qué ciclo va

    public struct Current: Hashable, Sendable {
        public let index: Int               // 0 = primer ciclo
        public let phase: Phase
        public let round: Int               // cuántas veces se le dio la vuelta al plan
        public let notStarted: Bool
        public let nextChange: Date         // si no empezó, el día que empieza
        public let total: Int
        public var short: String { "Ciclo \(index + 1)/\(total)" }
    }
    // Al terminar el último ciclo vuelve al primero.
    public func current(_ when: Date = Date()) -> Current {
        let phases = phases.isEmpty ? RoutinePlan.defaultPhases : phases
        let len = max(1, cycleDays)
        let start = Dates.startOfDay(Dates.day(startDate) ?? when)
        let days = Dates.calendar.dateComponents([.day], from: start, to: Dates.startOfDay(when)).day ?? 0
        if days < 0 { return Current(index: 0, phase: phases[0], round: 1, notStarted: true, nextChange: start, total: phases.count) }
        let n = days / len
        return Current(index: n % phases.count, phase: phases[n % phases.count], round: n / phases.count + 1, notStarted: false,
                       nextChange: Dates.addDays(start, (n + 1) * len), total: phases.count)
    }
    // "Ciclo 2 de 4 · 4×10 al 70% · cambia el 14 ene"
    public func label(_ when: Date = Date()) -> String {
        let c = current(when)
        if c.notStarted { return "Ciclo 1 de \(c.total) · empieza el \(RoutinePlan.day(c.nextChange))" }
        return "Ciclo \(c.index + 1) de \(c.total) · \(c.phase.summary) · cambia el \(RoutinePlan.day(c.nextChange))"
    }

    // MARK: - Lo que toca

    public struct Target: Hashable, Sendable {
        public let w: Double?               // kg
        public let reps: Int?
        public let pct: Double?
        public init(w: Double?, reps: Int?, pct: Double?) { self.w = w; self.reps = reps; self.pct = pct }
    }
    public struct Targets: Hashable, Sendable { public let sets: [Target]; public let info: String }
    // nil si el ejercicio no lleva plan (por tiempo o cardio).
    public func targets(for ex: Exercise, units: Units, on when: Date = Date()) -> Targets? {
        guard ex.type != "time", ex.type != "cardio" else { return nil }
        let weight = ex.type == "weight", phase = current(when).phase
        let reps = RoutinePlan.list(phase.reps), pcts = RoutinePlan.list(phase.pct)
        func pick(_ l: [Double], _ i: Int) -> Double? { l.isEmpty ? nil : l[min(i, l.count - 1)] }
        let ref = refs[RoutinePlan.key(ex.name)].flatMap { $0 == 0 ? nil : $0 }
        let sets = (0..<max(1, phase.sets)).map { i -> Target in
            let pct = pick(pcts, i)
            var w: Double?
            if weight, let ref, let pct { w = RoutinePlan.roundToPlates(ref * pct / 100, units) }
            return Target(w: w, reps: pick(reps, i).map { Int($0.rounded()) }, pct: weight ? pct : nil)
        }
        return Targets(sets: sets, info: label(when) + (weight && ref == nil ? " · sin peso de referencia" : ""))
    }

    // Máximo de 1 repetición estimado con lo último que hiciste (Epley, reps hasta 12).
    public static func estimateMax(for ex: Exercise, workouts: [Workout]) -> Double? {
        let k = key(ex.name)
        for w in workouts {
            guard let b = w.ex.first(where: { key($0.name) == k }) else { continue }
            let best = b.workSets.map { $0.w * (1 + Double(min($0.reps, 12)) / 30) }.max() ?? 0
            if best > 0 { return best }
        }
        return nil
    }
    // Al disco más cercano en la unidad que se usa.
    public static func roundToPlates(_ kg: Double, _ units: Units) -> Double {
        let step = units.isLb ? 5.0 : 2.5
        return units.toKg((units.display(kg) / step).rounded() * step)
    }

    // MARK: - Ayudas

    public static func key(_ name: String) -> String { name.lowercased() }
    // "10/8/6" → [10, 8, 6]. Se acepta coma decimal.
    public static func list(_ s: String) -> [Double] { s.split(separator: "/").compactMap { number(String($0)) }.filter { $0 > 0 } }
    // parseNum de la web: ignora letras y se queda con el número del principio.
    static func number(_ s: String) -> Double? {
        var t = s
        if let c = t.firstIndex(of: ",") { t.replaceSubrange(c...c, with: ".") }
        var out = "", dot = false
        for c in t where (c.isASCII && c.isNumber) || c == "." || c == "-" {
            if c == "-" { if out.isEmpty { out = "-"; continue }; break }
            if c == "." { if dot { break }; dot = true }
            out.append(c)
        }
        return Double(out.hasSuffix(".") ? String(out.dropLast()) : out)
    }
    static func text(_ v: Double) -> String { (v == v.rounded() && abs(v) < 1e9 ? String(Int(v)) : "\(v)").replacingOccurrences(of: ".", with: ",") }
    private static let shortDay: DateFormatter = { let f = DateFormatter(); f.locale = Dates.locale; f.dateFormat = "d MMM"; return f }()
    static func day(_ d: Date) -> String { shortDay.string(from: d).replacingOccurrences(of: ".", with: "") }
}
