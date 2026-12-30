// Todo lo que la app sabe y cómo se guarda. Primero en el teléfono, después en
// Supabase (la misma cuenta y las mismas tablas que la web). Sin señal, los
// cambios quedan en una cola (outbox) y suben solos, sin duplicarse.
import Foundation
import GymTrackCore
import Network
import SwiftUI

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var session: AuthSession?
    @Published private(set) var db = Database()
    @Published private(set) var settings = Settings()
    @Published private(set) var loading = false
    @Published private(set) var online = true
    @Published private(set) var lastSync: Date?
    @Published var lastError: String?
    // Cambia cada vez que cambian los datos: sirve para recalcular cosas caras una sola vez.
    @Published private(set) var version = 0

    let api = SupabaseAPI.shared
    private var remote = Database()            // lo último que mandó Supabase
    private var remoteSettings = JSON.object([:])
    private var outbox = Outbox()
    private var flushing = false
    private var flushAgain = false             // cambió algo mientras se subía
    private var stale = false                  // algo se guardó mientras se leía: lo leído ya es viejo
    private let monitor = NWPathMonitor()

    var userId: String? { session?.userId }
    var units: Units { Units(settings.units) }
    private(set) var index = ExerciseIndex([], archived: [])
    var isAdmin: Bool { userId.map(db.adminUserIds.contains) ?? false }
    var pendingWorkouts: [PendingWorkout] { outbox.workouts }
    // Cuántos cambios de cualquier tipo faltan subir.
    var pendingCount: Int {
        let o = outbox, single = (o.goals == nil ? 0 : 1) + (o.profile == nil ? 0 : 1) + (o.settings.isEmpty ? 0 : 1)
        return o.workouts.count + o.bodyweight.count + o.measurements.count + o.deletes.count + single
    }

    private init() {
        if Demo.on {
            session = AuthSession(accessToken: "", refreshToken: "", expiresAt: .distantFuture, userId: "demo", email: "demo@gymtrack.app")
            remote = Demo.database(); remoteSettings = Demo.settings()
            rebuild(); return
        }
        session = api.session
        outbox = Disk.read(Outbox.self, "outbox.json") ?? Outbox()
        if let c = Disk.read(Cache.self, "datos.json") { remote = c.db; remoteSettings = c.settings; lastSync = c.savedAt }
        rebuild()
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let back = ok && !self.online
                self.online = ok
                if back { await self.refresh() }
            }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    // MARK: - Sesión

    func signIn(email: String, password: String) async throws {
        session = try await api.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
        await refresh(written: true)
    }
    func signOut() async {
        await flush()
        while flushing || loading { try? await Task.sleep(nanoseconds: 100_000_000) }
        await api.signOut()
        session = nil
        remote = Database(); remoteSettings = .object([:]); outbox = Outbox(); lastSync = nil
        ["datos.json", "outbox.json"].forEach(Disk.remove)
        rebuild()
    }

    // MARK: - Traer todo

    private struct Cache: Codable { var db: Database; var settings: JSON; var savedAt: Date }

    // written: se acaba de guardar algo directo en Supabase y tiene que verse.
    func refresh(written: Bool = false) async {
        guard !Demo.on, session != nil else { return }
        if loading {
            guard written else { return }
            stale = true
            while loading { try? await Task.sleep(nanoseconds: 100_000_000) }
            return
        }
        loading = true
        defer { loading = false }
        await flush()
        do {
            let (d, s) = try await fetchFresh()
            remote = d
            remoteSettings = s
            lastSync = Date()
            lastError = nil
            Disk.write(Cache(db: d, settings: s, savedAt: Date()), "datos.json")
            rebuild()
        } catch {
            if online { lastError = error.localizedDescription }
        }
        session = api.session
    }

    // Si algo subió mientras se leía, se lee otra vez: si no, volvería lo viejo.
    private func fetchFresh() async throws -> (Database, JSON) {
        while true {
            while flushing { try await Task.sleep(nanoseconds: 100_000_000) }
            stale = false
            let got = try await Fetch.all(api)
            if !stale, !flushing { return got }
        }
    }

    // Lo de Supabase + lo que falta subir = lo que se ve.
    private func rebuild() {
        var d = remote
        var s = remoteSettings
        outbox.overlay(&d, &s, userId: userId)
        db = d
        settings = Settings(raw: s)
        index = ExerciseIndex(d.exercises, archived: settings.archivedExercises)
        version += 1
    }
    private func changed() {
        if !Demo.on { Disk.write(outbox, "outbox.json") }
        rebuild()
        Task { await flush() }
    }

    // MARK: - Ajustes (JSON compartido con la web)

    // Cambia solo las claves tocadas; lo demás queda como esté en la cuenta.
    // Ejemplo: store.setSettings { $0["units"] = "lb" }
    func setSettings(_ change: (inout JSON) -> Void) {
        let before = settings.raw.object ?? [:]
        var raw = settings.raw
        change(&raw)
        let after = raw.object ?? [:]
        let keys = Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
        guard !keys.isEmpty else { return }
        for k in keys { outbox.settings[k] = after[k] ?? .null }
        changed()
    }

    // MARK: - Entrenos

    // Queda guardado en el teléfono y sube cuando hay señal. performedAt es la
    // hora de fin y hace de llave: reintentar nunca duplica.
    func saveWorkout(name: String, blocks: [WorkoutBlock], durationMinutes: Int?, performedAt: Date = Date()) {
        outbox.workouts.append(PendingWorkout(name: name, blocks: blocks, durationMinutes: durationMinutes,
                                              performedAt: Dates.isoString(performedAt), userId: userId))
        changed()
    }
    func deleteWorkout(_ w: Workout) async throws {
        if w.pending {
            outbox.workouts.removeAll { "pending-\($0.id)" == w.id }
            changed(); return
        }
        if !Demo.on { try await api.delete("workouts", query: [URLQueryItem(name: "id", value: "eq.\(w.id)")]) }
        remote.workouts.removeAll { $0.id == w.id }
        persistRemote()
    }

    // MARK: - Cuerpo, metas y perfil (funcionan sin señal)

    func saveBodyweight(weight: Double, date: String, bodyFat: Double?, note: String = "") {
        outbox.bodyweight.removeAll { $0.date == date }
        cancelDelete("bodyweight_logs", remote.bodyweight.filter { $0.date == date }.map(\.id))
        outbox.bodyweight.append(.init(date: date, weight: weight, bodyFat: bodyFat, note: note))
        changed()
    }
    func deleteBodyweight(_ log: BodyweightLog) {
        outbox.bodyweight.removeAll { $0.date == log.date }
        delete("bodyweight_logs", log.id, saved: remote.bodyweight.filter { $0.date == log.date }.map(\.id))
        changed()
    }
    func saveMeasurement(date: String, values: [String: Double], notes: String = "") {
        outbox.measurements.removeAll { $0.date == date }
        cancelDelete("body_measurements", remote.measurements.filter { $0.date == date }.map(\.id))
        outbox.measurements.append(.init(date: date, values: values, notes: notes))
        changed()
    }
    func deleteMeasurement(_ m: GymTrackCore.Measurement) {
        outbox.measurements.removeAll { $0.date == m.date }
        delete("body_measurements", m.id, saved: remote.measurements.filter { $0.date == m.date }.map(\.id))
        changed()
    }
    // Hay una fila por día. Borrar un cambio sin subir también borra la fila de
    // ese día que ya estaba en la cuenta (si no, volvería el valor viejo)...
    private func delete(_ table: String, _ id: String, saved: [String]) {
        for x in id.hasPrefix("pending") ? saved : [id] where !outbox.deletes.contains(.init(table: table, id: x)) {
            outbox.deletes.append(.init(table: table, id: x))
        }
    }
    // ...y volver a guardar ese día cancela el borrado, que se llevaría lo nuevo.
    private func cancelDelete(_ table: String, _ ids: [String]) {
        outbox.deletes.removeAll { $0.table == table && ids.contains($0.id) }
    }
    func saveGoals(_ g: UserGoals) { outbox.goals = g; changed() }
    func saveProfile(_ p: UserProfile) { outbox.profile = p; changed() }

    // MARK: - Ejercicios y rutinas (necesitan señal: Supabase pone el número)

    private struct ExerciseWrite: Encodable {
        var userId: String?
        var name: String, muscleGroup: String?, radarGroup: String?, type: String, notes: String?
    }
    private struct Id: Decodable { let id: Int }
    private func eq(_ col: String, _ v: Int) -> [URLQueryItem] { [URLQueryItem(name: col, value: "eq.\(v)")] }
    // Después de guardar: lo nuevo ya se ve acá; igual se trae todo otra vez.
    private func reload() async {
        persistRemote()
        guard !Demo.on else { return }
        while loading { try? await Task.sleep(nanoseconds: 60_000_000) }   // esa lectura pudo empezar antes del cambio
        await refresh()
    }
    private func requireUser() throws -> String {
        guard let id = userId else { throw APIError(message: "Sin sesión: volvé a entrar.") }
        return id
    }

    // Crea (id nil) o cambia un ejercicio propio, con sus músculos y su ficha.
    // Si es uno del catálogo general, se guarda una copia propia. Devuelve su id.
    @discardableResult
    func saveExercise(id: Int?, name: String, muscleGroup: String, radarGroup: String?, type: String, notes: String,
                      anatomy: [AnatomyRow]?, meta: ExerciseMeta?) async throws -> Int {
        let user = try requireUser()
        let current = db.exercise(id)
        var row = ExerciseWrite(userId: nil, name: name, muscleGroup: muscleGroup, radarGroup: radarGroup, type: type, notes: notes)
        let target: Int
        var rows = anatomy, info = meta
        if Demo.on {
            target = current?.isMine == true ? id! : (remote.exercises.map(\.id).max() ?? 0) + 1
        } else if let id, current?.isMine == true {
            try await api.update("exercises", set: row, query: eq("id", id))
            target = id
        } else {
            row.userId = user
            let made: [Id] = try await api.insert("exercises", rows: [row])
            guard let new = made.first else { throw APIError(message: "Supabase no devolvió el ejercicio") }
            target = new.id
        }
        if let id, target != id {             // copia de uno del catálogo: llevar lo que tenía
            rows = rows ?? db.anatomy.filter { $0.exerciseId == id }
            info = info ?? db.meta.first { $0.exerciseId == id }
        }
        if !Demo.on {
            do {
                if let rows { try await writeAnatomy(target, rows) }
                if let info { try await writeMeta(target, info) }
            } catch {
                // No dejar uno nuevo a medias: al reintentar saldría repetido.
                if target != id { try? await api.delete("exercises", query: eq("id", target)) }
                throw error
            }
        }
        let saved = Exercise(id: target, userId: user, name: name, muscleGroup: muscleGroup, radarGroup: radarGroup, type: type, notes: notes)
        if let i = remote.exercises.firstIndex(where: { $0.id == target }) { remote.exercises[i] = saved } else { remote.exercises.append(saved) }
        if let rows {
            remote.anatomy.removeAll { $0.exerciseId == target }
            remote.anatomy += rows.map { AnatomyRow(exerciseId: target, muscleText: $0.muscleText, zoneId: $0.zoneId, role: $0.role, percent: $0.percent) }
        }
        if var info { info.exerciseId = target; remote.meta.removeAll { $0.exerciseId == target }; remote.meta.append(info) }
        await reload()
        return target
    }
    private struct AnatomyWrite: Encodable { let exerciseId: Int; let muscleText, zoneId, role: String; let estimatePercent: Double }
    private func writeAnatomy(_ id: Int, _ rows: [AnatomyRow]) async throws {
        try await api.delete("exercise_anatomy", query: eq("exercise_id", id))
        guard !rows.isEmpty else { return }
        let body = rows.map { AnatomyWrite(exerciseId: id, muscleText: $0.muscleText, zoneId: $0.zoneId, role: $0.role, estimatePercent: $0.percent) }
        let _: [JSON] = try await api.insert("exercise_anatomy", rows: body)
    }
    private struct MetaWrite: Encodable { let exerciseId: Int; let movementPattern, equipment, focus: String? }
    private func writeMeta(_ id: Int, _ m: ExerciseMeta) async throws {
        func n(_ s: String) -> String? { s.isEmpty ? nil : s }
        try await api.upsert("exercise_meta", row: MetaWrite(exerciseId: id, movementPattern: n(m.movementPattern), equipment: n(m.equipment), focus: n(m.focus)),
                             onConflict: "exercise_id")
    }
    func deleteExercise(_ id: Int) async throws {
        if !Demo.on {
            try await api.delete("routine_exercises", query: eq("exercise_id", id))
            try await api.delete("exercises", query: eq("id", id))
        }
        for i in remote.routines.indices { remote.routines[i].exerciseIds.removeAll { $0 == id } }
        remote.exercises.removeAll { $0.id == id }
        remote.anatomy.removeAll { $0.exerciseId == id }
        remote.meta.removeAll { $0.exerciseId == id }
        await reload()
    }
    // Archivar: deja de salir en el catálogo y en las rutinas, pero sus series
    // siguen en el historial. La lista vive en los ajustes, como en la web.
    func archiveExercise(_ id: Int, _ on: Bool) async throws {
        if on {
            if !Demo.on { try await api.delete("routine_exercises", query: eq("exercise_id", id)) }
            for i in remote.routines.indices { remote.routines[i].exerciseIds.removeAll { $0 == id } }
            persistRemote()
        }
        setSettings { s in
            var list = (s["archivedExercises"].array ?? []).filter { $0.int != id }
            if on { list.append(JSON(id)) }
            s["archivedExercises"] = .array(list)
        }
    }

    private struct RoutineWrite: Encodable {
        var userId: String?
        var name: String
        var scheduledDay: String?
        enum K: String, CodingKey { case userId, name, scheduledDay }
        func encode(to e: Encoder) throws {
            var c = e.container(keyedBy: K.self)
            try c.encodeIfPresent(userId, forKey: .userId)
            try c.encode(name, forKey: .name)
            try c.encode(scheduledDay, forKey: .scheduledDay)     // null borra el día
        }
    }
    private struct Link: Encodable { let routineId, exerciseId, position: Int }
    // Crea (id nil) o cambia una rutina. Devuelve su id.
    @discardableResult
    func saveRoutine(id: Int?, name: String, scheduledDay: String?, exerciseIds: [Int]) async throws -> Int {
        let user = try requireUser()
        let target: Int
        if Demo.on {
            target = id ?? (remote.routines.map(\.id).max() ?? 0) + 1
        } else if let id {
            try await api.update("routines", set: RoutineWrite(userId: nil, name: name, scheduledDay: scheduledDay), query: eq("id", id))
            target = id
        } else {
            let made: [Id] = try await api.insert("routines", rows: [RoutineWrite(userId: user, name: name, scheduledDay: scheduledDay)])
            guard let new = made.first else { throw APIError(message: "Supabase no devolvió la rutina") }
            target = new.id
        }
        var seen = Set<Int>()
        let ids = exerciseIds.filter { seen.insert($0).inserted }
        if !Demo.on {
            // Primero se ponen los que van y después se quitan los que sobran: si se
            // corta la señal a la mitad, la rutina nunca queda vacía.
            let links = ids.enumerated().map { Link(routineId: target, exerciseId: $1, position: $0 + 1) }
            do {
                do { if !links.isEmpty { try await api.upsert("routine_exercises", row: links, onConflict: "routine_id,exercise_id") } }
                catch let e as APIError where e.message.contains("ON CONFLICT") {     // base sin esa llave: como la web
                    try await api.delete("routine_exercises", query: eq("routine_id", target))
                    let _: [JSON] = try await api.insert("routine_exercises", rows: links)
                }
                var extra = eq("routine_id", target)
                if !ids.isEmpty { extra.append(URLQueryItem(name: "exercise_id", value: "not.in.(\(ids.map(String.init).joined(separator: ",")))")) }
                try await api.delete("routine_exercises", query: extra)
            } catch {
                if id == nil { try? await api.delete("routines", query: eq("id", target)) }   // no dejar una nueva a medias
                throw error
            }
        }
        let saved = Routine(id: target, name: name, scheduledDay: scheduledDay, exerciseIds: ids)
        if let i = remote.routines.firstIndex(where: { $0.id == target }) { remote.routines[i] = saved } else { remote.routines.append(saved) }
        await reload()
        return target
    }
    func deleteRoutine(_ id: Int) async throws {
        if !Demo.on { try await api.delete("routines", query: eq("id", id)) }
        remote.routines.removeAll { $0.id == id }
        persistRemote()
    }

    private func persistRemote() {
        if !Demo.on { Disk.write(Cache(db: remote, settings: remoteSettings, savedAt: lastSync ?? Date()), "datos.json") }
        rebuild()
    }

    // MARK: - Subir lo pendiente

    // Sube la cola en orden. Si se cae la señal, se corta y sigue después.
    func flush() async {
        guard !Demo.on, let user = userId, !outbox.isEmpty else { return }
        guard !flushing else { flushAgain = true; return }
        flushing = true
        defer { flushing = false }
        repeat {
            flushAgain = false
            await flushOnce(user)
            stale = true
        } while flushAgain && online && !outbox.isEmpty
    }
    // Si Supabase rechaza uno, se avisa y se sigue con los demás (ese queda en la
    // cola). Sin señal, corta todo: se sigue después.
    private func skipRejected<T>(_ work: () async throws -> T) async throws -> T? {
        do { return try await work() } catch let e where !Upload.isRetryable(e) {
            lastError = e.localizedDescription
            return nil
        }
    }
    private func flushOnce(_ user: String) async {
        do {
            for p in outbox.workouts where p.userId == nil || p.userId == user {
                do {
                    let saved = try await Upload.workout(p, userId: user, api: api, exercises: remote.exercises)
                    outbox.workouts.removeAll { $0.id == p.id }
                    if !remote.workouts.contains(where: { $0.id == saved.id }) { remote.workouts.insert(saved, at: 0) }
                } catch let e where !Upload.isRetryable(e) {
                    if let i = outbox.workouts.firstIndex(where: { $0.id == p.id }) { outbox.workouts[i].lastError = e.localizedDescription }
                }
            }
            for b in outbox.bodyweight {
                guard let row = try await skipRejected({ try await Upload.bodyweight(b, userId: user, api: self.api) }) else { continue }
                outbox.bodyweight.removeAll { $0 == b }
                remote.bodyweight.removeAll { $0.date == row.date }
                remote.bodyweight.append(row); remote.bodyweight.sort { $0.date < $1.date }
            }
            for m in outbox.measurements {
                guard let row = try await skipRejected({ try await Upload.measurement(m, userId: user, api: self.api) }) else { continue }
                outbox.measurements.removeAll { $0 == m }
                remote.measurements.removeAll { $0.date == row.date }
                remote.measurements.append(row); remote.measurements.sort { $0.date < $1.date }
            }
            for d in outbox.deletes {
                guard try await skipRejected({ try await self.api.delete(d.table, query: [URLQueryItem(name: "id", value: "eq.\(d.id)")]); return true }) != nil else { continue }
                outbox.deletes.removeAll { $0 == d }
                remote.bodyweight.removeAll { d.table == "bodyweight_logs" && $0.id == d.id }
                remote.measurements.removeAll { d.table == "body_measurements" && $0.id == d.id }
            }
            if let g = outbox.goals {
                if try await skipRejected({ try await Upload.goals(g, userId: user, api: self.api); return true }) != nil {
                    if outbox.goals == g { outbox.goals = nil }
                    remote.goals = g
                }
            }
            if let p = outbox.profile {
                if try await skipRejected({ try await Upload.profile(p, userId: user, api: self.api); return true }) != nil {
                    if outbox.profile == p { outbox.profile = nil }
                    remote.profile = p
                }
            }
            if !outbox.settings.isEmpty {
                // Se lee lo último de la cuenta y se cambian solo las claves tocadas.
                let sent = outbox.settings
                var s = try await Fetch.settings(api)
                // Apnea se junta por id: no se pierde una tabla hecha mientras tanto en la web.
                sent.forEach { s[$0] = $0 == "apnea" ? ApneaData.upload(base: remoteSettings[$0], account: s[$0], phone: $1) : $1 }
                try await Upload.settings(s, userId: user, api: api)
                remoteSettings = s
                for (k, v) in sent where outbox.settings[k] == v { outbox.settings[k] = nil }
            }
        } catch {
            if online && !Upload.isRetryable(error) { lastError = error.localizedDescription }
        }
        Disk.write(outbox, "outbox.json")
        persistRemote()
    }
}
