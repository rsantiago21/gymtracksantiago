// Lo que falta subir a Supabase, y cómo se sube.
import Foundation
import GymTrackCore

struct PendingWorkout: Codable, Identifiable, Equatable {
    var id = UUID().uuidString.lowercased()
    var name: String
    var blocks: [WorkoutBlock]
    var durationMinutes: Int?
    var performedAt: String
    var userId: String?
    var lastError: String?
}

struct Outbox: Codable, Equatable {
    struct Weight: Codable, Equatable { var date: String; var weight: Double; var bodyFat: Double?; var note: String }
    struct Measure: Codable, Equatable { var date: String; var values: [String: Double]; var notes: String }
    struct Delete: Codable, Equatable { var table: String; var id: String }
    var workouts: [PendingWorkout] = []
    var bodyweight: [Weight] = []
    var measurements: [Measure] = []
    var deletes: [Delete] = []
    var goals: UserGoals?
    var profile: UserProfile?
    var settings: [String: JSON] = [:]
    var owner: String?                     // de qué cuenta es lo pendiente

    init() {}
    // Una clave que falte (archivo de otra versión) no bota lo demás.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        workouts = try c.decodeIfPresent([PendingWorkout].self, forKey: .workouts) ?? []
        bodyweight = try c.decodeIfPresent([Weight].self, forKey: .bodyweight) ?? []
        measurements = try c.decodeIfPresent([Measure].self, forKey: .measurements) ?? []
        deletes = try c.decodeIfPresent([Delete].self, forKey: .deletes) ?? []
        goals = try c.decodeIfPresent(UserGoals.self, forKey: .goals)
        profile = try c.decodeIfPresent(UserProfile.self, forKey: .profile)
        settings = try c.decodeIfPresent([String: JSON].self, forKey: .settings) ?? [:]
        owner = try c.decodeIfPresent(String.self, forKey: .owner)
    }

    var isEmpty: Bool {
        workouts.isEmpty && bodyweight.isEmpty && measurements.isEmpty && deletes.isEmpty && goals == nil && profile == nil && settings.isEmpty
    }

    // Pone lo pendiente encima de lo que mandó Supabase.
    func overlay(_ d: inout Database, _ s: inout JSON, userId: String?) {
        let known = Set(d.workouts.map { Int($0.date.timeIntervalSince1970 * 1000) })
        let byId = Dictionary(d.exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for p in workouts where p.userId == nil || userId == nil || p.userId == userId {
            guard let date = Dates.parse(p.performedAt), !known.contains(Int(date.timeIntervalSince1970 * 1000)) else { continue }
            let ex = p.blocks.map { b -> WorkoutBlock in
                guard let e = b.exerciseId.flatMap({ byId[$0] }) else { return b }
                var b = b
                b.name = e.name; b.muscleGroup = e.muscleGroup; b.radarGroup = e.radarGroup; b.type = e.type
                return b
            }
            d.workouts.append(Workout(id: "pending-\(p.id)", name: p.name, date: date, durationMinutes: p.durationMinutes, pending: true, ex: ex))
        }
        d.workouts.sort { $0.date > $1.date }
        for b in bodyweight {
            d.bodyweight.removeAll { $0.date == b.date }
            d.bodyweight.append(BodyweightLog(id: "pending-\(b.date)", weight: b.weight, bodyFat: b.bodyFat, date: b.date, note: b.note))
        }
        d.bodyweight.sort { $0.date < $1.date }
        for m in measurements {
            d.measurements.removeAll { $0.date == m.date }
            d.measurements.append(GymTrackCore.Measurement(id: "pending-\(m.date)", date: m.date, values: m.values, notes: m.notes))
        }
        d.measurements.sort { $0.date < $1.date }
        for x in deletes {
            if x.table == "bodyweight_logs" { d.bodyweight.removeAll { $0.id == x.id } }
            if x.table == "body_measurements" { d.measurements.removeAll { $0.id == x.id } }
        }
        if let g = goals { d.goals = g }
        if let p = profile { d.profile = p }
        settings.forEach { s[$0] = $1 }
    }
}

// MARK: - Bajar

