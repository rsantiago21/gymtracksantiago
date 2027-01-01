// Lo que la rutina pide en cada ejercicio, para armar el entreno. Las cuentas
// son las de RoutinePlan (plan por ciclos) y RoutineSets (series y reps a mano).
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
    public var label: String               // "4 × 8-10", "3 × 30 s", "4 series", "hoy no toca" o ""
    public var byHand = false              // series y reps puestas en la rutina, no del plan
    public var isRest: Bool { targets?.isEmpty == true }       // el ciclo dice que ese día no toca
}

public enum RoutineReader {
    public static func planned(_ ex: Exercise, in routine: Routine, db: Database, settings: Settings, now: Date = Date()) -> PlannedExercise? {
        let plan = RoutinePlan.active(for: routine, settings: settings)
        if let t = plan?.targets(for: ex, units: Units(settings.units), on: now) {
            return PlannedExercise(targets: t.sets.map { DraftTarget(w: $0.w, reps: $0.reps) }, sets: t.sets.count, planInfo: t.info, label: RoutineSets.label(t))
        }
        if let m = plan?.minutes(for: ex.name, on: now) {
            let text = "\(Num.text(m)) min"
            return PlannedExercise(targets: nil, sets: nil, planInfo: "Hoy tocan \(text)", label: text)
        }
        guard let g = RoutineSets.goal(for: ex, in: routine, settings: settings, exercises: db.exercises, on: now) else { return nil }
        return PlannedExercise(targets: g.targets, sets: g.sets, planInfo: g.tip.isEmpty ? nil : g.tip, label: g.label(Units(settings.units)), byHand: true)
    }
}
