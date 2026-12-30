// Datos de prueba: unos 4 meses de entrenos, peso, medidas, rutinas y apnea
// para revisar todas las pantallas. Versión Swift de test-data.js, con las
// mismas marcas: lo que carga la web lo borra la app, y al revés.
//  - Los ids quedan en settings.testData.
//  - Cada fila lleva su marca: nota "Datos de prueba", rutinas que terminan en
//    "(prueba)" y apnea con id "ap_test_…".
import Foundation

public enum TestData {
    public static let mark = "Datos de prueba", suffix = " (prueba)", apneaPrefix = "ap_test_"
    static let weeks = 16, day = 86400.0
    public typealias Random = () -> Double          // 0..<1

    // ---------- Plan ----------
    // Cada hueco acepta varios ejercicios de la guía: va el primero que exista.
    struct Slot { let keys: [String]; let sets: Int; let lo: Int, hi: Int; var warm = false; var finisher: SetKind? }
    struct PlanSlot { let slot: Slot; let ex: Exercise; let std: (r: Double, bw: Bool)?; let factor: Double }
    struct PlanDay { let name: String; let slots: [PlanSlot] }

    static let days: [(String, [Slot])] = [
        ("Empuje", [
            Slot(keys: ["bench", "bench_machine", "bench_db"], sets: 4, lo: 5, hi: 8, warm: true),
            Slot(keys: ["bench_incline_db", "bench_incline", "bench_incline_smith"], sets: 3, lo: 8, hi: 10),
            Slot(keys: ["ohp", "ohp_db", "ohp_machine", "arnold"], sets: 3, lo: 6, hi: 10),
            Slot(keys: ["lateral"], sets: 3, lo: 12, hi: 15, finisher: .drop),
            Slot(keys: ["fly_cable", "fly_machine", "fly_db"], sets: 3, lo: 10, hi: 12),
            Slot(keys: ["tri_pushdown", "tri_rope", "tri_overhead", "tri_skull"], sets: 3, lo: 10, hi: 12, finisher: .failure),
            Slot(keys: ["dips", "pushup"], sets: 2, lo: 8, hi: 12),
        ]),
        ("Jalón", [
            Slot(keys: ["pullup", "chinup", "pulldown"], sets: 4, lo: 6, hi: 10, warm: true),
            Slot(keys: ["row_bb", "row_tbar", "row_machine", "row_db"], sets: 4, lo: 6, hi: 10),
            Slot(keys: ["pulldown", "pulldown_close", "row_cable"], sets: 3, lo: 10, hi: 12),
            Slot(keys: ["facepull", "reardelt"], sets: 3, lo: 12, hi: 15),
            Slot(keys: ["curl", "curl_db", "curl_cable", "curl_preacher"], sets: 3, lo: 8, hi: 12, finisher: .drop),
            Slot(keys: ["curl_hammer"], sets: 2, lo: 10, hi: 12),
            Slot(keys: ["shrug", "farmer"], sets: 2, lo: 10, hi: 12),
        ]),
        ("Pierna", [
            Slot(keys: ["squat", "squat_smith", "squat_hack", "legpress"], sets: 4, lo: 5, hi: 8, warm: true),
            Slot(keys: ["deadlift_romanian", "deadlift", "goodmorning"], sets: 3, lo: 6, hi: 10),
            Slot(keys: ["legpress", "squat_bulgarian", "lunge"], sets: 3, lo: 10, hi: 12),
            Slot(keys: ["legcurl", "legcurl_seated"], sets: 3, lo: 10, hi: 12),
            Slot(keys: ["legext"], sets: 3, lo: 12, hi: 15, finisher: .failure),
            Slot(keys: ["hipthrust", "glutebridge"], sets: 3, lo: 8, hi: 12),
            Slot(keys: ["calf", "calf_seated"], sets: 3, lo: 12, hi: 15),
            Slot(keys: ["crunch_cable", "crunch_machine", "plank", "legraise_hanging", "crunch"], sets: 3, lo: 12, hi: 15),
        ]),
    ]
    // 1RM / peso corporal de nivel intermedio (STANDARDS en strength-score.js), solo los del plan.
    private static let weightStandards: [String: Double] = [
        "bench": 1.0, "bench_machine": 0.95, "bench_db": 0.37, "bench_incline_db": 0.32, "bench_incline": 0.85, "bench_incline_smith": 0.85,
        "ohp": 0.65, "ohp_db": 0.27, "ohp_machine": 0.6, "arnold": 0.25, "lateral": 0.15, "fly_cable": 0.25, "fly_machine": 0.7, "fly_db": 0.22,
        "tri_pushdown": 0.55, "tri_rope": 0.45, "tri_overhead": 0.4, "tri_skull": 0.45,
        "pulldown": 0.85, "pulldown_close": 0.85, "row_bb": 0.9, "row_tbar": 0.9, "row_machine": 0.85, "row_db": 0.45, "row_cable": 0.85,
        "facepull": 0.45, "reardelt": 0.15, "curl": 0.5, "curl_db": 0.22, "curl_cable": 0.45, "curl_preacher": 0.42, "curl_hammer": 0.24, "shrug": 1.4,
        "squat": 1.4, "squat_smith": 1.4, "squat_hack": 1.6, "legpress": 2.6, "deadlift_romanian": 1.25, "deadlift": 1.75, "goodmorning": 0.7,
        "squat_bulgarian": 0.35, "lunge": 0.35, "legcurl": 0.75, "legcurl_seated": 0.8, "legext": 1.0, "hipthrust": 1.6, "glutebridge": 1.4,
        "calf": 1.5, "calf_seated": 1.0, "crunch_cable": 0.8, "crunch_machine": 0.8,
    ]
    private static let bodyStandards: [String: Double] = ["pushup": 1.15, "dips": 1.45, "pullup": 1.35, "chinup": 1.4]
    private static func standard(_ key: String) -> (r: Double, bw: Bool)? {
        if let r = weightStandards[key] { return (r, false) }
        return bodyStandards[key].map { ($0, true) }
    }