enum Fetch {
    private struct ERow: Decodable { let id: Int; let userId, name, muscleGroup, radarGroup, type, notes: String? }
    private struct RRow: Decodable { let id: Int; let name: String; let scheduledDay: String? }
    private struct LRow: Decodable { let routineId, exerciseId: Int; let position: Int? }
    struct WRow: Decodable { let id: Int; let name: String; let performedAt: String; let workoutType, notes: String?; let durationMinutes: Int? }
    struct SRow: Decodable {
        let id: Int; let workoutId, exerciseId, setNumber: Int?; let weightKg: Double?; let reps, durationSec: Int?; let distanceKm: Double?; let note: String?
    }
    struct BRow: Decodable { let id: JSON; let weightKg: Double; let bodyFatPct: Double?; let measuredAt: String; let note: String? }
    private struct ARow: Decodable { let exerciseId: Int; let muscleText, zoneId, role: String?; let estimatePercent: Double? }
    private struct MRow: Decodable { let exerciseId: Int; let movementPattern, equipment, focus: String? }

    static func idText(_ j: JSON) -> String { j.string ?? j.int.map(String.init) ?? "" }

    static func settings(_ api: SupabaseAPI) async throws -> JSON {
        let j = try await api.selectJSON("user_settings", query: [URLQueryItem(name: "select", value: "settings"), URLQueryItem(name: "limit", value: "1")])
        return j[0]["settings"].isNull ? .object([:]) : j[0]["settings"]
    }

    static func bodyweight(_ r: BRow) -> BodyweightLog {
        BodyweightLog(id: idText(r.id), weight: r.weightKg, bodyFat: r.bodyFatPct, date: String(r.measuredAt.prefix(10)), note: r.note ?? "")
    }
    static func measurement(_ j: JSON) -> GymTrackCore.Measurement {
        var v: [String: Double] = [:]
        for f in GymTrackCore.Measurement.fields { if let n = j[f].number { v[f] = n } }
        return GymTrackCore.Measurement(id: idText(j["id"]), date: String((j["measured_at"].string ?? "").prefix(10)), values: v, notes: j["notes"].string ?? "")
    }

    static func workout(_ w: WRow, sets: [SRow], byId: [Int: Exercise]) -> Workout? {
        guard let date = Dates.parse(w.performedAt) else { return nil }
        var blocks: [WorkoutBlock] = []
        for s in sets {
            let e = s.exerciseId.flatMap { byId[$0] }
            let name = e?.name ?? "Ejercicio eliminado"
            let (kind, note) = SetKind.decode(s.note)
            let rec = SetRecord(w: s.weightKg ?? 0, reps: s.reps ?? 0, durationSec: s.durationSec, distanceKm: s.distanceKm, note: note, kind: kind)
            if let i = blocks.firstIndex(where: { $0.name == name && $0.exerciseId == e?.id }) { blocks[i].sets.append(rec) }
            else {
                blocks.append(WorkoutBlock(exerciseId: e?.id, name: name, muscleGroup: e?.muscleGroup ?? "", radarGroup: e?.radarGroup,
                                           type: e?.type ?? "weight", sets: [rec]))
            }
        }
        return Workout(id: String(w.id), name: w.name, date: date, type: w.workoutType ?? "strength", notes: w.notes ?? "", durationMinutes: w.durationMinutes, ex: blocks)
    }

