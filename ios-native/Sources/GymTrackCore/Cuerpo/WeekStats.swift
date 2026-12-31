// Resúmenes de Inicio: la semana, la racha, el radar por grupo y los números
// de los últimos días. Versión Swift de weekSummary (progression.js),
// dashboard.js y el resumen de la semana de recap.js.
import Foundation

// Lunes → ahora, contra la semana pasada hasta el mismo momento.
public struct WeekSummary: Sendable {
    public struct Totals: Hashable, Sendable { public var count = 0, sets = 0, volume = 0.0 }
    public struct Record: Hashable, Sendable { public let name: String, w: Double, reps: Int, gain: Double }
    public let start: Date
    public let current: Totals, previous: Totals
    public let records: [Record]           // de mayor a menor mejora

    public init(_ workouts: [Workout], now: Date = Date()) {
        start = Dates.startOfWeek(now)
        let prevStart = Dates.addDays(start, -7), prevNow = now.addingTimeInterval(-7 * 86400), from = start
        let cur = workouts.filter { $0.date >= from && $0.date <= now }
        current = WeekSummary.totals(cur)
        previous = WeekSummary.totals(workouts.filter { $0.date >= prevStart && $0.date <= prevNow })
        records = WeekSummary.records(cur, all: workouts)
    }
    static func totals(_ list: [Workout]) -> Totals {
        list.reduce(into: Totals()) { $0.count += 1; $0.sets += $1.workSetCount; $0.volume += $1.volume }
    }
    static func key(_ name: String) -> String { name.trimmingCharacters(in: .whitespaces).lowercased() }
    // La mejor serie de la semana supera lo mejor de antes de ese entreno. Un ejercicio nuevo no cuenta.
    static func records(_ week: [Workout], all: [Workout]) -> [Record] {
        struct Best { var name: String, s: SetRecord, date: Date }
        var best: [String: Best] = [:], order: [String] = []
        for w in week {
            for b in w.ex {
                let k = key(b.name)
                for s in b.workSets where s.w > 0 && s.reps > 0 {
                    if best[k] == nil { order.append(k) }
                    if best[k].map({ s.e1rm > $0.s.e1rm }) ?? true { best[k] = Best(name: b.name, s: s, date: w.date) }
                }
            }
        }
        var before: [String: Double] = [:]
        for w in all {
            for b in w.ex {
                let k = key(b.name)
                guard let cur = best[k], w.date < cur.date else { continue }
                before[k] = max(before[k] ?? 0, b.workSets.map(\.e1rm).max() ?? 0)
            }
        }
        let out: [(Int, Record)] = order.enumerated().compactMap { i, k in
            guard let b = best[k], let old = before[k], old > 0, b.s.e1rm > old + 0.01 else { return nil }
            return (i, Record(name: b.name, w: b.s.w, reps: b.s.reps, gain: b.s.e1rm / old - 1))
        }
        return out.sorted { ($0.1.gain, -$0.0) > ($1.1.gain, -$1.0) }.map(\.1)
    }

    // Semanas seguidas con al menos un entreno. Si esta todavía no tiene, se cuenta desde la pasada.
    public static func streak(_ workouts: [Workout], now: Date = Date()) -> Int {
        guard !workouts.isEmpty else { return 0 }
        let weeks = Set(workouts.map { Dates.startOfWeek($0.date) })
        var cursor = Dates.startOfWeek(now)
        if !workouts.contains(where: { $0.date >= cursor }) { cursor = Dates.addDays(cursor, -7) }
        var n = 0
        while weeks.contains(cursor) { n += 1; cursor = Dates.addDays(cursor, -7) }
        return n
    }
    // Entrenos de esta semana (desde el lunes), para la meta semanal.
    public static func sessions(_ workouts: [Workout], now: Date = Date()) -> Int {
        let from = Dates.startOfWeek(now)
        return workouts.filter { $0.date >= from }.count
    }
}

// Los 6 grupos del radar y los números de los últimos n días contra los n anteriores.
public struct RangeStats: Sendable {
    public static let order = ["back", "chest", "legs", "core", "arms", "shoulders"]
    public static let labels = ["chest": "Pecho", "back": "Espalda", "legs": "Piernas", "core": "Core", "arms": "Brazos", "shoulders": "Hombros"]
    public struct Totals: Hashable, Sendable { public var count = 0, volume = 0.0, sets = 0, records = 0 }

    public let days: Int
    public let current: Totals, previous: Totals
    public let groups: [String: Int], previousGroups: [String: Int]     // series por grupo
    public let goals: [String: Double]     // series por grupo que pide la meta en estos días

