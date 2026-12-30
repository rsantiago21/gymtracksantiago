// Admin: cargar y borrar datos de prueba. Qué se crea y cómo se marca está en
// GymTrackCore/Ajustes/TestData.swift. Solo escribe filas de su usuario.
import GymTrackCore
import SwiftUI

struct AdminSheet: View { var body: some View { SheetPage("Admin") { TestDataPanel() } } }

private struct TestDataPanel: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    @ObservedObject private var run = TestDataRunner.shared
    @State private var askLoad = false
    @State private var askClear = false

    var body: some View {
        let info = TestData.info(store.db, store.settings)
        Text("Datos de prueba").font(.headline)
        Card {
            Text("Llena tu cuenta con unos 4 meses de entrenos (empuje, jalón y pierna), peso corporal, medidas, perfil, rutinas con plan por ciclos y apnea, para revisar todas las pantallas. Solo toca tu cuenta y se borra sin tocar lo demás.")
                .font(.footnote).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true)
            Text(describe(info)).font(.subheadline.weight(.semibold))
            Button("Cargar datos de prueba") { askLoad = true }.buttonStyle(.primary).disabled(run.busy)
            Button("Borrar datos de prueba") { askClear = true }.buttonStyle(.danger).disabled(run.busy || !info.exists)
                .opacity(run.busy || !info.exists ? 0.45 : 1)
            if !run.message.isEmpty {
                HStack(spacing: 8) {
                    if run.busy { ProgressView().controlSize(.small) }
                    Text(run.message).font(.footnote).foregroundStyle(run.busy ? pal.muted : run.failed ? pal.danger : pal.green)
                }
            }
        }
        .alert("Cargar datos de prueba", isPresented: $askLoad) {
            Button("Cargar") { run.load() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(info.exists ? "Ya hay datos de prueba. ¿Borrarlos y crear unos nuevos?" : "Se van a crear unos 4 meses de entrenos y registros de prueba en TU cuenta. ¿Seguir?")
        }
        .alert("Borrar datos de prueba", isPresented: $askClear) {
            Button("Borrar", role: .destructive) { run.clear() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("¿Borrar todos los datos de prueba? Lo demás no se toca.") }
    }
    private func describe(_ i: TestData.Info) -> String {
        guard i.exists else { return "No hay datos de prueba cargados." }
        return "Hay datos de prueba cargados\(i.createdAt.map { " desde el \(Dates.long($0))" } ?? ""): \(i.workouts) entrenos."
    }
}

// Aparte de la ventana: si se cierra a la mitad, igual termina.
@MainActor
final class TestDataRunner: ObservableObject {
    static let shared = TestDataRunner()
    @Published private(set) var busy = false
    @Published private(set) var failed = false
    @Published private(set) var message = ""
    private let store = Store.shared, api = SupabaseAPI.shared

    func load() {
        run {
            try await self.ready()
            if TestData.info(self.store.db, self.store.settings).exists { _ = try await self.erase() }
            return try await self.create()
        }
    }
    func clear() {
        run {
            try await self.ready()
            return try await self.erase()
        }
    }
    private func run(_ work: @escaping @MainActor () async throws -> String) {
        guard !busy else { return }
        busy = true; failed = false; message = "Preparando…"
        Task {
            do { message = try await work() } catch {
                try? await sync()
                failed = true
                message = "Error: \(error.localizedDescription)."
                if TestData.info(store.db, store.settings).exists { message += " Lo que alcanzó a crearse se borra con \"Borrar datos de prueba\"." }
            }
            busy = false
        }
    }

    // Con lo último de la cuenta: así no se pisa nada que se haya cambiado en la web.
    private func ready() async throws {
        if Demo.on { throw APIError(message: "acá los datos ya son de mentira") }
        guard store.online else { throw APIError(message: "hace falta conexión") }
        try await sync()
    }
    private func sync() async throws {
        let since = Date()
        await store.refresh(written: true)
        guard let last = store.lastSync, last >= since else { throw APIError(message: store.lastError ?? "no se pudo leer tu cuenta") }
    }
    private func user() throws -> String {
        guard let id = store.userId else { throw APIError(message: "sin sesión, volvé a entrar") }
        return id
    }

