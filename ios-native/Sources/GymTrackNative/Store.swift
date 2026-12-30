// Todo lo que la app sabe: sesión, ejercicios, rutinas, historial, el
// entreno en curso y los entrenos que faltan subir (sin señal).
// Lo último descargado queda guardado en el teléfono para abrir sin señal.
import Foundation
import SwiftUI

@MainActor
final class Store: ObservableObject {
    @Published private(set) var session: AuthSession?
    @Published private(set) var exercises: [Exercise] = []
    @Published private(set) var routines: [Routine] = []
    @Published private(set) var routineExercises: [RoutineExercise] = []
    @Published private(set) var history: [WorkoutDetail] = []
    @Published private(set) var pending: [PendingWorkout] = []
    @Published var active: ActiveWorkout? { didSet { saveDraft() } }
    @Published private(set) var loading = false
    @Published var lastError: String?
    @Published private(set) var lastSync: Date?

    private let api = SupabaseAPI.shared
    private var exerciseById: [Int: Exercise] = [:]

    init() {
        session = api.session
        loadCache()
        active = Disk.read(ActiveWorkout.self, "draft.json")
        pending = Disk.read([PendingWorkout].self, "pending.json") ?? []
    }

    // MARK: - Sesión

    func signIn(email: String, password: String) async throws {
        session = try await api.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
        await refresh()
    }

    func signOut() async {
        await api.signOut()
        session = nil
        exercises = []; routines = []; routineExercises = []; history = []
        Disk.remove("cache.json")
    }

    // MARK: - Descargar todo

    func refresh() async {
        guard session != nil, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            async let ex: [Exercise] = api.fetchAll("exercises", order: "name.asc,id.asc")
            async let rt: [Routine] = api.fetchAll("routines", order: "created_at.asc,id.asc")
            async let rte: [RoutineExercise] = api.fetchAll("routine_exercises", order: "position.asc,routine_id.asc,exercise_id.asc")
            async let wk: [WorkoutRow] = api.fetchAll("workouts", order: "performed_at.desc,id.asc")
            async let ws: [WorkoutSetRow] = api.fetchAll("workout_sets", order: "set_number.asc,id.asc")
            let exRows = try await ex
            let rtRows = try await rt
            let rteRows = try await rte
            let wkRows = try await wk
            let wsRows = try await ws
            let cache = Cache(exercises: exRows, routines: rtRows, routineExercises: rteRows,
                              workouts: wkRows, sets: wsRows, savedAt: Date())
            apply(cache)
            Disk.write(cache, "cache.json")
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        session = api.session
        await flushPending()
    }

    private struct Cache: Codable {
        var exercises: [Exercise]
        var routines: [Routine]
        var routineExercises: [RoutineExercise]
        var workouts: [WorkoutRow]
        var sets: [WorkoutSetRow]
        var savedAt: Date
    }

    private func loadCache() {
        if let c = Disk.read(Cache.self, "cache.json") { apply(c) }
    }