    public init(_ db: Database, settings: Settings, index: ExerciseIndex, days: Int, now: Date = Date()) {
        self.days = days
        let range = Dates.lastDays(days, now: now)
        let before = Dates.addDays(range.lowerBound, -days)..<range.lowerBound
        let cur = db.workouts.filter { range.contains($0.date) }, prev = db.workouts.filter { before.contains($0.date) }
        current = RangeStats.totals(cur, all: db.workouts); previous = RangeStats.totals(prev, all: db.workouts)
        groups = RangeStats.sets(cur, index); previousGroups = RangeStats.sets(prev, index)
        let g = settings.trainingGoals
        goals = Dictionary(uniqueKeysWithValues: RangeStats.order.map { k in
            let v = g[k] ?? 0
            return (k, (v == 0 ? 10 : v) * Double(days) / 7)
        })
    }
    // 0...1 respecto a la meta, en el orden de `order`.
    public var radar: [Double] { RangeStats.order.map { value(groups, $0) } }
    public var previousRadar: [Double] { RangeStats.order.map { value(previousGroups, $0) } }
    private func value(_ s: [String: Int], _ g: String) -> Double { max(0, min(1, Double(s[g] ?? 0) / (goals[g] ?? 1))) }

    public static func radarGroup(_ ex: Exercise) -> String? {
        if let r = ex.radarGroup, !r.isEmpty { return r }
        switch ex.muscleGroup.lowercased() {
        case "pecho": return "chest"
        case "espalda": return "back"
        case "hombros": return "shoulders"
        case "bíceps", "biceps", "tríceps", "triceps": return "arms"
        case "piernas", "glúteos", "gluteos": return "legs"
        case "core": return "core"
        default: return nil
        }
    }
    static func sets(_ workouts: [Workout], _ index: ExerciseIndex) -> [String: Int] {
        var out: [String: Int] = [:]
        for w in workouts {
            for b in w.ex {
                let ex = b.exerciseId.flatMap { index.byId[$0] } ?? index.find(b.name)
                    ?? Exercise(id: -1, name: b.name, muscleGroup: b.muscleGroup, radarGroup: b.radarGroup)
                if let g = radarGroup(ex) { out[g, default: 0] += b.workSets.count }
            }
        }
        return out
    }
    // Récord: el mejor máximo estimado de estos días supera al de todos los demás.
    static func totals(_ list: [Workout], all: [Workout]) -> Totals {
        var t = Totals(), best: [String: Double] = [:], other: [String: Double] = [:]
        let ids = Set(list.map(\.id))
        for w in list {
            t.count += 1; t.sets += w.workSetCount; t.volume += w.volume
            for b in w.ex { for s in b.workSets { best[b.name] = max(best[b.name] ?? 0, s.e1rm) } }
        }
        for w in all where !ids.contains(w.id) {
            for b in w.ex where best[b.name] != nil { for s in b.workSets { other[b.name] = max(other[b.name] ?? 0, s.e1rm) } }
        }
        t.records = best.filter { $0.value > other[$0.key] ?? 0 }.count
        return t
    }
}

// Resumen de la semana: qué músculos trabajaste y cuáles te saltaste.
public struct WeekRecap: Sendable {
    public enum Status: Int, Sendable, CaseIterable {
        case under, ok, over
        public var label: String { self == .under ? "Poco" : self == .ok ? "Bien" : "Mucho" }
    }
    public static let low = 10.0, high = 20.0      // series efectivas por semana
    public static func status(_ sets: Double) -> Status? { sets > 0 ? (sets < low ? .under : sets > high ? .over : .ok) : nil }

    public static let groups = ["Pecho", "Espalda", "Hombros", "Bíceps", "Tríceps", "Piernas", "Glúteos", "Core"]
    public let workouts: Int, sets: Int
    public let blocks: [WorkoutBlock]
    public let totals: [String: Double]    // series por zona, el pecho junto
    public let skipped: [String]

    public init(_ all: [Workout], heat: Heat, now: Date = Date()) {
        let from = Dates.startOfWeek(now)
        let list = all.filter { $0.date >= from }
        workouts = list.count
        blocks = list.flatMap(\.ex)
        sets = blocks.reduce(0) { $0 + $1.workSets.count }
        let t = WeekRecap.joinChest(heat.sets(blocks: blocks))
        totals = t
        skipped = WeekRecap.groups.filter { g in !Zones.zones(forGroup: g).contains { (t[$0] ?? 0) >= 1 } }
    }
    public static func joinChest(_ t: [String: Double]) -> [String: Double] {
        var out: [String: Double] = [:]
        for (z, v) in t { out[z.hasPrefix("chest_") ? "chest" : z, default: 0] += v }
        return out
    }
}
