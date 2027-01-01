// Series y reps de cada ejercicio de una rutina. Versión Swift de routine-sets.js.
// Viven en settings.routineSets[id de rutina] = { ex: { [id ejercicio]: { sets, reps | sec, n: nombre } }, note }.
// Un entreno escrito (RoutineText) puede traer además list (21-15-9), w (kg), tip ("400 m") y
// note, cómo se hace ("AMRAP 12 min").
//
// Al empezar una rutina: si tiene plan por ciclos encendido, manda el plan
// (RoutinePlan.targets); si no, estas metas. Las metas se ven en gris: nada
// queda anotado hasta marcar la serie.
import Foundation

// Lo que toca en un ejercicio. Si es un rango, repsMax o secondsMax dicen el final.
public struct SetGoal: Hashable, Sendable {
    public var sets: Int?                   // nil = las de siempre
    public var reps: Int?, repsMax: Int?
    public var seconds: Int?, secondsMax: Int?
    public var list: [Int]?                 // las reps de cada serie: 21-15-9
    public var w: Double?                   // kg
    public var tip = ""                     // "400 m", "por lado"
    public init(sets: Int? = nil, reps: Int? = nil, repsMax: Int? = nil, seconds: Int? = nil, secondsMax: Int? = nil) {
        self.sets = sets; self.reps = reps; self.repsMax = repsMax; self.seconds = seconds; self.secondsMax = secondsMax
    }
    public var repsText: String { reps.map { r in repsMax.map { "\(r)-\($0)" } ?? "\(r)" } ?? "" }              // "8-10"
    public var secondsText: String { seconds.map { s in secondsMax.map { "\(s)-\($0)" } ?? "\(s)" } ?? "" }
    public var text: String { reps != nil ? "\(repsText) reps" : seconds != nil ? "\(secondsText) s" : "" }     // "8-10 reps", "30 s"
    // "4 × 8-10", "3 × 30 s", "4 series", "5 × 400 m", "21-15-9 · 43 kg"
    public func label(_ u: Units) -> String {
        let goal = list.map { $0.map(String.init).joined(separator: "-") } ?? text
        let size = goal.isEmpty || goal == "1 reps" ? tip : ""           // la medida va en lugar de las reps
        let what = size.isEmpty ? (reps != nil ? repsText : text) : size
        let main: String
        if list != nil { main = goal }
        else if let sets { main = what.isEmpty ? "\(sets) \(sets == 1 ? "serie" : "series")" : "\(sets) × \(what)" }
        else { main = size.isEmpty ? goal : size }
        return [main, size.isEmpty ? tip : "", w.map(u.full) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    // La meta de cada serie (las reps de 21-15-9 cambian en cada una).
    public var targets: [DraftTarget] {
        let t = DraftTarget(w: w, reps: reps, repsMax: repsMax, sec: seconds, secMax: secondsMax)
        guard let list, !list.isEmpty else { return [t] }
        return (0..<max(1, sets ?? 1)).map { DraftTarget(w: w, reps: list[min($0, list.count - 1)]) }
    }
    // Al marcar una serie sin escribir: lo de la vez anterior si cae dentro de
    // la meta; si no, el número más bajo.
    public static func value(_ lo: Int, _ hi: Int?, previous: Int?) -> Int {
        if let hi, let p = previous, p >= lo, p <= hi { return p }
        return lo
    }
}

public enum RoutineSets {
    public static let maxSets = 20

    // ---------- Números y rangos ----------
    private static func digits(_ s: String) -> [String] {
        s.split { !($0.isASCII && $0.isNumber) }.map(String.init)
    }
    // Mientras se escribe: solo dígitos y un guion. El teclado de números no trae
    // guion, así que la coma, el punto o un espacio hacen de guion.
    // Con tres números o más son las reps de cada serie: 21-15-9.
    public static func typeRange(_ v: String) -> String {
        let p = digits(v)
        guard !p.isEmpty else { return "" }
        let open = v.last.map { !($0.isASCII && $0.isNumber) } ?? false
        return p.prefix(maxSets).map { String($0.prefix(3)) }.joined(separator: "-") + (open && p.count < maxSets ? "-" : "")
    }
    // "21-15-9" → [21, 15, 9]. Uno o dos números → nil.
    public static func repsList(_ v: String) -> [Int]? {
        let n = digits(v).compactMap { Int($0) }.filter { $0 > 0 }.prefix(maxSets)
        return n.count > 2 ? Array(n) : nil
    }
    static func join(_ l: [Int]) -> String { l.map(String.init).joined(separator: "-") }
    public static func parseRange(_ v: String) -> (lo: Int, hi: Int)? {
        let n = digits(v).compactMap { Int($0) }.filter { $0 > 0 }.prefix(2)
        guard let a = n.min(), let b = n.max() else { return nil }
        return (a, b)
    }
    public static func rangeText(_ v: String) -> String { parseRange(v).map { $0.lo == $0.hi ? "\($0.lo)" : "\($0.lo)-\($0.hi)" } ?? "" }
    // Al salir del cuadro: "21-15-9" queda igual y "10-8" se ordena.
    public static func finish(_ v: String, list: Bool) -> String { list ? repsList(v).map(join) ?? rangeText(v) : rangeText(v) }
    public static func cleanSets(_ v: String) -> Int? {
        let t = v.trimmingCharacters(in: .whitespaces).prefix { $0.isASCII && $0.isNumber }
        guard let n = Int(t), n > 0 else { return nil }
        return min(maxSets, n)
    }

    // ---------- Lo guardado ----------
    public struct Entry: Hashable, Sendable {
        public var sets = "", reps = "", sec = "", tip = ""
        public var w: Double?               // kg
        public init(sets: String = "", reps: String = "", sec: String = "", tip: String = "", w: Double? = nil) { self.sets = sets; self.reps = reps; self.sec = sec; self.tip = tip; self.w = w }
        init(_ j: JSON) {
            func t(_ v: JSON) -> String { v.string ?? v.int.map(String.init) ?? "" }
            sets = t(j["sets"]); reps = t(j["reps"]); sec = t(j["sec"]); tip = t(j["tip"])
            if let l = j["list"].array?.compactMap(\.int), !l.isEmpty { reps = RoutineSets.join(l) }
            if let kg = j["w"].number, kg > 0 { w = kg }
        }
    }
    // Por id y, si no, por nombre. exercises: todo el catálogo, para encontrar la
    // copia con el mismo nombre y no tomar lo de otro ejercicio que sigue existiendo.
    public static func entry(for ex: Exercise, routineId: Int?, settings: Settings, exercises: [Exercise]) -> Entry? {
        guard let id = routineId, let saved = settings["routineSets"][String(id)]["ex"].object else { return nil }
        let name = ex.name.lowercased()
        for e in [ex] + exercises.filter({ $0.name.lowercased() == name }) {
            if let j = saved[String(e.id)], j.object != nil { return Entry(j) }
        }
        for k in saved.keys.sorted() where saved[k]!["n"].string == name && !exercises.contains(where: { String($0.id) == k }) { return Entry(saved[k]!) }
        return nil
    }

    // ---------- Lo que toca al entrenar ----------
    // nil si el ejercicio no tiene nada puesto. Pasar db.exercises en exercises.
    public static func goal(for ex: Exercise, in routine: Routine, settings: Settings, exercises: [Exercise] = [], on when: Date = Date()) -> SetGoal? {
        guard let e = entry(for: ex, routineId: routine.id, settings: settings, exercises: exercises) else { return nil }
        if ex.type == "cardio" {                // solo cuántas veces, y nada más si trae medida ("5 × 400 m")
            var g = SetGoal(sets: cleanSets(e.sets)); g.tip = e.tip
            return e.tip.isEmpty ? nil : g
        }
        let time = ex.type == "time", r = parseRange(time ? e.sec : e.reps)
        // Con plan, los que no siguen los ciclos suman o restan alguna serie según la semana.
        let delta = time ? 0 : RoutinePlan.active(for: routine, settings: settings)?.othersDelta(when) ?? 0
        let list = time ? nil : repsList(e.reps)
        var g = SetGoal(sets: (cleanSets(e.sets) ?? list?.count).map { max(1, $0 + delta) })
        g.list = list; g.tip = e.tip; g.w = time ? nil : e.w
        if let r = list.map({ (lo: $0.min()!, hi: $0.max()!) }) ?? r {
            let hi = r.hi > r.lo ? r.hi : nil
            if time { g.seconds = r.lo; g.secondsMax = hi } else { g.reps = r.lo; g.repsMax = hi }
        }
        return g.sets == nil && r == nil && g.w == nil && g.tip.isEmpty ? nil : g
    }
    // Cómo se hace la rutina entera: "AMRAP 12 min", o "".
    public static func note(_ r: Routine, settings: Settings) -> String { settings["routineSets"][String(r.id)]["note"].string ?? "" }
    // Cuántas series abre la rutina en ese ejercicio (nil = como siempre).
    public static func plannedSets(for ex: Exercise, in routine: Routine, settings: Settings, exercises: [Exercise] = [], on when: Date = Date()) -> Int? {
        if let n = RoutinePlan.active(for: routine, settings: settings)?.targets(for: ex, units: Units(settings.units), on: when)?.sets.count { return n }
        return goal(for: ex, in: routine, settings: settings, exercises: exercises, on: when)?.sets
    }
    // Texto corto, con el plan si lo hay: "4 × 8-10", "3 × 30 s", "4 series". "" si no hay nada.
    public static func label(for ex: Exercise, in routine: Routine, settings: Settings, exercises: [Exercise] = [], on when: Date = Date()) -> String {
        let plan = RoutinePlan.active(for: routine, settings: settings)
        if let t = plan?.targets(for: ex, units: Units(settings.units), on: when) { return label(t) }
        if let m = plan?.minutes(for: ex.name, on: when) { return "\(Num.text(m)) min" }
        return goal(for: ex, in: routine, settings: settings, exercises: exercises, on: when)?.label(Units(settings.units)) ?? ""
    }
    static func label(_ targets: RoutinePlan.Targets) -> String {
        let n = targets.sets.count, reps = targets.sets.compactMap(\.reps).filter { $0 > 0 }
        if n == 0 { return "hoy no toca" }
        guard let first = reps.first, let lo = reps.min(), let hi = reps.max() else { return "\(n) series" }
        if lo == hi { return "\(n) × \(first)" }
        return "\(n) × " + (reps.count > 4 ? "\(lo)-\(hi)" : reps.map(String.init).joined(separator: "/"))
    }
}

// ---------- Días y ejercicios de una rutina ----------
public extension Routine {
    // scheduledDay puede traer varios: "monday,thursday".
    var days: [String] { (scheduledDay ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    var daysText: String { days.map { String((Dates.dayLabel($0).isEmpty ? $0 : Dates.dayLabel($0)).prefix(3)) }.joined(separator: " · ") }  // "Lun · Jue"
    func isScheduled(on d: Date = Date()) -> Bool { days.contains(Dates.dayKey(d)) }
}
public extension ExerciseIndex {
    // Los ejercicios de una rutina, en orden. Si hay una copia propia con el
    // mismo nombre que el del catálogo, vale la copia (como en la web).
    func exercises(of r: Routine) -> [Exercise] {
        var seen = Set<Int>()
        return r.exerciseIds.compactMap { byId[$0] }.map { find($0.name) ?? $0 }.filter { seen.insert($0.id).inserted }
    }
}
public extension Database {
    // Series que se van a hacer en unas rutinas, para el mapa de calor: las del
    // plan o la meta, o las de la última vez, o 3 (plannedBlocks de la web).
    func plannedBlocks(_ routines: [Routine], settings: Settings, index: ExerciseIndex, on when: Date = Date()) -> [WorkoutBlock] {
        var last: [String: Int] = [:]
        for w in workouts { for b in w.ex where !b.sets.isEmpty { let k = b.name.lowercased(); if last[k] == nil { last[k] = b.sets.count } } }
        return routines.flatMap { r in
            index.exercises(of: r).map { ex in
                let n = RoutineSets.plannedSets(for: ex, in: r, settings: settings, exercises: exercises, on: when) ?? last[ex.name.lowercased()] ?? 3
                return WorkoutBlock(exerciseId: ex.id, name: ex.name, muscleGroup: ex.muscleGroup, radarGroup: ex.radarGroup, type: ex.type,
                                    sets: Array(repeating: SetRecord(), count: n))
            }
        }
    }
}