    @MainActor static func all(_ api: SupabaseAPI) async throws -> (Database, JSON) {
        async let ex: [ERow] = api.fetchAll("exercises", order: "name.asc,id.asc")
        async let rt: [RRow] = api.fetchAll("routines", order: "created_at.asc,id.asc")
        async let rl: [LRow] = api.fetchAll("routine_exercises", order: "position.asc,routine_id.asc,exercise_id.asc")
        async let wk: [WRow] = api.fetchAll("workouts", order: "performed_at.desc,id.asc")
        async let ws: [SRow] = api.fetchAll("workout_sets", order: "set_number.asc,id.asc")
        async let bw: [BRow] = api.fetchAll("bodyweight_logs", order: "measured_at.asc,id.asc")
        async let bm = api.selectJSON("body_measurements", query: [URLQueryItem(name: "select", value: "*"), URLQueryItem(name: "order", value: "measured_at.asc,id.asc")])
        async let an: [ARow] = api.fetchAll("exercise_anatomy", order: "id.asc")
        async let mt: [MRow] = api.fetchAll("exercise_meta", order: "exercise_id.asc")
        async let pr = api.selectJSON("user_profile", query: [URLQueryItem(name: "select", value: "*")])
        async let go = api.selectJSON("user_goals", query: [URLQueryItem(name: "select", value: "*")])
        async let au = api.selectJSON("admin_users", query: [URLQueryItem(name: "select", value: "user_id")])
        async let st = settings(api)

        var d = Database()
        d.exercises = try await ex.map { Exercise(id: $0.id, userId: $0.userId, name: $0.name ?? "", muscleGroup: $0.muscleGroup ?? "", radarGroup: $0.radarGroup, type: $0.type ?? "weight", notes: $0.notes ?? "") }
        let byId = Dictionary(d.exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let links = Dictionary(grouping: try await rl, by: \.routineId)
        d.routines = try await rt.map { r in
            Routine(id: r.id, name: r.name, scheduledDay: r.scheduledDay,
                    exerciseIds: (links[r.id] ?? []).sorted { ($0.position ?? 0) < ($1.position ?? 0) }.map(\.exerciseId).filter { byId[$0] != nil })
        }
        let sets = Dictionary(grouping: try await ws, by: { $0.workoutId ?? -1 })
        d.workouts = try await wk.compactMap { workout($0, sets: sets[$0.id] ?? [], byId: byId) }
        d.bodyweight = try await bw.map(bodyweight)
        d.measurements = (try await bm.array ?? []).map(measurement)
        d.anatomy = try await an.map { AnatomyRow(exerciseId: $0.exerciseId, muscleText: $0.muscleText ?? "", zoneId: $0.zoneId ?? "", role: $0.role ?? "", percent: $0.estimatePercent ?? 0) }
        d.meta = try await mt.map { ExerciseMeta(exerciseId: $0.exerciseId, movementPattern: $0.movementPattern ?? "", equipment: $0.equipment ?? "", focus: $0.focus ?? "") }
        let p = try await pr[0]
        d.profile = UserProfile(sex: p["sex"].string, birthdate: p["birthdate"].string, heightCm: p["height_cm"].number, activityLevel: p["activity_level"].string, goal: p["goal"].string)
        let g = try await go[0]
        d.goals = UserGoals(targetWeightKg: g["target_weight_kg"].number, targetBodyFatPct: g["target_body_fat_pct"].number)
        d.adminUserIds = ((try? await au)?.array ?? []).compactMap { $0["user_id"].string }
        return (d, try await st)
    }
}

// MARK: - Subir

enum Upload {
    // Errores que se arreglan solos al volver la señal o renovar la sesión.
    static func isRetryable(_ e: Error) -> Bool {
        if e is URLError || e is CancellationError { return true }
        guard let a = e as? APIError else { return false }
        if let s = a.status { return s == 401 || s == 408 || s == 429 || s >= 500 }
        return a.message.hasPrefix("Sin sesión")
    }
    private struct WNew: Encodable { let userId, name, workoutType, performedAt: String; var durationMinutes: Int? }
    private struct SNew: Encodable {
        let workoutId, exerciseId, setNumber: Int; let weightKg: Double?; let reps, durationSec: Int?; let distanceKm: Double?; let note: String?
        enum K: String, CodingKey { case workoutId, exerciseId, setNumber, weightKg, reps, durationSec, distanceKm, note }
        // Todas las filas con las mismas claves (Supabase lo exige al insertar varias).
        func encode(to e: Encoder) throws {
            var c = e.container(keyedBy: K.self)
            try c.encode(workoutId, forKey: .workoutId); try c.encode(exerciseId, forKey: .exerciseId); try c.encode(setNumber, forKey: .setNumber)
            try c.encode(weightKg, forKey: .weightKg); try c.encode(reps, forKey: .reps); try c.encode(durationSec, forKey: .durationSec)
            try c.encode(distanceKm, forKey: .distanceKm); try c.encode(note, forKey: .note)
        }
    }