    // ---------- Azar y redondeos, iguales a los de la web ----------
    private static func rnd(_ a: Double, _ b: Double, _ r: Random) -> Double { a + r() * (b - a) }
    private static func irnd(_ a: Int, _ b: Int, _ r: Random) -> Int { Int(floor(rnd(Double(a), Double(b + 1), r))) }
    private static func pick<T>(_ a: [T], _ r: Random) -> T { a[Int(floor(r() * Double(a.count)))] }
    private static func jsRound(_ v: Double) -> Double { floor(v + 0.5) }
    private static func plates(_ kg: Double, _ step: Double) -> Double { max(step, jsRound(kg / step) * step) }
    // toFixed(1): los empates exactos (x,25 y x,75) suben.
    private static func fix(_ v: Double) -> Double {
        let q = v * 4
        if q == q.rounded(), Int(q) % 2 != 0 { return (v * 10).rounded() / 10 }
        return Double(String(format: "%.1f", v)) ?? v
    }

    static func plan(_ exercises: [Exercise], settings: Settings, _ r: Random) -> [PlanDay] {
        let archived = settings.archivedExercises
        var map: [String: Exercise] = [:]
        for e in exercises where !archived.contains(e.id) && ["weight", "reps", "time", ""].contains(e.type) {
            guard let g = settings.guide(for: e) else { continue }
            // Mejor los ejercicios propios que los del catálogo general.
            if map[g.key] == nil || (map[g.key]!.userId == nil && e.userId != nil) { map[g.key] = e }
        }
        var used = Set<Int>()
        return days.compactMap { name, slots in
            let list = slots.compactMap { s -> PlanSlot? in
                guard let key = s.keys.first(where: { k in map[k].map { !used.contains($0.id) } ?? false }), let ex = map[key] else { return nil }
                used.insert(ex.id)
                return PlanSlot(slot: s, ex: ex, std: standard(key), factor: rnd(0.78, 1.22, r))
            }
            return list.isEmpty ? nil : PlanDay(name: name, slots: list)
        }
    }

