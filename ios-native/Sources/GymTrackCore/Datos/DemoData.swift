// Datos de mentira para probar la app en el iPhone simulado y en las pruebas
// (variable GYMTRACK_DEMO). Siempre salen iguales: usan un azar con semilla.
import Foundation

public struct SeededRandom: RandomNumberGenerator {
    private var s: UInt64
    public init(_ seed: UInt64) { s = seed }
    public mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

public enum DemoData {
    typealias A = [(zone: String, role: String, pct: Double)]
    private static let catalog: [(String, String, String, String, Double, A)] = [
        ("Press de banca", "Pecho", "chest", "weight", 70, [("chest_mid", "primary", 60), ("triceps_lateral", "secondary", 20), ("front_delts", "secondary", 20)]),
        ("Press inclinado con mancuernas", "Pecho", "chest", "weight", 26, [("chest_upper", "primary", 65), ("front_delts", "secondary", 25), ("triceps_lateral", "assistant", 10)]),
        ("Press militar", "Hombros", "shoulders", "weight", 42, [("front_delts", "primary", 55), ("side_delts", "secondary", 20), ("triceps_long", "secondary", 25)]),
        ("Elevaciones laterales", "Hombros", "shoulders", "weight", 10, [("side_delts", "primary", 90), ("traps", "assistant", 10)]),
        ("Extensión de tríceps en polea", "Tríceps", "arms", "weight", 28, [("triceps_lateral", "primary", 60), ("triceps_long", "primary", 40)]),
        ("Dominadas", "Espalda", "back", "reps", 0, [("lats", "primary", 65), ("biceps_long", "secondary", 25), ("rear_delts", "assistant", 10)]),
        ("Remo con barra", "Espalda", "back", "weight", 62, [("lats", "primary", 45), ("traps", "secondary", 25), ("rear_delts", "secondary", 15), ("lower_back", "assistant", 15)]),
        ("Jalón al pecho", "Espalda", "back", "weight", 55, [("lats", "primary", 70), ("biceps_short", "secondary", 30)]),
        ("Curl con barra", "Bíceps", "arms", "weight", 30, [("biceps_short", "primary", 50), ("biceps_long", "primary", 35), ("forearm_flexors", "assistant", 15)]),
        ("Curl martillo", "Bíceps", "arms", "weight", 14, [("biceps_long", "primary", 55), ("forearm_extensors", "secondary", 45)]),
        ("Sentadilla", "Piernas", "legs", "weight", 92, [("quads", "primary", 60), ("glutes", "secondary", 25), ("lower_back", "assistant", 15)]),
        ("Peso muerto rumano", "Piernas", "legs", "weight", 80, [("hamstrings", "primary", 55), ("glutes", "secondary", 30), ("lower_back", "assistant", 15)]),
        ("Prensa de piernas", "Piernas", "legs", "weight", 160, [("quads", "primary", 70), ("glutes", "secondary", 30)]),
        ("Curl femoral", "Piernas", "legs", "weight", 40, [("hamstrings", "primary", 100)]),
        ("Elevación de talones", "Piernas", "legs", "weight", 70, [("calves", "primary", 100)]),
        ("Crunch en polea", "Core", "core", "weight", 40, [("abs", "primary", 80), ("obliques", "secondary", 20)]),
        ("Plancha", "Core", "core", "time", 0, [("abs", "primary", 70), ("obliques", "secondary", 30)]),
        ("Bicicleta", "Piernas", "legs", "cardio", 0, [("quads", "primary", 100)]),
    ]
    private static let days: [(String, String, [Int])] = [
        ("Empuje", "monday", [1, 2, 3, 4, 5]), ("Jalón", "wednesday", [6, 7, 8, 9, 10]), ("Pierna", "friday", [11, 12, 13, 14, 15, 16]),
    ]