    // Igual que saveWorkout de la web: busca primero por la hora exacta (así
    // reintentar no duplica) y si el entreno quedó sin series, las completa.
    @MainActor static func workout(_ p: PendingWorkout, userId: String, api: SupabaseAPI, exercises: [Exercise]) async throws -> Workout {
        let index = ExerciseIndex(exercises, archived: [])
        var missing: [String] = []
        let resolved = p.blocks.compactMap { b -> (WorkoutBlock, Exercise)? in
            if let e = b.exerciseId.flatMap({ index.byId[$0] }) ?? index.find(b.name) { return (b, e) }
            missing.append(b.name); return nil
        }
        if !missing.isEmpty {
            throw APIError(message: "No encontré estos ejercicios en tu catálogo: \(missing.joined(separator: ", ")). Puede que se hayan renombrado o borrado.")
        }
        let found: [Fetch.WRow] = try await api.select("workouts", query: [
            URLQueryItem(name: "select", value: "*"), URLQueryItem(name: "user_id", value: "eq.\(userId)"),
            URLQueryItem(name: "performed_at", value: "eq.\(p.performedAt)"), URLQueryItem(name: "limit", value: "1")])
        var row = found.first
        if let w = row {
            let sets: [Fetch.SRow] = try await api.select("workout_sets", query: [URLQueryItem(name: "select", value: "*"), URLQueryItem(name: "workout_id", value: "eq.\(w.id)"), URLQueryItem(name: "order", value: "set_number.asc,id.asc")])
            if !sets.isEmpty, let done = Fetch.workout(w, sets: sets, byId: index.byId) { return done }
        } else {
            let min = p.durationMinutes.flatMap { $0 > 0 && $0 < 600 ? $0 : nil }
            var new = WNew(userId: userId, name: p.name, workoutType: "strength", performedAt: p.performedAt, durationMinutes: min)
            do { let r: [Fetch.WRow] = try await api.insert("workouts", rows: [new]); row = r.first }
            catch let e as APIError where min != nil && e.message.contains("duration_minutes") {
                new.durationMinutes = nil
                let r: [Fetch.WRow] = try await api.insert("workouts", rows: [new]); row = r.first
            }
        }
        guard let w = row else { throw APIError(message: "Supabase no devolvió el entreno") }
        var rows: [SNew] = []
        for (b, e) in resolved {
            for (i, s) in b.sets.enumerated() {
                rows.append(SNew(workoutId: w.id, exerciseId: e.id, setNumber: i + 1, weightKg: s.w > 0 ? s.w : nil, reps: s.reps > 0 ? s.reps : nil,
                                 durationSec: s.durationSec, distanceKm: s.distanceKm,
                                 note: SetKind.encode(s.kind, note: i == 0 && !b.notes.isEmpty ? b.notes : s.note)))
            }
        }
        var saved: [Fetch.SRow] = []
        if !rows.isEmpty {
            do { saved = try await api.insert("workout_sets", rows: rows) }
            catch let e where !isRetryable(e) {
                try? await api.delete("workouts", query: [URLQueryItem(name: "id", value: "eq.\(w.id)")])
                throw e
            }
        }
        guard let out = Fetch.workout(w, sets: saved, byId: index.byId) else { throw APIError(message: "Fecha inválida") }
        return out
    }

