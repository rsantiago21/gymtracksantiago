// Cuentas de Progreso: datos alrededor de la silueta, series de las gráficas,
// medidas y progreso de cada músculo y ejercicio (js/features/body/zone-modal.js).
import Foundation

public struct TrendPoint: Hashable, Sendable, Identifiable {
    public let date: Date, value: Double
    public var id: Date { date }
    public init(date: Date, value: Double) { self.date = date; self.value = value }
}

public enum ProgressStats {
    // Entrenos de los últimos n días, con hoy.
    public static func workouts(_ list: [Workout], days: Int, now: Date = Date()) -> Int {
        let r = Dates.lastDays(days, now: now)
        return list.filter { r.contains($0.date) }.count
    }
    // Series de trabajo por semana (lunes a domingo); la última es esta.
    public static func setsPerWeek(_ list: [Workout], weeks: Int = 6, now: Date = Date()) -> [Int] {
        let start = Dates.startOfWeek(now)
        return (0..<weeks).reversed().map { i in
            let a = Dates.addDays(start, -7 * i), b = Dates.addDays(a, 7)
            return list.filter { $0.date >= a && $0.date < b }.reduce(0) { $0 + $1.workSetCount }
        }
    }
    public static func weekNames(_ weeks: Int = 6, now: Date = Date()) -> [String] {
        let start = Dates.startOfWeek(now)
        return (0..<weeks).reversed().map { i in
            let c = Dates.calendar.dateComponents([.day, .month], from: Dates.addDays(start, -7 * i))
            return i == 0 ? "Esta semana" : "Semana del \(c.day!)/\(c.month!)"
        }
    }

    // Mapa de calor por zona general: todos los músculos de una zona con el valor
    // del más trabajado. Las tres partes del pecho cuentan como pecho.
    public static func generalHeat(_ heat: [String: Double]) -> [String: Double] {
        var top: [String: Double] = [:]
        for (z, v) in heat {
            guard let g = GeneralZone.of(muscle: z.hasPrefix("chest") ? "chest" : z) else { continue }
            top[g.id] = max(top[g.id] ?? 0, v)
        }
        var out: [String: Double] = [:]
        for g in GeneralZone.all { if let v = top[g.id] { g.muscles.forEach { out[$0] = v } } }
        return out
    }

    // Solo los puntos de los últimos n días (0 = todos).
    public static func recent(_ p: [TrendPoint], days: Int, now: Date = Date()) -> [TrendPoint] {
        guard days > 0 else { return p }
        let from = Dates.lastDays(days, now: now).lowerBound
        return p.filter { $0.date >= from }
    }
    // Puntos que se rotulan: último, primero, máximo y mínimo.
    public static func keyIndexes(_ p: [TrendPoint]) -> Set<Int> {
        guard !p.isEmpty else { return [] }
        var lo = 0, hi = 0
        for (i, x) in p.enumerated() { if x.value < p[lo].value { lo = i }; if x.value > p[hi].value { hi = i } }
        return [0, p.count - 1, lo, hi]
    }
}

public enum BodyMeasures {
    public static let labels: [String: String] = [
        "neck": "Cuello", "shoulders": "Hombros", "chest": "Pecho", "abdomen": "Abdomen", "waist": "Cintura", "hips": "Cadera",
        "biceps_l": "Bíceps izq.", "biceps_r": "Bíceps der.", "forearm_l": "Antebrazo izq.", "forearm_r": "Antebrazo der.",
        "thigh_l": "Muslo izq.", "thigh_r": "Muslo der.", "calf_l": "Pantorrilla izq.", "calf_r": "Pantorrilla der.",
    ]
    public static func label(_ key: String) -> String { labels[key] ?? key }
    public static func text(_ v: Double?) -> String { v.map { "\(Num.text($0)) cm" } ?? "—" }

    public static func last(_ key: String, in list: [Measurement]) -> Double? {
        list.filter { $0.values[key] != nil }.max { $0.date < $1.date }?.values[key]
    }
    public static func series(_ key: String, in list: [Measurement]) -> [TrendPoint] {
        list.sorted { $0.date < $1.date }.compactMap { m in
            guard let v = m.values[key], let d = Dates.day(m.date) else { return nil }
            return TrendPoint(date: d, value: v)
        }
    }
    // Zona general de una medida: la cintura va con el abdomen, como la silueta.
    public static func fields(_ zone: GeneralZone) -> [String] { zone.id == "abdomen" ? ["abdomen", "waist"] : zone.measure }

    // Pone encima de lo guardado solo lo que cambió en el formulario (nil borra).
    // Así una medida agregada en otro lado mientras tanto no se pierde.
    public static func merge(_ saved: [String: Double], from before: [String: Double], to after: [String: Double]) -> [String: Double] {
        var out = saved
        for k in Set(before.keys).union(after.keys) where before[k] != after[k] { out[k] = after[k] }
        return out
    }
}

