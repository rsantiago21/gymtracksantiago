// Los datos de GymTrack con la misma forma que state.db en la web
// (supabase-client.js, fetchAll).
import Foundation

public enum SetKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal, warmup, drop, failure
    public var id: String { rawValue }
    public var short: String { switch self { case .normal: return ""; case .warmup: return "C"; case .drop: return "D"; case .failure: return "F" } }
    public var label: String { switch self { case .normal: return "Normal"; case .warmup: return "Calentamiento"; case .drop: return "Drop set"; case .failure: return "Al fallo" } }
    public var hint: String {
        switch self {
        case .normal: return "Serie de trabajo"
        case .warmup: return "No cuenta en volumen ni récords"
        case .drop: return "Bajás el peso sin descansar"
        case .failure: return "Hasta no poder otra rep"
        }
    }
    private var tag: String? { switch self { case .normal: return nil; case .warmup: return "calentamiento"; case .drop: return "drop"; case .failure: return "fallo" } }

    // Nota guardada en la base → tipo y nota sin la etiqueta "[calentamiento]".
    public static func decode(_ raw: String?) -> (kind: SetKind, note: String) {
        let text = raw ?? ""
        let trimmed = text.drop { $0 == " " || $0 == "\n" || $0 == "\t" }
        guard trimmed.first == "[", let close = trimmed.firstIndex(of: "]") else { return (.normal, text) }
        let tag = trimmed[trimmed.index(after: trimmed.startIndex)..<close].lowercased()
        guard let k = allCases.first(where: { $0.tag == tag }) else { return (.normal, text) }
        return (k, String(trimmed[trimmed.index(after: close)...].drop { $0 == " " || $0 == "\n" || $0 == "\t" }))
    }
    public static func encode(_ kind: SetKind, note: String?) -> String? {
        let text = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let tag = kind.tag else { return text.isEmpty ? nil : text }
        return "[\(tag)]" + (text.isEmpty ? "" : " " + text)
    }
}

public struct Exercise: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var userId: String?
    public var name: String
    public var muscleGroup: String
    public var radarGroup: String?
    public var type: String               // weight, reps, time, cardio...
    public var notes: String
    public init(id: Int, userId: String? = nil, name: String, muscleGroup: String = "", radarGroup: String? = nil, type: String = "weight", notes: String = "") {
        self.id = id; self.userId = userId; self.name = name; self.muscleGroup = muscleGroup
        self.radarGroup = radarGroup; self.type = type; self.notes = notes
    }
    public var isMine: Bool { userId != nil }
}

public struct Routine: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var name: String
    public var scheduledDay: String?       // "monday"...
    public var exerciseIds: [Int]          // en orden
    public init(id: Int, name: String, scheduledDay: String? = nil, exerciseIds: [Int] = []) {
        self.id = id; self.name = name; self.scheduledDay = scheduledDay; self.exerciseIds = exerciseIds
    }
}

public struct SetRecord: Codable, Hashable, Sendable {
    public var w: Double                   // kg (0 = sin peso)
    public var reps: Int
    public var durationSec: Int?
    public var distanceKm: Double?
    public var note: String
    public var kind: SetKind
    public init(w: Double = 0, reps: Int = 0, durationSec: Int? = nil, distanceKm: Double? = nil, note: String = "", kind: SetKind = .normal) {
        self.w = w; self.reps = reps; self.durationSec = durationSec; self.distanceKm = distanceKm; self.note = note; self.kind = kind
    }
    public var isWarmup: Bool { kind == .warmup }
    public var e1rm: Double { w * (1 + Double(reps) / 30) }
}

public struct WorkoutBlock: Codable, Hashable, Sendable {
    public var exerciseId: Int?
    public var name: String
    public var muscleGroup: String
    public var radarGroup: String?
    public var type: String
    public var sets: [SetRecord]
    public var notes: String               // nota del ejercicio (se guarda en su primera serie)
    public init(exerciseId: Int?, name: String, muscleGroup: String = "", radarGroup: String? = nil, type: String = "weight", sets: [SetRecord] = [], notes: String = "") {
        self.exerciseId = exerciseId; self.name = name; self.muscleGroup = muscleGroup
        self.radarGroup = radarGroup; self.type = type; self.sets = sets; self.notes = notes
    }
    public var workSets: [SetRecord] { sets.filter { !$0.isWarmup } }
}

public struct Workout: Codable, Hashable, Identifiable, Sendable {
    public var id: String                  // id de Supabase, o "pending-..." si falta subirlo
    public var name: String
    public var date: Date
    public var type: String
    public var notes: String
    public var durationMinutes: Int?
    public var pending: Bool
    public var ex: [WorkoutBlock]
    public init(id: String, name: String, date: Date, type: String = "strength", notes: String = "", durationMinutes: Int? = nil, pending: Bool = false, ex: [WorkoutBlock] = []) {
        self.id = id; self.name = name; self.date = date; self.type = type; self.notes = notes
        self.durationMinutes = durationMinutes; self.pending = pending; self.ex = ex
    }
    public var workSetCount: Int { ex.reduce(0) { $0 + $1.workSets.count } }
    public var volume: Double { ex.reduce(0) { $0 + $1.workSets.reduce(0) { $0 + $1.w * Double($1.reps) } } }
}