    private func apply(_ c: Cache) {
        exercises = c.exercises
        exerciseById = Dictionary(c.exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        routines = c.routines
        routineExercises = c.routineExercises
        lastSync = c.savedAt

        let setsByWorkout = Dictionary(grouping: c.sets, by: { $0.workoutId ?? -1 })
        history = c.workouts.compactMap { (w: WorkoutRow) -> WorkoutDetail? in
            guard let date = GTDate.parse(w.performedAt) else { return nil }
            var blocks: [WorkoutDetail.Block] = []
            for s in (setsByWorkout[w.id] ?? []).sorted(by: { ($0.setNumber, $0.id) < ($1.setNumber, $1.id) }) {
                let name = s.exerciseId.flatMap { exerciseById[$0]?.name } ?? "Ejercicio eliminado"
                let decoded = SetKind.decode(s.note)
                let done = WorkoutDetail.DoneSet(weight: s.weightKg ?? 0, reps: s.reps ?? 0,
                                                 kind: decoded.kind, note: decoded.note)
                if let i = blocks.firstIndex(where: { $0.exerciseId == s.exerciseId && $0.name == name }) {
                    blocks[i].sets.append(done)
                } else {
                    blocks.append(.init(exerciseId: s.exerciseId, name: name, sets: [done]))
                }
            }
            return WorkoutDetail(id: w.id, name: w.name, date: date, durationMinutes: w.durationMinutes, blocks: blocks)
        }
        .sorted { $0.date > $1.date }
    }

    // MARK: - Consultas

    func exercise(_ id: Int) -> Exercise? { exerciseById[id] }

    func exerciseList(for routine: Routine) -> [Exercise] {
        routineExercises.filter { $0.routineId == routine.id }
            .sorted { $0.position < $1.position }
            .compactMap { exerciseById[$0.exerciseId] }
    }

    // Series de la última vez que hiciste este ejercicio.
    func lastSets(for exerciseId: Int) -> [WorkoutDetail.DoneSet]? {
        for w in history {
            if let b = w.blocks.first(where: { $0.exerciseId == exerciseId }) { return b.sets }
        }
        return nil
    }

    // Ejercicios para elegir: si hay uno propio y uno global con el mismo
    // nombre, se muestra el propio.
    var pickableExercises: [Exercise] {
        var seen: [String: Exercise] = [:]
        for e in exercises {
            let key = e.name.lowercased()
            if let old = seen[key], old.userId != nil { continue }
            if seen[key] == nil || e.userId != nil { seen[key] = e }
        }
        return seen.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var workoutsThisWeek: Int {
        let cal = Calendar.current
        guard let start = cal.dateInterval(of: .weekOfYear, for: Date())?.start else { return 0 }
        return history.filter { $0.date >= start }.count
    }

    // MARK: - Entreno en curso

    func start(routine: Routine?) {
        var w = ActiveWorkout(name: routine?.name ?? "Entreno libre")
        if let routine {
            for ex in exerciseList(for: routine) { w.blocks.append(makeBlock(for: ex)) }
        }
        active = w
    }

    func makeBlock(for ex: Exercise) -> ActiveWorkout.Block {
        // Arranca con las series de la última vez (peso y reps de guía).
        let last = lastSets(for: ex.id)?.filter { $0.kind != .warmup } ?? []
        let sets: [ActiveWorkout.SetEntry] = last.isEmpty
            ? [ActiveWorkout.SetEntry()]
            : last.map { ActiveWorkout.SetEntry(weight: $0.weight > 0 ? $0.weight : nil, reps: $0.reps > 0 ? $0.reps : nil) }
        return ActiveWorkout.Block(exerciseId: ex.id, name: ex.name, sets: sets)
    }

    func discardActive() { active = nil }

    // Guardar: queda en la cola del teléfono y se sube cuando hay señal.
    func finishActive() async {
        guard var w = active else { return }
        w.blocks = w.blocks.map { b in
            var b = b
            b.sets = b.sets.filter { $0.done }
            return b
        }.filter { !$0.sets.isEmpty }
        active = nil
        guard !w.blocks.isEmpty else { return }
        let minutes = Int(Date().timeIntervalSince(w.startedAt) / 60)
        pending.append(PendingWorkout(workout: w, durationMinutes: minutes))
        Disk.write(pending, "pending.json")
        await flushPending()
        await refresh()
    }

    // MARK: - Subir lo pendiente (igual que saveWorkout de la web)

    private var flushing = false

    func flushPending() async {
        guard let userId = session?.userId, !pending.isEmpty, !flushing else { return }
        flushing = true
        defer { flushing = false }
        var uploaded = Set<UUID>()
        for p in pending {
            do {
                try await upload(p, userId: userId)
                uploaded.insert(p.id)
            } catch {
                lastError = "No se pudo subir \"\(p.workout.name)\": \(error.localizedDescription). Se reintenta solo."
            }
        }
        // Quitar solo lo que se subió (pudo llegar otro entreno mientras tanto).
        pending.removeAll { uploaded.contains($0.id) }
        Disk.write(pending, "pending.json")
    }

    private struct NewWorkout: Encodable {
        let userId: String
        let name: String
        let workoutType: String
        let performedAt: String
        var durationMinutes: Int?
    }

    private struct NewSet: Encodable {
        let workoutId: Int
        let exerciseId: Int
        let setNumber: Int
        let weightKg: Double?
        let reps: Int?
        let note: String?
    }

    private func upload(_ p: PendingWorkout, userId: String) async throws {
        let w = p.workout
        // Misma hora fija que al empezar: si ya se subió (y se cortó la
        // señal antes de la respuesta), no se duplica.
        let found: [WorkoutRow] = try await api.select("workouts", query: [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "user_id", value: "eq.\(userId)"),
            URLQueryItem(name: "performed_at", value: "eq.\(w.performedAt)"),
            URLQueryItem(name: "limit", value: "1"),
        ])
        var saved = found.first
        if let existing = saved {
            let sets: [WorkoutSetRow] = try await api.select("workout_sets", query: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "workout_id", value: "eq.\(existing.id)"),
                URLQueryItem(name: "limit", value: "1"),
            ])
            if !sets.isEmpty { return }   // ya estaba completo
        }
        if saved == nil {
            let minutes = (p.durationMinutes > 0 && p.durationMinutes < 600) ? p.durationMinutes : nil
            let row = NewWorkout(userId: userId, name: w.name, workoutType: "strength",
                                 performedAt: w.performedAt, durationMinutes: minutes)
            do {
                let rows: [WorkoutRow] = try await api.insert("workouts", rows: [row])
                saved = rows.first
            } catch let e as APIError where minutes != nil && e.message.contains("duration_minutes") {
                // Si la base no tiene esa columna, guardar sin la duración (igual que la web).
                var plain = row
                plain.durationMinutes = nil
                let rows: [WorkoutRow] = try await api.insert("workouts", rows: [plain])
                saved = rows.first
            }
        }
        guard let workout = saved else { throw APIError(message: "Supabase no devolvió el entreno") }