    // ---------- Todo lo que se va a crear ----------
    public struct NewRoutine: Sendable { public let name: String, day: String, template: String; public let exercises: [Exercise] }
    public struct Built: Sendable {
        public var bodyweight: [BodyweightLog] = []
        public var measurements: [Measurement] = []
        public var workouts: [Workout] = []          // del más viejo al más nuevo
        public var routines: [NewRoutine] = []
        public var apneaRecords: [JSON] = []
        public var apneaSessions: [JSON] = []
    }

    // Vacío si no hay ejercicios conocidos en el catálogo.
    public static func build(exercises: [Exercise], settings: Settings, now: Date = Date(), random r: Random = { Double.random(in: 0..<1) }) -> Built? {
        let plan = plan(exercises, settings: settings, r)
        guard !plan.isEmpty else { return nil }
        let cal = Dates.calendar
        let end = Dates.startOfDay(now), span = Double(weeks * 7) * day, start = end.addingTimeInterval(-span)
        let bwStart = 82.0, bwEnd = 78.5
        func bw(_ t: Double) -> Double { bwStart + (bwEnd - bwStart) * t }
        func at(_ d: Date) -> Double { d.timeIntervalSince(start) / span }
        var out = Built()

        // Peso corporal: baja de ~82 a ~78,5 kg; grasa de 19 a 16 %.
        var d = start
        while d < end {
            let t = at(d)
            let w = fix(bw(t) + rnd(-0.6, 0.6, r))
            let fat = r() < 0.35 ? fix(19 - 3 * t + rnd(-0.4, 0.4, r)) : nil
            out.bodyweight.append(BodyweightLog(id: "", weight: w, bodyFat: fat, date: Dates.iso(d), note: mark))
            d = d.addingTimeInterval(Double(irnd(2, 4, r)) * day)
        }

        // Medidas: una cada 4 semanas.
        for w in stride(from: 0, through: weeks, by: 4) {
            let t = Double(w) / Double(weeks), d = start.addingTimeInterval(Double(w * 7) * day + day)
            if d >= end { break }
            let arm = 35 + 1.2 * t, fore = 29.5 + 0.5 * t, thigh = 57 + 1.5 * t, calf = 37.5 + 0.5 * t
            let v: [String: Double] = [
                "neck": 39 + rnd(-0.2, 0.2, r), "shoulders": 118 + 3 * t, "chest": 101 + 2 * t, "abdomen": 90 - 4 * t, "waist": 86 - 4 * t, "hips": 99 - 1.5 * t,
                "biceps_l": arm - 0.3, "biceps_r": arm, "forearm_l": fore - 0.2, "forearm_r": fore,
                "thigh_l": thigh, "thigh_r": thigh + 0.3, "calf_l": calf, "calf_r": calf,
            ]
            out.measurements.append(Measurement(id: "", date: Dates.iso(d), values: v.mapValues(fix), notes: mark))
        }

        // Entrenos: 3 a 5 por semana, con una semana de descanso y otra de descarga.
        let off = weeks / 2, deload = off - 1
        let options = [[1, 3, 5], [1, 2, 4, 5], [1, 2, 3, 5, 6], [1, 2, 4, 5, 6]]
        var turn = 0
        func add(_ day: PlanDay, _ date: Date, _ t: Double, _ body: Double, _ load: Double, minutes: () -> Int) {
            let blocks = day.slots.map { block($0, t, body, load, r) }
            out.workouts.append(Workout(id: "", name: day.name + suffix, date: date, notes: mark, durationMinutes: minutes(), ex: blocks))
        }
        for w in 0..<weeks where w != off {
            for dow in pick(options, r) {
                let base = start.addingTimeInterval(Double(w * 7) * day)
                let move = (dow - (cal.component(.weekday, from: base) - 1) + 7) % 7
                let target = Dates.addDays(base, move)
                let hour = irnd(6, 19, r), minute = pick([0, 10, 15, 30, 40, 45], r)
                guard let d = cal.date(bySettingHour: hour, minute: minute, second: 0, of: target), d < end, d >= start else { continue }
                let t = at(d), day = plan[turn % plan.count]
                turn += 1
                add(day, d, t, bw(t), w == deload ? 0.85 : 1) { irnd(48, 78, r) }
            }
        }
        // Uno ayer, para que "esta semana" y el mapa de calor tengan datos.
        let yesterday = Dates.addDays(end, -1)
        if !out.workouts.contains(where: { Dates.iso($0.date) == Dates.iso(yesterday) }) {
            add(plan[turn % plan.count], cal.date(bySettingHour: 18, minute: 30, second: 0, of: yesterday) ?? yesterday, 1, bwEnd, 1) { 62 }
        }
        out.workouts = out.workouts.enumerated().sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }.map(\.element)