// Lo que se hizo de un ejercicio, sesión por sesión.
public struct ExerciseProgress: Sendable {
    public enum Metric: Sendable { case weight, reps, time, cardio }
    public struct Session: Sendable, Identifiable {
        public let id: String, date: Date, name: String, block: WorkoutBlock
        public let best1RM: Double, volume: Double
    }
    public let metric: Metric
    public let sessions: [Session]         // de la más vieja a la más nueva
    public var volume: Double { sessions.reduce(0) { $0 + $1.volume } }
    public var best1RM: Double { sessions.map(\.best1RM).max() ?? 0 }
    // La serie más pesada (con el mismo peso, la primera que se hizo).
    public var bestSet: SetRecord? {
        sessions.flatMap(\.block.workSets).reduce(nil) { b, s in b == nil || s.w > b!.w ? s : b }
    }
    public var bestReps: Int { sessions.flatMap(\.block.workSets).map(\.reps).max() ?? 0 }
    public var bestSeconds: Int { sessions.flatMap(\.block.workSets).compactMap(\.durationSec).max() ?? 0 }
    public var totalMinutes: Double { sessions.reduce(0) { $0 + ExerciseProgress.minutes($1.block) } }

    public init(_ ex: Exercise, _ workouts: [Workout]) {
        sessions = workouts.compactMap { w -> Session? in
            guard let b = w.ex.first(where: { $0.exerciseId == ex.id || $0.name == ex.name }) else { return nil }
            let work = b.workSets
            return Session(id: w.id, date: w.date, name: w.name, block: b, best1RM: work.map(\.e1rm).max() ?? 0,
                           volume: work.reduce(0) { $0 + $1.w * Double($1.reps) })
        }.sorted { $0.date < $1.date }
        let sets = sessions.flatMap(\.block.workSets)
        // Sin peso anotado, la gráfica de 1RM sería cero: se muestran reps o segundos.
        metric = ex.type == "cardio" ? .cardio : sets.contains { $0.w > 0 } ? .weight : sets.contains { $0.reps > 0 } ? .reps
            : sets.contains { ($0.durationSec ?? 0) > 0 } ? .time : .weight
    }
    static func minutes(_ b: WorkoutBlock) -> Double { Double(b.sets.reduce(0) { $0 + ($1.durationSec ?? 0) }) / 60 }
    // 1RM estimado en la unidad que se ve, reps, segundos o minutos.
    public func points(_ units: Units) -> [TrendPoint] {
        sessions.map { s in
            let v: Double
            switch metric {
            case .weight: v = units.display(s.best1RM)
            case .reps: v = Double(s.block.workSets.map(\.reps).max() ?? 0)
            case .time: v = Double(s.block.workSets.compactMap(\.durationSec).max() ?? 0)
            case .cardio: v = ExerciseProgress.minutes(s.block)
            }
            return TrendPoint(date: s.date, value: v)
        }
    }
    public func setText(_ s: SetRecord, _ units: Units) -> String {
        switch metric {
        case .cardio: return "\(Int((Double(s.durationSec ?? 0) / 60).rounded())) min"
        case .time: return "\(s.durationSec ?? 0) s"
        case .reps: return "\(s.reps)"
        case .weight: return "\(units.text(s.w))×\(s.reps)"
        }
    }
}

// Lo que se hizo de un músculo: ejercicios, series y volumen.
public struct ZoneProgress: Sendable {
    public struct Row: Sendable, Identifiable {
        public let exercise: Exercise, sessions: Int, volume: Double
        public var id: Int { exercise.id }
    }
    public let rows: [Row]
    public let sets30: Int, volume30: Double, best1RM30: Double
    public let volumeByDay: [TrendPoint]   // en kg

    // Zonas que se tocan juntas en la silueta: el hombro de lado comparte dibujo
    // con el de adelante, y el pecho tiene tres partes.
    public static func family(_ zone: String) -> Set<String> {
        if zone.hasPrefix("chest") { return ["chest", "chest_upper", "chest_mid", "chest_lower"] }
        if zone == "front_delts" { return ["front_delts", "side_delts"] }
        return [zone]
    }

    public init(zones: Set<String>, db: Database, now: Date = Date()) {
        let anatomy = Dictionary(grouping: db.anatomy, by: \.exerciseId)
        let from = Dates.calendar.date(byAdding: .day, value: -30, to: now) ?? now
        var rows: [Row] = [], sets = 0, volume = 0.0, best = 0.0, byDay: [Date: Double] = [:]
        for ex in db.exercises {
            let mine: Bool
            if let a = anatomy[ex.id] { mine = a.contains { zones.contains($0.zoneId) } }
            else { mine = Zones.mainZone(forGroup: ex.muscleGroup).map(zones.contains) ?? false }
            guard mine else { continue }
            let p = ExerciseProgress(ex, db.workouts)
            guard !p.sessions.isEmpty else { continue }
            rows.append(Row(exercise: ex, sessions: p.sessions.count, volume: p.volume))
            for s in p.sessions {
                byDay[s.date, default: 0] += s.volume
                guard s.date >= from else { continue }
                sets += s.block.workSets.count; volume += s.volume; best = max(best, s.best1RM)
            }
        }
        self.rows = rows; sets30 = sets; volume30 = volume; best1RM30 = best
        volumeByDay = byDay.map { TrendPoint(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }
    }
}