        var sets: [NewSet] = []
        for b in w.blocks {
            for (i, s) in b.sets.enumerated() {
                let note = (i == 0 && !b.notes.isEmpty) ? b.notes : nil
                sets.append(NewSet(workoutId: workout.id, exerciseId: b.exerciseId, setNumber: i + 1,
                                   weightKg: (s.weight ?? 0) > 0 ? s.weight : nil,
                                   reps: (s.reps ?? 0) > 0 ? s.reps : nil,
                                   note: SetKind.encode(s.kind, note: note)))
            }
        }
        if !sets.isEmpty {
            let _: [WorkoutSetRow] = try await api.insert("workout_sets", rows: sets)
        }
    }

    func deleteWorkout(_ id: Int) async {
        do {
            try await api.delete("workouts", query: [URLQueryItem(name: "id", value: "eq.\(id)")])
            await refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Borrador

    private func saveDraft() {
        if let active { Disk.write(active, "draft.json") } else { Disk.remove("draft.json") }
    }
}

struct PendingWorkout: Codable, Identifiable {
    var id = UUID()
    var workout: ActiveWorkout
    var durationMinutes: Int
}

// Entreno que estás haciendo ahora. Se guarda en el teléfono con cada cambio.
struct ActiveWorkout: Codable {
    struct SetEntry: Codable, Identifiable, Hashable {
        var id = UUID()
        var weight: Double?
        var reps: Int?
        var kind: SetKind = .normal
        var done = false
    }
    struct Block: Codable, Identifiable, Hashable {
        var id = UUID()
        var exerciseId: Int
        var name: String
        var notes: String = ""
        var sets: [SetEntry]
    }

    var name: String
    var startedAt = Date()
    var performedAt: String
    var blocks: [Block] = []

    init(name: String) {
        self.name = name
        self.startedAt = Date()
        self.performedAt = GTDate.iso(startedAt)
    }
}

// Archivos de la app (carpeta Application Support).
enum Disk {
    private static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("GymTrack", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    static func write<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: dir.appendingPathComponent(name), options: .atomic)
    }

    static func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    static func remove(_ name: String) {
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
    }
}