    public static func database(now: Date = Date()) -> Database {
        var rng = SeededRandom(7)
        var db = Database()
        for (i, c) in catalog.enumerated() {
            let id = i + 1
            db.exercises.append(Exercise(id: id, userId: id == 18 ? "demo" : nil, name: c.0, muscleGroup: c.1, radarGroup: c.2, type: c.3))
            db.anatomy += c.5.map { AnatomyRow(exerciseId: id, muscleText: Zones.label($0.zone), zoneId: $0.zone, role: $0.role, percent: $0.pct) }
            db.meta.append(ExerciseMeta(exerciseId: id, movementPattern: "", equipment: ["Barra", "Mancuernas", "Polea", "Máquina"][i % 4], focus: ""))
        }
        db.routines = days.enumerated().map { Routine(id: $0 + 1, name: $1.0, scheduledDay: $1.1, exerciseIds: $1.2) }
        // Hoy siempre hay una rutina, para poder probar el entreno.
        db.routines.append(Routine(id: 4, name: "Cuerpo completo", scheduledDay: Dates.dayKey(now), exerciseIds: [1, 7, 11, 3, 16]))

        let weeks = 16, today = Dates.startOfDay(now)
        var turn = 0
        for back in stride(from: weeks * 7, through: 1, by: -1) {
            let d = Dates.addDays(today, -back), t = 1 - Double(back) / Double(weeks * 7)
            if back % 3 == 0 {
                db.bodyweight.append(BodyweightLog(id: "bw\(back)", weight: Units.round(82 - 3.5 * t + Double.random(in: -0.5...0.5, using: &rng), 1),
                                                   bodyFat: back % 9 == 0 ? Units.round(19 - 3 * t, 1) : nil, date: Dates.iso(d)))
            }
            if back % 28 == 1 {
                db.measurements.append(Measurement(id: "m\(back)", date: Dates.iso(d), values: [
                    "neck": 39, "shoulders": 118 + 3 * t, "chest": 101 + 2 * t, "abdomen": 90 - 4 * t, "waist": 86 - 4 * t, "hips": 99 - 1.5 * t,
                    "biceps_l": 34.7 + 1.2 * t, "biceps_r": 35 + 1.2 * t, "forearm_l": 29.3, "forearm_r": 29.5,
                    "thigh_l": 57 + 1.5 * t, "thigh_r": 57.3 + 1.5 * t, "calf_l": 37.5, "calf_r": 37.6].mapValues { Units.round($0, 1) }))
            }
            let wd = Dates.dayKey(d)
            guard ["monday", "wednesday", "friday", "saturday"].contains(wd) || back == 1, back / 7 != 8 else { continue }
            let plan = days[turn % 3]; turn += 1
            let blocks = plan.2.map { id -> WorkoutBlock in
                let c = catalog[id - 1]
                var sets: [SetRecord] = []
                let step = c.4 < 20 ? 1.0 : 2.5
                let work = c.4 == 0 ? 0 : max(step, (c.4 * (0.8 + 0.25 * t) / step).rounded() * step)
                if id == plan.2[0], work > 20 { sets.append(SetRecord(w: (work / 2 / step).rounded() * step, reps: 10, kind: .warmup)) }
                for s in 0..<3 {
                    let reps = Int.random(in: 7...11, using: &rng) - s
                    sets.append(c.3 == "time" ? SetRecord(durationSec: 40 + 5 * s) : SetRecord(w: work, reps: reps, kind: s == 2 && id % 4 == 0 ? .failure : .normal))
                }
                return WorkoutBlock(exerciseId: id, name: c.0, muscleGroup: c.1, radarGroup: c.2, type: c.3, sets: sets)
            }
            db.workouts.insert(Workout(id: "w\(back)", name: plan.0, date: d.addingTimeInterval(Double(Int.random(in: 6...19, using: &rng)) * 3600),
                                       durationMinutes: Int.random(in: 48...78, using: &rng), ex: blocks), at: 0)
        }
        db.adminUserIds = ["demo"]
        db.profile = UserProfile(sex: "m", birthdate: "1998-06-15", heightCm: 176, activityLevel: "moderate", goal: "recomp")
        db.goals = UserGoals(targetWeightKg: 76, targetBodyFatPct: 14)
        return db
    }

    public static func settings(now: Date = Date()) -> JSON {
        ["theme": "black", "accent": "#0ee8e1", "units": "kg", "weeklySessionGoal": 4]
    }
}
