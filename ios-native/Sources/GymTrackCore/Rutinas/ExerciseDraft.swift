// Un ejercicio en el editor y ayudas del catálogo (exercises.js, muscle-sheet.js).
import Foundation

public struct ExerciseDraft: Equatable, Sendable {
    public struct Muscle: Hashable, Identifiable, Sendable {
        public let id: UUID
        public let zone: String
        public let text: String                 // nombre guardado ("Pectoral superior"): no se pierde al editar
        public var role: String
        public var percent: Double?
        public init(zone: String, text: String? = nil, role: String, percent: Double?) {
            id = UUID(); self.zone = zone; self.text = text ?? Zones.label(zone); self.role = role; self.percent = percent
        }
        // Lo que dice la nota guardada, si agrega algo ("Pectoral superior").
        public var detail: String { text.isEmpty || text == Zones.label(zone) ? Zones.detail(zone) : text }
    }
    public static let groups = ["Pecho", "Espalda", "Hombros", "Bíceps", "Tríceps", "Piernas", "Glúteos", "Core", "Cuello", "Cardio", "Otro"]
    public static let radars: [(String, String)] = [("", "Auto (desde grupo muscular)"), ("chest", "Pecho"), ("back", "Espalda"), ("legs", "Piernas"),
        ("core", "Core"), ("arms", "Brazos"), ("shoulders", "Hombros"), ("none", "Ninguno (fuera del radar)")]
    public static let types: [(String, String)] = [("weight", "Peso × reps"), ("reps", "Solo reps"), ("time", "Por tiempo (seg)"), ("cardio", "Cardio (min + km)")]
    public static func typeLabel(_ t: String) -> String { ["weight": "Peso × reps", "reps": "Reps", "time": "Tiempo", "cardio": "Cardio"][t] ?? t }

    public let id: Int?                          // nil = nuevo
    public let isCopy: Bool                      // uno del catálogo general: se guarda una copia propia
    public var name = "", group = "", radar = "", type = "weight", notes = ""
    public var pattern = "", equipment = "", focus = ""
    public var muscles: [Muscle] = []

    public init() { id = nil; isCopy = false }
    public init(_ e: Exercise, db: Database) {
        id = e.id; isCopy = !e.isMine
        name = e.name; group = e.muscleGroup; radar = e.radarGroup ?? "none"; type = e.type; notes = e.notes
        if let m = db.meta.first(where: { $0.exerciseId == e.id }) { pattern = m.movementPattern; equipment = m.equipment; focus = m.focus }
        muscles = db.anatomy.filter { $0.exerciseId == e.id && !$0.zoneId.isEmpty }.map { Muscle(zone: $0.zoneId, text: $0.muscleText, role: $0.role, percent: $0.percent) }
    }

    public var total: Double { muscles.reduce(0) { $0 + ($1.percent ?? 0) } }
    // El primero lleva 100 % y es el principal; los demás, lo que falte.
    public mutating func add(_ zone: String) {
        muscles.append(Muscle(zone: zone, role: muscles.isEmpty ? "primary" : "secondary", percent: muscles.isEmpty ? 100 : max(0, 100 - total)))
    }
    private static func same(_ a: String, _ b: String) -> Bool { a == b || (a.hasPrefix("chest") && b.hasPrefix("chest")) }
    // Tocar el cuerpo: agrega el músculo, o lo quita si ya estaba. En el dibujo
    // el hombro de lado comparte pieza con el de frente.
    public func rows(at zone: String) -> [Muscle] {
        let exact = muscles.filter { Self.same($0.zone, zone) }
        return exact.isEmpty && zone == "front_delts" ? muscles.filter { $0.zone == "side_delts" } : exact
    }
    public mutating func toggle(_ zone: String) {
        let hit = Set(rows(at: zone).map(\.id))
        if hit.isEmpty { add(zone) } else { muscles.removeAll { hit.contains($0.id) } }
    }
    // Lleva la suma a 100 sin cambiar las proporciones; lo que sobre del redondeo va al primero.
    public mutating func balance() {
        guard total > 0 else { return }
        let t = total
        for i in muscles.indices { muscles[i].percent = ((muscles[i].percent ?? 0) / t * 100).rounded() }
        if let i = muscles.indices.max(by: { muscles[$0].percent! < muscles[$1].percent! }) { muscles[i].percent! += 100 - total }
    }

    public var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var radarGroup: String? { radar.isEmpty || radar == "none" ? nil : radar }
    public func anatomy(_ id: Int) -> [AnatomyRow] {
        muscles.filter { ($0.percent ?? 0) > 0 }.map { AnatomyRow(exerciseId: id, muscleText: $0.text, zoneId: $0.zone, role: $0.role, percent: $0.percent!) }
    }
    public func meta(_ id: Int) -> ExerciseMeta {
        func t(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        return ExerciseMeta(exerciseId: id, movementPattern: t(pattern), equipment: t(equipment), focus: t(focus))
    }
}

public extension Database {
    // Cuántas series del historial usan este ejercicio.
    func historyCount(_ ex: Exercise) -> Int {
        let name = ex.name.lowercased()
        return workouts.reduce(0) { n, w in
            n + w.ex.reduce(0) { m, b in
                (b.exerciseId.map { $0 == ex.id } ?? (b.name.lowercased() == name)) ? m + max(1, b.sets.count) : m
            }
        }
    }
    // Ejercicios que trabajan una zona, y los de su zona hermana (cabeza larga y corta...).
    func exerciseIds(working zone: String) -> Set<Int> {
        let sibling = ["biceps_long": "biceps_short", "biceps_short": "biceps_long", "triceps_long": "triceps_lateral", "triceps_lateral": "triceps_long",
                       "forearm_flexors": "forearm_extensors", "forearm_extensors": "forearm_flexors", "front_delts": "side_delts"][zone]
        let zones = [zone, sibling].compactMap { $0 }
        func hit(_ z: String) -> Bool { zones.contains(z) || (zone == "chest" && z.hasPrefix("chest")) }
        var known = Set<Int>(), out = Set<Int>()
        for a in anatomy { known.insert(a.exerciseId); if hit(a.zoneId) { out.insert(a.exerciseId) } }
        for e in exercises where !known.contains(e.id) && Zones.zones(forGroup: e.muscleGroup).contains(where: hit) { out.insert(e.id) }
        return out
    }
}