    private struct SFix: Encodable {
        let set: SetRecord, number: Int
        enum K: String, CodingKey { case setNumber, weightKg, reps, durationSec, distanceKm, note }
        // Lo vacío va como null: si no se manda, queda lo que había.
        func encode(to e: Encoder) throws {
            var c = e.container(keyedBy: K.self)
            try c.encode(number, forKey: .setNumber); try c.encode(set.w > 0 ? set.w : nil, forKey: .weightKg); try c.encode(set.reps > 0 ? set.reps : nil, forKey: .reps)
            try c.encode(set.durationSec, forKey: .durationSec); try c.encode(set.distanceKm, forKey: .distanceKm); try c.encode(SetKind.encode(set.kind, note: set.note), forKey: .note)
        }
    }
    // Corregir un entreno ya subido: primero se cambian las series tocadas, después
    // se agregan las nuevas y al final se quitan. Si se corta, lo que faltó queda como estaba.
    @MainActor static func fix(_ w: Workout, _ fix: WorkoutFix, api: SupabaseAPI) async throws {
        guard let id = Int(w.id) else { throw APIError(message: "No encontré este entreno en tu cuenta.") }
        let rows: [Fetch.SRow] = try await api.select("workout_sets", query: [URLQueryItem(name: "select", value: "*"), URLQueryItem(name: "workout_id", value: "eq.\(id)"),
                                                                              URLQueryItem(name: "order", value: "set_number.asc,id.asc")])
        // Las filas de cada ejercicio, en el mismo orden en que se ven.
        let ids = w.ex.map { b in rows.filter { $0.exerciseId == b.exerciseId }.map(\.id) }
        guard zip(ids, w.ex).allSatisfy({ $0.count == $1.sets.count }), ids.reduce(0, { $0 + $1.count }) == rows.count else {
            throw APIError(message: "Este entreno cambió en otro aparato. Actualizá los datos en Ajustes y probá de nuevo.")
        }
        let p = fix.plan(ids: ids)
        func only(_ list: String) -> [URLQueryItem] { [URLQueryItem(name: "id", value: list)] }
        for c in p.changes { try await api.update("workout_sets", set: SFix(set: c.set, number: c.number), query: only("eq.\(c.id)")) }
        if !p.adds.isEmpty {
            let _: [JSON] = try await api.insert("workout_sets", rows: p.adds.map { a in
                SNew(workoutId: id, exerciseId: a.exerciseId, setNumber: a.number, weightKg: a.set.w > 0 ? a.set.w : nil, reps: a.set.reps > 0 ? a.set.reps : nil,
                     durationSec: a.set.durationSec, distanceKm: a.set.distanceKm, note: SetKind.encode(a.set.kind, note: a.set.note))
            })
        }
        if !p.deletes.isEmpty { try await api.delete("workout_sets", query: only("in.(\(p.deletes.map(String.init).joined(separator: ",")))")) }
    }

    @MainActor static func bodyweight(_ b: Outbox.Weight, userId: String, api: SupabaseAPI) async throws -> BodyweightLog {
        // La grasa va aunque sea null: si no se manda, queda la que había.
        let row: JSON = .object(["user_id": .string(userId), "weight_kg": .number(b.weight), "body_fat_pct": JSON(b.bodyFat), "measured_at": .string(b.date), "note": .string(b.note)])
        let r: [Fetch.BRow] = try await api.upsertReturning("bodyweight_logs", row: row, onConflict: "user_id,measured_at")
        guard let x = r.first else { throw APIError(message: "Supabase no devolvió el peso") }
        return Fetch.bodyweight(x)
    }
    @MainActor static func measurement(_ m: Outbox.Measure, userId: String, api: SupabaseAPI) async throws -> GymTrackCore.Measurement {
        var o: [String: JSON] = ["user_id": .string(userId), "measured_at": .string(m.date), "notes": m.notes.isEmpty ? .null : .string(m.notes)]
        for f in GymTrackCore.Measurement.fields { o[f] = JSON(m.values[f]) }
        let r: [JSON] = try await api.upsertReturning("body_measurements", row: JSON.object(o), onConflict: "user_id,measured_at")
        // El decodificador del API cambia "measured_at" por "measuredAt" solo en tipos propios; en JSON quedan las dos formas posibles.
        guard let x = r.first else { throw APIError(message: "Supabase no devolvió las medidas") }
        return GymTrackCore.Measurement(id: Fetch.idText(x["id"]), date: m.date, values: m.values, notes: m.notes)
    }
    @MainActor static func goals(_ g: UserGoals, userId: String, api: SupabaseAPI) async throws {
        try await api.upsertJSON("user_goals", row: ["user_id": .string(userId), "target_weight_kg": JSON(g.targetWeightKg), "target_body_fat_pct": JSON(g.targetBodyFatPct), "updated_at": .string(Dates.isoString(Date()))])
    }
    @MainActor static func profile(_ p: UserProfile, userId: String, api: SupabaseAPI) async throws {
        try await api.upsertJSON("user_profile", row: ["user_id": .string(userId), "sex": JSON(p.sex), "birthdate": JSON(p.birthdate), "height_cm": JSON(p.heightCm), "activity_level": JSON(p.activityLevel), "goal": JSON(p.goal), "updated_at": .string(Dates.isoString(Date()))])
    }
    @MainActor static func settings(_ s: JSON, userId: String, api: SupabaseAPI) async throws {
        try await api.upsertJSON("user_settings", row: ["user_id": .string(userId), "settings": s, "updated_at": .string(Dates.isoString(Date()))])
    }
}
