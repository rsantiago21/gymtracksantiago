// Una rutina a medio escribir: lo que hay en el editor y cómo se guarda.
import Foundation

public struct RoutineDraft: Equatable, Sendable {
    // Un ciclo con sus cuadros tal como se escriben. Si la semana trae varios días, los demás van en more.
    public struct PhaseText: Hashable, Identifiable, Sendable {
        public let id: UUID
        public var sets: String, reps: String, pct: String
        public var more: [PhaseText] = []
        public var add = 0.0                         // kg de más en cada serie
        var newMax = false
        public init(sets: String, reps: String, pct: String) { id = UUID(); self.sets = sets; self.reps = reps; self.pct = pct }
        init(_ p: RoutinePlan.Phase) {
            self.init(sets: String(p.sets), reps: p.reps, pct: p.pct)
            more = p.more.map(PhaseText.init); add = p.add; newMax = p.newMax
        }
        // Una copia para agregar otro ciclo igual.
        public var copy: PhaseText {
            var c = PhaseText(sets: sets, reps: reps, pct: pct)
            c.more = more.map(\.copy); c.add = add; c.newMax = newMax
            return c
        }
        // nil si le faltan las repeticiones (y no es un día sin nada).
        var phase: RoutinePlan.Phase? {
            func trim(_ t: String) -> String { t.trimmingCharacters(in: .whitespaces) }
            let n = Int(trim(sets).prefix { $0.isASCII && $0.isNumber })
            guard n == 0 || !RoutinePlan.list(reps).isEmpty else { return nil }
            return .init(sets: n == 0 ? 0 : max(1, min(RoutineSets.maxSets, n ?? 1)), reps: trim(reps), pct: trim(pct),
                         add: add, more: more.compactMap(\.phase), newMax: newMax)
        }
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
    public private(set) var only: Set<String>?       // los que siguen los ciclos; nil = todos
    public private(set) var others: [Int]?           // series de más o de menos de los demás
    public private(set) var cycleName = ""           // el ciclo listo elegido
    private var once = false
    private var next: [[String]] = []
    private let saved: RoutinePlan?                  // el plan como estaba

    public init() { id = nil; saved = nil }
    public init(_ r: Routine, settings: Settings, index: ExerciseIndex, catalog: [Exercise]) {
        id = r.id; name = r.name; days = Set(r.days); exercises = index.exercises(of: r)
        for e in exercises { goals[RoutinePlan.key(e.name)] = RoutineSets.entry(for: e, routineId: r.id, settings: settings, exercises: catalog) }
        let plan = RoutinePlan.saved(for: r.id, settings: settings)
        saved = plan
        if let p = plan {
            only = p.only.map(Set.init); others = p.others; cycleName = p.name; once = p.once; next = p.next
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

    // MARK: - Plan por ciclos
    public func follows(_ e: Exercise) -> Bool { only?.contains(RoutinePlan.key(e.name)) ?? true }
    // Los que pueden seguir los ciclos: con peso o de solo reps.
    public var canFollow: [Exercise] { exercises.filter { $0.type == "weight" || $0.type == "reps" } }
    public mutating func setFollows(_ e: Exercise, _ on: Bool) {
        let list = canFollow
        var now = Set(list.filter(follows).map { RoutinePlan.key($0.name) })
        if on { now.insert(RoutinePlan.key(e.name)) } else { now.remove(RoutinePlan.key(e.name)) }
        only = now.count == list.count ? nil : now
    }
    // Una serie más antes del final y una menos la última semana, en los que no siguen el ciclo.
    public mutating func setOthers(_ on: Bool) { others = on ? ReadyCycle.others(for: phases.count) : nil }
    // Pone un ciclo listo. Son para un solo ejercicio: la sentadilla si está; si no, el primero con peso.
    public mutating func use(_ c: ReadyCycle, settings: Settings) {
        phases = c.phases.map(PhaseText.init); planDays = "7"
        cycleName = c.name; once = c.once; next = c.once ? [["volver"]] : []
        let lifts = exercises.filter { $0.type == "weight" }
        let main = lifts.first { settings.guide(for: $0)?.key.hasPrefix("squat") == true } ?? lifts.first
        only = exercises.count > 1 || lifts.count != exercises.count ? Set([main].compactMap { $0.map { RoutinePlan.key($0.name) } }) : nil
        others = only == nil ? nil : ReadyCycle.others(for: phases.count)
        if let d = c.weekdays { days = Set(d.split(separator: ",").map(String.init)) }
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
            else if e.type == "weight", follows(e), let m = RoutinePlan.estimateMax(for: e, workouts: workouts) { out[k] = RoutinePlan.roundToPlates(m, units) }
        }
        func int(_ s: String) -> Int? { Int(s.trimmingCharacters(in: .whitespaces).prefix { $0.isASCII && $0.isNumber }) }
        var p = RoutinePlan(enabled: planOn, startDate: planStart, cycleDays: max(1, min(3650, int(planDays) ?? 15)),
                            phases: phases.compactMap(\.phase), refs: out)
        let keys = exercises.map { RoutinePlan.key($0.name) }
        if let only { p.only = keys.filter(only.contains); p.others = others }
        p.cardio = (saved?.cardio ?? [:]).filter { keys.contains($0.key) }
        // Si cambia la fecha o el ciclo, la cuenta de vueltas empieza de nuevo.
        if let saved, saved.startDate == planStart, saved.name == cycleName { p.raised = saved.raised; p.asked = saved.asked }
        p.once = once; p.name = cycleName; p.next = next
        p.days = Dates.weekKeys.filter(days.contains)
        return p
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
        if planOn || saved != nil {
            var p = plan(workouts: workouts, units: units)
            if p.phases.isEmpty { p.phases = RoutinePlan.saved(for: routineId, settings: Settings(raw: s))?.phases ?? RoutinePlan.defaultPhases }
            s["routinePlans"][key] = p.json
        }
    }
    // Al eliminar una rutina se van también su plan y sus series.
    public static func forget(_ routineId: Int, in s: inout JSON) {
        for k in ["routineSets", "routinePlans"] where !s[k][String(routineId)].isNull { s[k][String(routineId)] = .null }
    }
    // Si un ejercicio cambia de nombre, lo suyo en los planes lo sigue.
    public static func rename(_ old: String, _ new: String, in s: inout JSON) {
        let a = RoutinePlan.key(old), b = RoutinePlan.key(new)
        guard a != b else { return }
        for (id, p) in s["routinePlans"].object ?? [:] {
            for field in ["refs", "min"] where !p[field][a].isNull {
                if p[field][b].isNull { s["routinePlans"][id][field][b] = p[field][a] }
                s["routinePlans"][id][field][a] = .null
            }
            if let only = p["only"].array, only.contains(.string(a)) {
                s["routinePlans"][id]["only"] = .array(only.map { $0 == .string(a) ? .string(b) : $0 })
            }
        }
    }
}