    // ---------- Crear ----------
    private struct Row: Decodable { let id: JSON; let performedAt: String? }

    private func create() async throws -> String {
        let user = try user(), mine = JSON.string(user), db = store.db
        guard let data = TestData.build(exercises: db.exercises, settings: store.settings) else {
            throw APIError(message: "no encontré ejercicios conocidos en tu catálogo para armar entrenos")
        }
        // Las fechas que ya tienen peso o medidas no se tocan.
        let weightDays = Set(db.bodyweight.map(\.date)), measureDays = Set(db.measurements.map(\.date))
        let weights = data.bodyweight.filter { !weightDays.contains($0.date) }
        let measures = data.measurements.filter { !measureDays.contains($0.date) }
        let (profile, profileFields) = TestData.fill(db.profile), (goals, goalFields) = TestData.fill(db.goals)

        var td: JSON = ["createdAt": .string(Dates.isoString(Date())), "workouts": [], "bodyweight": [], "measurements": [], "routines": [], "apnea": [],
                        "profileFields": .array(profileFields.map(JSON.string)), "goalFields": .array(goalFields.map(JSON.string))]
        // Se anota desde el inicio: si algo falla a la mitad, se puede borrar.
        func note() { store.setSettings { $0["testData"] = td } }
        note()

        message = "Guardando rutinas…"
        var routines: [JSON] = []
        for r in data.routines {
            let row: JSON = ["user_id": mine, "name": .string(r.name), "scheduled_day": .string(r.day)]
            let made: [Row] = try await api.insert("routines", rows: [row])
            guard let id = made.first?.id else { throw APIError(message: "Supabase no devolvió la rutina") }
            routines.append(id)
            td["routines"] = .array(routines); note()
            let links: [JSON] = r.exercises.enumerated().map { i, e in ["routine_id": id, "exercise_id": JSON(e.id), "position": JSON(i + 1)] }
            let _: [JSON] = try await api.insert("routine_exercises", rows: links)
        }

        message = "Guardando entrenos…"
        let ids = try await insertWorkouts(data.workouts, mine)
        td["workouts"] = .array(Array(ids.values)); note()
        var sets: [JSON] = []
        for w in data.workouts {
            guard let id = ids[Self.key(w.date)] else { continue }
            for b in w.ex { for (i, s) in b.sets.enumerated() { sets.append(Self.setRow(id, b, i, s)) } }
        }
        for from in stride(from: 0, to: sets.count, by: 500) {
            let part = Array(sets[from..<min(from + 500, sets.count)])
            message = "Guardando series \(from + part.count)/\(sets.count)…"
            let _: [Row] = try await api.insert("workout_sets", rows: part)
        }

        message = "Guardando peso y medidas…"
        if !weights.isEmpty {
            let rows: [JSON] = weights.map { b in
                ["user_id": mine, "weight_kg": .number(b.weight), "body_fat_pct": JSON(b.bodyFat), "measured_at": .string(b.date), "note": .string(TestData.mark)]
            }
            let made: [Row] = try await api.insert("bodyweight_logs", rows: rows)
            td["bodyweight"] = .array(made.map(\.id))
        }
        if !measures.isEmpty {
            let rows: [JSON] = measures.map { m in
                var o: [String: JSON] = m.values.mapValues(JSON.number)
                o["user_id"] = mine; o["measured_at"] = .string(m.date); o["notes"] = .string(TestData.mark)
                return .object(o)
            }
            let made: [Row] = try await api.insert("body_measurements", rows: rows)
            td["measurements"] = .array(made.map(\.id))
        }
        note()

        message = "Guardando apnea…"
        if !profileFields.isEmpty { store.saveProfile(profile) }
        if !goalFields.isEmpty { store.saveGoals(goals) }
        let cycle = TestData.cyclePlan(data)
        var apnea = 0
        store.setSettings { s in
            if let cycle, let id = routines[safe: cycle.index] { s["routinePlans"][id.string ?? id.int.map(String.init) ?? ""] = cycle.plan }
            let list = TestData.addApnea(data, to: &s)
            apnea = list.count
            td["apnea"] = .array(list)
            s["testData"] = td
        }
        try? await sync()
        return "Listo: \(ids.count) entrenos, \(weights.count) pesos, \(measures.count) medidas, \(routines.count) rutinas y \(apnea) registros de apnea."
    }