public struct BodyweightLog: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var weight: Double              // kg
    public var bodyFat: Double?
    public var date: String                // "AAAA-MM-DD"
    public var note: String
    public init(id: String, weight: Double, bodyFat: Double? = nil, date: String, note: String = "") {
        self.id = id; self.weight = weight; self.bodyFat = bodyFat; self.date = date; self.note = note
    }
}

public struct Measurement: Codable, Hashable, Identifiable, Sendable {
    public static let fields = ["neck", "shoulders", "chest", "abdomen", "waist", "hips", "biceps_l", "biceps_r",
                                "forearm_l", "forearm_r", "thigh_l", "thigh_r", "calf_l", "calf_r"]
    public var id: String
    public var date: String                // "AAAA-MM-DD"
    public var values: [String: Double]    // claves de fields, en cm
    public var notes: String
    public init(id: String, date: String, values: [String: Double], notes: String = "") {
        self.id = id; self.date = date; self.values = values; self.notes = notes
    }
}

public struct AnatomyRow: Codable, Hashable, Sendable {
    public var exerciseId: Int
    public var muscleText: String
    public var zoneId: String
    public var role: String
    public var percent: Double
    public init(exerciseId: Int, muscleText: String, zoneId: String, role: String, percent: Double) {
        self.exerciseId = exerciseId; self.muscleText = muscleText; self.zoneId = zoneId; self.role = role; self.percent = percent
    }
}

public struct ExerciseMeta: Codable, Hashable, Sendable {
    public var exerciseId: Int
    public var movementPattern: String, equipment: String, focus: String
    public init(exerciseId: Int, movementPattern: String = "", equipment: String = "", focus: String = "") {
        self.exerciseId = exerciseId; self.movementPattern = movementPattern; self.equipment = equipment; self.focus = focus
    }
}

public struct UserProfile: Codable, Hashable, Sendable {
    public var sex: String?                // "male" / "female"
    public var birthdate: String?          // "AAAA-MM-DD"
    public var heightCm: Double?
    public var activityLevel: String?
    public var goal: String?
    public init(sex: String? = nil, birthdate: String? = nil, heightCm: Double? = nil, activityLevel: String? = nil, goal: String? = nil) {
        self.sex = sex; self.birthdate = birthdate; self.heightCm = heightCm; self.activityLevel = activityLevel; self.goal = goal
    }
}

public struct UserGoals: Codable, Hashable, Sendable {
    public var targetWeightKg: Double?, targetBodyFatPct: Double?
    public init(targetWeightKg: Double? = nil, targetBodyFatPct: Double? = nil) {
        self.targetWeightKg = targetWeightKg; self.targetBodyFatPct = targetBodyFatPct
    }
}

// Todo junto (state.db). workouts va del más nuevo al más viejo; bodyweight y
// measurements del más viejo al más nuevo, como en la web.
public struct Database: Codable, Sendable {
    public var exercises: [Exercise] = []
    public var routines: [Routine] = []
    public var workouts: [Workout] = []
    public var bodyweight: [BodyweightLog] = []
    public var measurements: [Measurement] = []
    public var anatomy: [AnatomyRow] = []
    public var meta: [ExerciseMeta] = []
    public var adminUserIds: [String] = []
    public var profile = UserProfile()
    public var goals = UserGoals()
    public init() {}

    public func exercise(_ id: Int?) -> Exercise? { id.flatMap { i in exercises.first { $0.id == i } } }
}

// Ajustes del usuario (user_settings.settings), con los mismos valores por
// defecto que js/core/state.js. raw guarda TODO, también lo que no se usa acá.
public struct Settings: Codable, Hashable, Sendable {
    public static let defaults: JSON = [
        "version": 2, "theme": "black", "accent": "#0ee8e1", "units": "kg", "weeklySessionGoal": 5,
        "trainingGoals": ["chest": 12, "back": 12, "legs": 12, "shoulders": 6, "core": 6, "arms": 4],
    ]
    public var raw: JSON
    public init(raw: JSON = Settings.defaults) {
        var o = Settings.defaults.object ?? [:]
        (raw.object ?? [:]).forEach { o[$0] = $1 }
        self.raw = .object(o)
    }
    public subscript(key: String) -> JSON { get { raw[key] } set { raw[key] = newValue } }

    public var theme: String { raw["theme"].string ?? "black" }
    public var accent: String { raw["accent"].string ?? "#0ee8e1" }
    public var units: String { raw["units"].string == "lb" ? "lb" : "kg" }
    public var weeklySessionGoal: Int { max(1, raw["weeklySessionGoal"].int ?? 5) }
    public var trainingGoals: [String: Double] { (raw["trainingGoals"].object ?? [:]).compactMapValues(\.number) }
    public var archivedExercises: Set<Int> { Set((raw["archivedExercises"].array ?? []).compactMap(\.int)) }
}
