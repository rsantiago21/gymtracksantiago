// Metas del cuerpo: peso y % de grasa, cada una opcional, con lo que falta.
// Versión Swift de js/features/progress/goals.js.
import Foundation

public struct BodyGoals: Hashable, Sendable {
    public struct Goal: Hashable, Sendable {
        public var goal: Double?           // nil si no hay meta. El peso va en la unidad que se ve
        public var now: Double?
        public var left: Double?
        public var done = false
        public var down = false            // hay que bajar (si no, subir)
        public var unit: String
        public var text = ""               // "↓ 5,9 kg", "¡meta cumplida!" o qué falta anotar
        public var say = ""                // lo mismo en palabras, para VoiceOver
        public var goalText: String { goal.map { "\(BodyGoals.number($0)) \(unit)" } ?? "" }
        // "5,9 kg", sin la flecha. nil si está cumplida o falta un dato.
        public var leftText: String? { done ? nil : left.map { "\(BodyGoals.number($0)) \(unit)" } }
    }
    public var weight: Goal, fat: Goal
    public var isEmpty: Bool { weight.goal == nil && fat.goal == nil }

    public static func number(_ v: Double) -> String { Num.text(v) }

    public init(_ db: Database, units: Units) {
        func positive(_ v: Double?) -> Double? { v.flatMap { $0 > 0 ? $0 : nil } }
        let last = db.bodyweight.reduce(nil as BodyweightLog?) { a, b in a == nil || b.date >= a!.date ? b : a }
        let kg = positive(db.goals.targetWeightKg), pct = positive(db.goals.targetBodyFatPct)
        let bf = BodyGoals.bodyFat(db)?.main.value
        weight = BodyGoals.build(goal: kg.map(units.display), now: last.map { units.display($0.weight) }, unit: units.label,
                                 done: last.flatMap { l in kg.map { abs($0 - l.weight) < 0.3 } } ?? false, none: "anotá tu peso")
        // La grasa se cumple al llegar o quedar por debajo.
        fat = BodyGoals.build(goal: pct, now: bf.map { Units.round($0, 1) }, unit: "%",
                              done: bf.flatMap { b in pct.map { b <= $0 } } ?? false, none: "falta medirla")
    }
    private static func build(goal: Double?, now: Double?, unit: String, done: Bool, none: String) -> Goal {
        guard let goal else { return Goal(goal: nil, now: now, unit: unit) }
        guard let now else { return Goal(goal: goal, now: nil, unit: unit, text: none, say: none) }
        let left = Units.round(abs(goal - now), 1), down = goal < now
        if done || left == 0 { return Goal(goal: goal, now: now, left: left, done: true, down: down, unit: unit, text: "¡meta cumplida!", say: "meta cumplida") }
        let amount = "\(number(left))\u{00a0}\(unit)"
        return Goal(goal: goal, now: now, left: left, down: down, unit: unit, text: "\(down ? "↓" : "↑")\u{00a0}\(amount)", say: "\(down ? "bajar" : "subir") \(amount)")
    }

    // ---------- % de grasa de hoy ----------
    public struct FatReading: Hashable, Sendable { public var value: Double, date: String, method: String }
    // El más nuevo entre el anotado con el peso y el de las medidas (US Navy).
    public static func bodyFat(_ db: Database) -> (main: FatReading, other: FatReading?)? {
        func newest<T>(_ list: [T], _ date: (T) -> String) -> T? { list.reduce(nil as T?) { a, b in a == nil || date(b) > date(a!) ? b : a } }
        var navy: FatReading?
        if let m = newest(db.measurements.filter { ($0.values["waist"] ?? 0) > 0 && ($0.values["neck"] ?? 0) > 0 }, { $0.date }),
           let h = db.profile.heightCm, let sex = db.profile.sex,
           let v = navyBodyFat(sex: sex, heightCm: h, neck: m.values["neck"]!, waist: m.values["waist"]!, hips: m.values["hips"]) {
            navy = FatReading(value: v, date: m.date, method: "US Navy (medidas)")
        }
        let scale = newest(db.bodyweight.filter { $0.bodyFat != nil }, { $0.date })
            .map { FatReading(value: $0.bodyFat!, date: $0.date, method: "registrado con el peso") }
        guard let navy else { return scale.map { ($0, nil) } }
        guard let scale else { return (navy, nil) }
        return scale.date >= navy.date ? (scale, navy) : (navy, scale)
    }
    public static func navyBodyFat(sex: String, heightCm: Double, neck: Double, waist: Double, hips: Double?) -> Double? {
        guard heightCm > 0, neck > 0, waist > 0, sex == "m" || sex == "f" else { return nil }
        let bf: Double
        if sex == "m" { bf = 86.010 * log10(waist - neck) - 70.041 * log10(heightCm) + 36.76 }
        else {
            guard let hips, hips > 0 else { return nil }
            bf = 163.205 * log10(waist + hips - neck) - 97.684 * log10(heightCm) - 78.387
        }
        return bf > 0 && bf.isFinite ? Units.round(bf, 1) : nil
    }
}