    private static func key(_ d: Date) -> Int { Int((d.timeIntervalSince1970 * 1000).rounded()) }
    // Hora del entreno → su id.
    private func insertWorkouts(_ list: [Workout], _ user: JSON) async throws -> [Int: JSON] {
        var rows: [JSON] = list.map { w in
            ["user_id": user, "name": .string(w.name), "workout_type": "strength", "performed_at": .string(Dates.isoString(w.date)),
             "duration_minutes": JSON(w.durationMinutes), "notes": .string(TestData.mark)]
        }
        var made: [Row]
        do { made = try await api.insert("workouts", rows: rows) }
        catch let e as APIError where e.message.contains("duration_minutes") {
            for i in rows.indices { rows[i]["duration_minutes"] = .null }
            made = try await api.insert("workouts", rows: rows)
        }
        var out: [Int: JSON] = [:]
        for r in made { if let d = r.performedAt.flatMap(Dates.parse) { out[Self.key(d)] = r.id } }
        return out
    }
    private static func setRow(_ workout: JSON, _ b: WorkoutBlock, _ i: Int, _ s: SetRecord) -> JSON {
        ["workout_id": workout, "exercise_id": JSON(b.exerciseId), "set_number": JSON(i + 1),
         "weight_kg": s.w > 0 ? .number(s.w) : .null, "reps": s.reps > 0 ? JSON(s.reps) : .null,
         "duration_sec": JSON(s.durationSec), "distance_km": JSON(s.distanceKm), "note": JSON(SetKind.encode(s.kind, note: s.note))]
    }

    // ---------- Borrar ----------
    private func erase() async throws -> String {
        let user = try user(), settings = store.settings
        let routines = TestData.routineIds(store.db), gone = TestData.goneRoutineIds(store.db, settings)
        let profile = TestData.undo(store.db.profile, settings), goals = TestData.undo(store.db.goals, settings)
        message = "Borrando entrenos…"
        let workouts = try await removeMarked("workouts", "notes", user)
        message = "Borrando peso y medidas…"
        _ = try await removeMarked("bodyweight_logs", "note", user)
        _ = try await removeMarked("body_measurements", "notes", user)
        message = "Borrando rutinas…"
        if !routines.isEmpty {
            try await api.delete("routines", query: [URLQueryItem(name: "user_id", value: "eq.\(user)"), URLQueryItem(name: "id", value: "in.(\(routines.joined(separator: ",")))")])
        }
        message = "Borrando apnea…"
        if profile != store.db.profile { store.saveProfile(profile) }
        if goals != store.db.goals { store.saveGoals(goals) }
        var apnea = 0
        store.setSettings { apnea = TestData.clear(&$0, routineIds: routines + gone) }
        try? await sync()
        return "Borrado: \(workouts) entrenos, \(routines.count) rutinas y \(apnea) registros de apnea, más pesos y medidas de prueba."
    }
    // Solo filas de este usuario que todavía tienen la marca. Todas la llevan.
    private func removeMarked(_ table: String, _ column: String, _ user: String) async throws -> Int {
        let marked = [URLQueryItem(name: "user_id", value: "eq.\(user)"), URLQueryItem(name: column, value: "eq.\(TestData.mark)")]
        let rows: [Row] = try await api.select(table, query: marked + [URLQueryItem(name: "select", value: "id")])
        if !rows.isEmpty { try await api.delete(table, query: marked) }
        return rows.count
    }
}