        // Una rutina para cada día: así siempre hay una "de hoy".
        let week = [("monday", "Lunes"), ("tuesday", "Martes"), ("wednesday", "Miércoles"), ("thursday", "Jueves"), ("friday", "Viernes"), ("saturday", "Sábado")]
        for (i, w) in week.enumerated() {
            let p = plan[i % plan.count]
            out.routines.append(NewRoutine(name: "\(w.1) · \(p.name)\(suffix)", day: w.0, template: p.name, exercises: p.slots.map(\.ex)))
        }
        out.routines.append(NewRoutine(name: "Domingo · Cuerpo completo\(suffix)", day: "sunday", template: "Cuerpo completo",
                                       exercises: plan.flatMap { $0.slots.prefix(2).map(\.ex) }))

        // Apnea: récords que mejoran y algunas tablas. Ids nuevos cada vez.
        let stamp = String(Int(now.timeIntervalSince1970 * 1000), radix: 36)
        var pb = 95.0
        for w in stride(from: 0, to: weeks, by: 2) {
            let noon = start.addingTimeInterval(Double(w * 7) * day + 2 * day)
            guard let d = cal.date(bySettingHour: 7, minute: 0, second: 0, of: noon), d < end else { break }
            pb = jsRound(pb + rnd(2, 8, r))
            out.apneaRecords.append(["id": .string("\(apneaPrefix)\(stamp)_r\(w)"), "date": .string(Dates.isoString(d)), "sec": .number(pb),
                                     "contraction": .number(jsRound(pb * rnd(0.55, 0.7, r))), "manual": false])
            for (k, type) in [(4.0, "co2"), (5.0, "o2")] {
                let s = d.addingTimeInterval(k * day)
                if s >= end { continue }
                var all = true
                let rounds: [JSON] = (0..<8).map { i in
                    let hold = type == "co2" ? jsRound(pb * 0.5) : jsRound(pb * (0.4 + Double(i) * 0.05))
                    let full = i < 7 || r() < 0.6
                    if !full { all = false }
                    return ["breathe": .number(type == "co2" ? Double(max(15, 120 - i * 15)) : 120), "hold": .number(hold),
                            "held": .number(full ? hold : jsRound(hold * 0.8)), "full": .bool(full)]
                }
                out.apneaSessions.append(["id": .string("\(apneaPrefix)\(stamp)_\(type)\(w)"), "date": .string(Dates.isoString(s)), "type": .string(type),
                                          "pb": .number(pb), "rounds": .array(rounds), "completed": .bool(all), "stopped": false])
            }
        }
        return out
    }

    private static func block(_ s: PlanSlot, _ t: Double, _ body: Double, _ deload: Double, _ r: Random) -> WorkoutBlock {
        let type = s.ex.type.isEmpty ? "weight" : s.ex.type, slot = s.slot
        let progress = (0.72 + 0.3 * t) * deload * s.factor
        let mid = Double(slot.lo + slot.hi) / 2
        var sets: [SetRecord] = []
        if type == "time" {
            sets = Array(repeating: SetRecord(durationSec: Int(jsRound((30 + 40 * t) / 5) * 5)), count: slot.sets)
        } else {
            var work = 0.0
            if let std = s.std { if !std.bw { work = std.r * body * progress / (1 + mid / 30) } } else { work = 20 * progress }
            let step = work < 20 ? 1.0 : 2.5
            let noLoad = s.std?.bw == true || type == "reps"
            if slot.warm, !noLoad, work > 20 { sets.append(SetRecord(w: plates(work * 0.5, step), reps: 10, kind: .warmup)) }
            for i in 0..<slot.sets {
                let last = i == slot.sets - 1
                var reps = irnd(slot.lo, slot.hi, r)
                if last { reps -= irnd(0, 2, r) }
                if noLoad { reps = max(3, Int(jsRound(mid * (0.7 + 0.5 * t) * s.factor)) - i / 2) }
                reps = max(1, reps)
                let w = noLoad ? 0 : plates(work, step)
                var kind = SetKind.normal
                if last, let f = slot.finisher, r() < 0.6 { kind = f }
                sets.append(SetRecord(w: w, reps: reps, kind: kind))
                if kind == .drop, !noLoad { sets.append(SetRecord(w: plates(w * 0.7, step), reps: reps + irnd(2, 4, r), kind: .drop)) }
            }
        }
        return WorkoutBlock(exerciseId: s.ex.id, name: s.ex.name, muscleGroup: s.ex.muscleGroup, radarGroup: s.ex.radarGroup, type: type, sets: sets)
    }

    // ---------- Qué hay cargado ----------
    public struct Info: Equatable, Sendable { public var exists: Bool, createdAt: Date?, workouts: Int }
    static func ids(_ s: JSON, _ key: String) -> [String] { (s["testData"][key].array ?? []).compactMap { $0.string ?? $0.int.map(String.init) } }
    public static func info(_ db: Database, _ settings: Settings) -> Info {
        let list = Set(ids(settings.raw, "workouts")), created = settings["testData"]["createdAt"].string
        let n = db.workouts.filter { $0.notes == mark || list.contains($0.id) }.count
        return Info(exists: created != nil || n > 0, createdAt: created.flatMap(Dates.parse), workouts: n)
    }
    // Solo se borra lo que todavía tiene la marca: si le cambió el nombre a una
    // rutina, o escribió su peso real en una fecha de prueba, eso ya es suyo.
    public static func routineIds(_ db: Database) -> [String] { db.routines.filter { $0.name.hasSuffix(suffix) }.map { String($0.id) } }
    // Las que ya no existen dejan sus planes en los ajustes: también se limpian.
    public static func goneRoutineIds(_ db: Database, _ settings: Settings) -> [String] {
        let alive = Set(db.routines.map { String($0.id) })
        return ids(settings.raw, "routines").filter { !alive.contains($0) }
    }

    // ---------- Perfil y metas: solo se llenan los campos vacíos ----------
    private static let person = UserProfile(sex: "m", birthdate: "1998-06-15", heightCm: 176, activityLevel: "moderate", goal: "recomp")
    private static let target = UserGoals(targetWeightKg: 76, targetBodyFatPct: 14)
    public static func fill(_ p: UserProfile) -> (profile: UserProfile, fields: [String]) {
        var out = p, f: [String] = []
        if (p.sex ?? "").isEmpty { out.sex = person.sex; f.append("sex") }
        if (p.heightCm ?? 0) == 0 { out.heightCm = person.heightCm; f.append("height_cm") }
        if (p.birthdate ?? "").isEmpty { out.birthdate = person.birthdate; f.append("birthdate") }
        if (p.activityLevel ?? "").isEmpty { out.activityLevel = person.activityLevel; f.append("activity_level") }
        if (p.goal ?? "").isEmpty { out.goal = person.goal; f.append("goal") }
        return (out, f)
    }
    public static func fill(_ g: UserGoals) -> (goals: UserGoals, fields: [String]) {
        var out = g, f: [String] = []
        if g.targetWeightKg == nil { out.targetWeightKg = target.targetWeightKg; f.append("target_weight_kg") }
        if g.targetBodyFatPct == nil { out.targetBodyFatPct = target.targetBodyFatPct; f.append("target_body_fat_pct") }
        return (out, f)
    }
    // Al borrar se vacían esos campos, salvo los que él ya cambió a mano.
    public static func undo(_ p: UserProfile, _ settings: Settings) -> UserProfile {
        var out = p
        for f in ids(settings.raw, "profileFields") {
            switch f {
            case "sex": if p.sex == person.sex { out.sex = nil }
            case "height_cm": if p.heightCm == person.heightCm { out.heightCm = nil }
            case "birthdate": if p.birthdate == person.birthdate { out.birthdate = nil }
            case "activity_level": if p.activityLevel == person.activityLevel { out.activityLevel = nil }
            case "goal": if p.goal == person.goal { out.goal = nil }
            default: break
            }
        }
        return out
    }
    public static func undo(_ g: UserGoals, _ settings: Settings) -> UserGoals {
        var out = g
        let f = ids(settings.raw, "goalFields")
        if f.contains("target_weight_kg"), g.targetWeightKg == target.targetWeightKg { out.targetWeightKg = nil }
        if f.contains("target_body_fat_pct"), g.targetBodyFatPct == target.targetBodyFatPct { out.targetBodyFatPct = nil }
        return out
    }

    // ---------- Ajustes ----------
    // Plan por ciclos en la primera rutina de Pierna (o la primera).
    public static func cyclePlan(_ built: Built, now: Date = Date()) -> (index: Int, plan: JSON)? {
        guard !built.routines.isEmpty else { return nil }
        let index = built.routines.firstIndex { $0.template == "Pierna" } ?? 0
        var refs: [String: JSON] = [:]
        for ex in built.routines[index].exercises {
            guard let b = built.workouts.reversed().lazy.compactMap({ w in w.ex.first { $0.exerciseId == ex.id } }).first else { continue }
            let top = b.workSets.map(\.w).max() ?? 0
            if top > 0 { refs[ex.name.lowercased()] = .number(top) }
        }
        return (index, ["enabled": true, "startDate": .string(Dates.iso(now.addingTimeInterval(-20 * day))), "cycleDays": 15, "refs": .object(refs), "phases": [
            ["sets": 3, "reps": "12", "pct": "65"], ["sets": 4, "reps": "10", "pct": "70"], ["sets": 4, "reps": "8", "pct": "75"], ["sets": 5, "reps": "5", "pct": "82,5"],
        ]])
    }
    // Suma la apnea de prueba sin tocar la propia. Devuelve sus ids.
    public static func addApnea(_ built: Built, to s: inout JSON) -> [JSON] {
        func byDate(_ a: JSON, _ b: JSON) -> Bool { (a["date"].string ?? "") < (b["date"].string ?? "") }
        s["apnea"]["records"] = .array(((s["apnea"]["records"].array ?? []) + built.apneaRecords).sorted(by: byDate))
        s["apnea"]["sessions"] = .array(((s["apnea"]["sessions"].array ?? []) + built.apneaSessions).sorted(by: byDate))
        return (built.apneaRecords + built.apneaSessions).map { $0["id"] }
    }
    // Quita de los ajustes todo lo de prueba. Devuelve cuántos registros de apnea había.
    @discardableResult
    public static func clear(_ s: inout JSON, routineIds: [String]) -> Int {
        for id in routineIds {
            for k in ["routinePlans", "routineSets"] where !s[k][id].isNull { s[k][id] = .null }
        }
        func test(_ j: JSON) -> Bool { j["id"].string?.hasPrefix(apneaPrefix) == true }
        var gone: [JSON] = []
        for k in ["records", "sessions"] {
            let all = s["apnea"][k].array ?? [], mine = all.filter { !test($0) }
            guard mine.count != all.count else { continue }
            gone += all.filter(test).map { $0["id"] }
            s["apnea"][k] = .array(mine)
        }
        // La web junta su copia del teléfono: necesita saber qué se borró.
        if !gone.isEmpty { s["apnea"]["deleted"] = .array(Array(((s["apnea"]["deleted"].array ?? []) + gone).suffix(400))) }
        s["testData"] = .null
        return gone.count
    }
}
