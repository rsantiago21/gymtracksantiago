// Una rutina a medio escribir: lo que hay en el editor y cómo se guarda.
import Foundation

public struct RoutineDraft: Equatable, Sendable {
    // Un ciclo con sus cuadros tal como se escriben.
    public struct PhaseText: Hashable, Identifiable, Sendable {
        public let id: UUID
        public var sets: String, reps: String, pct: String
        public init(sets: String, reps: String, pct: String) { id = UUID(); self.sets = sets; self.reps = reps; self.pct = pct }
        init(_ p: RoutinePlan.Phase) { self.init(sets: String(p.sets), reps: p.reps, pct: p.pct) }
    }
    public let id: Int?                              // nil = nueva
    public var name = ""
    public var days: Set<String> = []                // "monday"...
    public var exercises: [Exercise] = []
    private var goals: [String: RoutineSets.Entry] = [:]   // por nombre, así quitar y volver a poner no lo pierde
    public var planOn = false
    public var planStart = Dates.iso()
    public var planDays = "15"
    public var phases = RoutinePlan.defaultPhases.map(PhaseText.init)
    public var refs: [String: Double] = [:]          // nombre en minúsculas → kg
    private let hadPlan: Bool

    public init() { id = nil; hadPlan = false }
    public init(_ r: Routine, settings: Settings, index: ExerciseIndex, catalog: [Exercise]) {
        id = r.id; name = r.name; days = Set(r.days); exercises = index.exercises(of: r)
        for e in exercises { goals[RoutinePlan.key(e.name)] = RoutineSets.entry(for: e, routineId: r.id, settings: settings, exercises: catalog) }
        let plan = RoutinePlan.saved(for: r.id, settings: settings)
        hadPlan = plan != nil
        if let p = plan {
            planOn = p.enabled; planStart = p.startDate; planDays = String(p.cycleDays); refs = p.refs
            if !p.phases.isEmpty { phases = p.phases.map(PhaseText.init) }
        }
    }

    // MARK: - Ejercicios y metas
    public func goal(_ e: Exercise) -> RoutineSets.Entry { goals[RoutinePlan.key(e.name)] ?? .init() }
    public mutating func setGoal(_ e: Exercise, _ g: RoutineSets.Entry) { goals[RoutinePlan.key(e.name)] = g }
    // Agrega al final los que no estén.
    public mutating func add(_ list: [Exercise]) {
        for e in list where !exercises.contains(where: { $0.id == e.id || $0.name.lowercased() == e.name.lowercased() }) { exercises.append(e) }
    }
    public mutating func move(from: Int, to: Int) {          // to: posición antes de sacarlo, como onMove
        guard exercises.indices.contains(from) else { return }
        let e = exercises.remove(at: from)
        exercises.insert(e, at: max(0, min(exercises.count, to > from ? to - 1 : to)))
    }

    // MARK: - Guardar
    // En orden de lunes a domingo, separados por coma. nil = sin día.
    public var scheduledDay: String? {
        let d = Dates.weekKeys.filter(days.contains)
        return d.isEmpty ? nil : d.joined(separator: ",")
    }
    public var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    // Qué falta para poder guardar.
    public var problem: String? {
        if cleanName.isEmpty { return "Ponele un nombre a la rutina." }
        if exercises.isEmpty { return "Agregá al menos un ejercicio." }
        if planOn && plan(workouts: [], units: Units("kg")).phases.isEmpty { return "Poné las repeticiones de al menos un ciclo, o apagá «Planificar por ciclos»." }
        return nil
    }
    // El plan como quedaría. Un ejercicio con peso y sin referencia lleva la
    // sugerida del historial (la que se ve en gris).
    public func plan(workouts: [Workout], units: Units) -> RoutinePlan {
        var out: [String: Double] = [:]
        for e in exercises {
            let k = RoutinePlan.key(e.name)
            if let r = refs[k] { out[k] = r }
            else if e.type == "weight", let m = RoutinePlan.estimateMax(for: e, workouts: workouts) { out[k] = RoutinePlan.roundToPlates(m, units) }
        }
        func int(_ s: String) -> Int? { Int(s.trimmingCharacters(in: .whitespaces).prefix { $0.isASCII && $0.isNumber }) }
        let list = phases.map { RoutinePlan.Phase(sets: max(1, min(RoutineSets.maxSets, int($0.sets) ?? 1)), reps: $0.reps.trimmingCharacters(in: .whitespaces),
                                                  pct: $0.pct.trimmingCharacters(in: .whitespaces)) }
        return RoutinePlan(enabled: planOn, startDate: planStart, cycleDays: max(1, min(3650, int(planDays) ?? 15)),
                           phases: list.filter { !RoutinePlan.list($0.reps).isEmpty }, refs: out)
    }
    var setsJSON: JSON {
        var ex: [String: JSON] = [:]
        for e in exercises {
            let g = goal(e)
            var o: [String: JSON] = [:]
            if let s = RoutineSets.cleanSets(g.sets) { o["sets"] = JSON(s) }
            let reps = RoutineSets.rangeText(g.reps), sec = RoutineSets.rangeText(g.sec)
            if !reps.isEmpty { o["reps"] = .string(reps) }
            if !sec.isEmpty { o["sec"] = .string(sec) }
            guard !o.isEmpty else { continue }
            o["n"] = .string(e.name.lowercased())
            ex[String(e.id)] = .object(o)
        }
        return ex.isEmpty ? .null : ["ex": .object(ex)]
    }
    // Pone las series y el plan en los ajustes, ya con el id de la rutina:
    //   store.setSettings { draft.write(to: &$0, routineId: id, ...) }
    // El plan apagado se conserva, por si se vuelve a encender.
    public func write(to s: inout JSON, routineId: Int, workouts: [Workout], units: Units) {
        let key = String(routineId), sets = setsJSON
        if sets != s["routineSets"][key] { s["routineSets"][key] = sets }
        if planOn || hadPlan {
            var p = plan(workouts: workouts, units: units)
            if p.phases.isEmpty { p.phases = RoutinePlan.saved(for: routineId, settings: Settings(raw: s))?.phases ?? RoutinePlan.defaultPhases }
            s["routinePlans"][key] = p.json
        }
    }
    // Al eliminar una rutina se van también su plan y sus series.
    public static func forget(_ routineId: Int, in s: inout JSON) {
        for k in ["routineSets", "routinePlans"] where !s[k][String(routineId)].isNull { s[k][String(routineId)] = .null }
    }
    // Si un ejercicio cambia de nombre, su peso de referencia lo sigue.
    public static func rename(_ old: String, _ new: String, in s: inout JSON) {
        let a = RoutinePlan.key(old), b = RoutinePlan.key(new)
        guard a != b else { return }
        for (id, p) in s["routinePlans"].object ?? [:] where !p["refs"][a].isNull {
            if p["refs"][b].isNull { s["routinePlans"][id]["refs"][b] = p["refs"][a] }
            s["routinePlans"][id]["refs"][a] = .null
        }
    }
}
