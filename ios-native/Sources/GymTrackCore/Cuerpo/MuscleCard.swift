// La ficha de un músculo (series de la semana, último día, ejercicios) y su
// progreso. Versión Swift de detailHtml/perZoneIndex de hero.js y de zone-modal.js.
import Foundation

// En la ficha las partes del pecho y las cabezas del bíceps y del tríceps van juntas.
public extension Zones {
    static func card(_ zone: String) -> String {
        if zone == "chest" || zone.hasPrefix("chest_") { return "chest" }
        if zone.hasPrefix("biceps") { return "biceps" }
        if zone.hasPrefix("triceps") { return "triceps" }
        return zone
    }
    static func cardZones(_ key: String) -> [String] {
        switch key {
        case "chest": return ["chest", "chest_upper", "chest_mid", "chest_lower"]
        case "biceps": return ["biceps_long", "biceps_short"]
        case "triceps": return ["triceps_long", "triceps_lateral"]
        default: return [key]
        }
    }
    static func cardLabel(_ key: String) -> String { ["biceps": "Bíceps", "triceps": "Tríceps"][key] ?? label(key) }
    static func cardDetail(_ key: String) -> String { detail(key) }
    // La otra cabeza del mismo músculo.
    static func sibling(_ zone: String) -> String? {
        ["biceps_long": "biceps_short", "biceps_short": "biceps_long", "triceps_long": "triceps_lateral", "triceps_lateral": "triceps_long",
         "forearm_flexors": "forearm_extensors", "forearm_extensors": "forearm_flexors"][zone]
    }
}

// Por zona: último día y ejercicios de los últimos 90 días.
public struct ZoneIndex: Sendable {
    public static let days = 90
    static let minShare = 0.1
    public struct Ex: Sendable, Identifiable {
        public let id: Int, name: String
        public var last: Date, week: Int, share: Double
    }
    struct Info: Sendable { var last: Date?; var ex: [Int: Ex] = [:] }
    var zones: [String: Info] = [:]

    public init(_ workouts: [Workout], heat: Heat, now: Date = Date()) {
        let range = Dates.lastDays(ZoneIndex.days, now: now), weekFrom = Dates.lastDays(7, now: now).lowerBound
        for w in workouts where range.contains(w.date) {
            for b in w.ex {
                let sets = b.workSets.count
                guard let id = b.exerciseId, sets > 0, let shares = heat.shares(b) else { continue }
                for (zone, f) in shares {
                    var z = zones[zone] ?? Info()
                    if f >= ZoneIndex.minShare, z.last.map({ w.date > $0 }) ?? true { z.last = w.date }
                    var e = z.ex[id] ?? Ex(id: id, name: b.name, last: w.date, week: 0, share: f)
                    e.share = max(e.share, f)
                    e.last = max(e.last, w.date)
                    if w.date >= weekFrom { e.week += sets }
                    z.ex[id] = e
                    zones[zone] = z
                }
            }
        }
    }
    public func last(_ list: [String]) -> Date? { list.compactMap { zones[$0]?.last }.max() }
    // Los que más se usaron esta semana primero.
    public func exercises(_ list: [String], limit: Int = 5) -> [Ex] {
        var out: [Int: Ex] = [:]
        for z in list {
            for (id, e) in zones[z]?.ex ?? [:] {
                guard var cur = out[id] else { out[id] = e; continue }
                cur.share += e.share; cur.last = max(cur.last, e.last); cur.week = max(cur.week, e.week)
                out[id] = cur
            }
        }
        let used = out.values.filter { $0.share >= ZoneIndex.minShare }
        return Array(used.sorted { ($0.week, $0.last, -$0.id) > ($1.week, $1.last, -$1.id) }.prefix(limit))
    }
}

// Lo que muestra la ficha.
public struct MuscleCard: Sendable {
    public let key: String, label: String, detail: String
    public let weekSets: Double, weekPct: Int
    public let strength: StrengthScore.Group?
    public let last: Date?
    public let recovery: Recovery?
    public let parts: [(label: String, sets: Double)]      // solo pecho
    public let exercises: [ZoneIndex.Ex]
    public init(_ zone: String, totals: [String: Double], strength s: StrengthScore, recovery r: [String: Recovery], index: ZoneIndex) {
        key = Zones.card(zone)
        let zones = Zones.cardZones(key)
        label = Zones.cardLabel(key); detail = Zones.cardDetail(key)
        weekSets = zones.reduce(0) { $0 + (totals[$1] ?? 0) }
        let all = totals.values.filter { $0 > 0 }.reduce(0, +)
        weekPct = all > 0 ? Int((weekSets / all * 100).rounded()) : 0
        strength = zones.compactMap(StrengthScore.group(forZone:)).first.flatMap { s.groups[$0] }
        last = index.last(zones)
        recovery = MuscleCard.recovery(r, key: key)
        parts = key == "chest" ? [("Alto", max(0, totals["chest_upper"] ?? 0)), ("Medio", max(0, totals["chest_mid"] ?? 0)), ("Bajo", max(0, totals["chest_lower"] ?? 0))] : []
        exercises = index.exercises(zones)
    }
    // La de su parte menos recuperada.
    public static func recovery(_ r: [String: Recovery], key: String) -> Recovery? {
        Zones.cardZones(key).compactMap { r[$0] }.min { $0.pct < $1.pct }
    }
    // Músculos de la última semana, del menos al más recuperado.
    public static func recoveryList(_ r: [String: Recovery]) -> [(key: String, recovery: Recovery)] {
        let keys = Set(r.keys.map(Zones.card))
        return keys.compactMap { k in recovery(r, key: k).map { (k, $0) } }
            .sorted { ($0.1.pct, $0.1.left, $0.0) < ($1.1.pct, $1.1.left, $1.0) }
    }
    // "0", "1,5", "12"
    public static func setsText(_ v: Double) -> String { v > 0 ? Num.text(max(0.5, (v * 2).rounded() / 2)) : "0" }
}

// ---------- Progreso de una zona (zone-modal.js) ----------
public struct MuscleProgress: Sendable {
    public struct Ex: Sendable, Identifiable {
        public let exercise: Exercise, sessions: Int, volume: Double, last: Date
        public var id: Int { exercise.id }
    }
    public struct Point: Sendable, Hashable, Identifiable {
        public let date: Date, value: Double
        public var id: Date { date }
        public init(date: Date, value: Double) { self.date = date; self.value = value }
    }
    public let exercises: [Ex]             // los que ya hiciste, del más usado al menos
    public let sets: Int, volume: Double, best1RM: Double     // últimos 30 días
    public let points: [Point]             // volumen (kg) por entreno

    // Ejercicios que trabajan esas zonas, sin archivados ni nombres repetidos.
    // Si uno no tiene músculos anotados cuenta su grupo: entero, o (mainOnly) solo su músculo principal.
    public static func catalog(_ zones: [String], _ db: Database, index: ExerciseIndex, mainOnly: Bool = false) -> [Exercise] {
        func norm(_ z: String) -> String { z.hasPrefix("chest_") ? "chest" : z }
        let want = Set(zones.map(norm))
        var rows: [Int: Bool] = [:]
        for a in db.anatomy { rows[a.exerciseId] = (rows[a.exerciseId] ?? false) || want.contains(norm(a.zoneId)) }
        var seen: Set<String> = []
        return db.exercises.filter { ex in
            let byGroup = mainOnly ? Zones.mainZone(forGroup: ex.muscleGroup).map { [$0] } ?? [] : Zones.zones(forGroup: ex.muscleGroup)
            guard rows[ex.id] ?? !want.isDisjoint(with: byGroup) else { return false }
            guard (index.find(ex.name)?.id ?? ex.id) == ex.id, !index.isArchived(ex.id) else { return false }
            return seen.insert(ex.name.lowercased()).inserted
        }
    }

    public init(_ zones: [String], _ db: Database, index: ExerciseIndex, now: Date = Date()) {
        let from = Dates.calendar.date(byAdding: .day, value: -30, to: now) ?? now
        let want = Set(MuscleProgress.catalog(zones, db, index: ExerciseIndex(db.exercises, archived: []), mainOnly: true).map { $0.name.lowercased() })
        struct Acc { var n = 0, volume = 0.0, last = Date.distantPast }
        var acc: [String: Acc] = [:], sets = 0, volume = 0.0, best = 0.0, points: [Point] = []
        for w in db.workouts {
            var total = 0.0, seen: Set<String> = []
            for b in w.ex {
                let name = MuscleProgress.key(b, index)
                guard want.contains(name), seen.insert(name).inserted else { continue }
                let work = b.workSets
                let v = work.reduce(0) { $0 + $1.w * Double($1.reps) }
                var a = acc[name] ?? Acc()
                a.n += 1; a.volume += v; a.last = max(a.last, w.date)
                acc[name] = a
                total += v
                if w.date >= from { sets += work.count; volume += v; best = max(best, work.map(\.e1rm).max() ?? 0) }
            }
            if !seen.isEmpty { points.append(Point(date: w.date, value: total)) }
        }
        exercises = acc.compactMap { name, a in index.find(name).map { Ex(exercise: $0, sessions: a.n, volume: a.volume, last: a.last) } }
            .sorted { ($0.sessions, $0.last, $1.exercise.name) > ($1.sessions, $1.last, $0.exercise.name) }
        self.sets = sets; self.volume = volume; best1RM = best
        self.points = points.sorted { $0.date < $1.date }
    }
    // Nombre del ejercicio en el catálogo: así una copia propia y el original cuentan juntos.
    static func key(_ b: WorkoutBlock, _ index: ExerciseIndex) -> String { (b.exerciseId.flatMap { index.byId[$0]?.name } ?? b.name).lowercased() }

    // ---------- Un ejercicio ----------
    // Qué se muestra: sin peso anotado el 1RM sería cero, así que van reps, segundos o minutos.
    public enum Metric: Sendable { case weight, reps, time, cardio }
    public struct Session: Sendable, Identifiable {
        public let id: String, date: Date, name: String, block: WorkoutBlock, best1RM: Double, volume: Double
        public func value(_ m: Metric) -> Double {
            switch m {
            case .weight: return best1RM
            case .reps: return Double(block.workSets.map(\.reps).max() ?? 0)
            case .time: return Double(block.workSets.compactMap(\.durationSec).max() ?? 0)
            case .cardio: return Double(block.sets.reduce(0) { $0 + ($1.durationSec ?? 0) }) / 60
            }
        }
    }
    // Todas las veces que se hizo, de la más vieja a la más nueva.
    public static func sessions(_ ex: Exercise, _ db: Database, index: ExerciseIndex) -> [Session] {
        let name = ex.name.lowercased()
        return db.workouts.compactMap { w in
            guard let b = w.ex.first(where: { $0.exerciseId == ex.id || key($0, index) == name }) else { return nil }
            return Session(id: w.id, date: w.date, name: w.name, block: b, best1RM: b.workSets.map(\.e1rm).max() ?? 0,
                           volume: b.workSets.reduce(0) { $0 + $1.w * Double($1.reps) })
        }.sorted { $0.date < $1.date }
    }
    public static func metric(_ ex: Exercise, _ sessions: [Session]) -> Metric {
        if ex.type == "cardio" { return .cardio }
        let sets = sessions.flatMap(\.block.workSets)
        if sets.contains(where: { $0.w > 0 }) { return .weight }
        if sets.contains(where: { $0.reps > 0 }) { return .reps }
        return sets.contains { ($0.durationSec ?? 0) > 0 } ? .time : .weight
    }
}

// Ejercicios de un músculo para elegir: los que lo trabajan y los de la otra
// cabeza (muscle-sheet.js). El hombro de lado se toca junto con el de frente.
public struct MuscleExercises: Sendable {
    public let direct: [Exercise], also: [Exercise]
    public init(_ zone: String, _ db: Database, index: ExerciseIndex) {
        let direct = MuscleProgress.catalog(Zones.cardZones(zone), db, index: index)
        let ids = Set(direct.map(\.id))
        let other = zone == "front_delts" ? "side_delts" : Zones.sibling(zone)
        self.direct = direct
        also = other.map { MuscleProgress.catalog([$0], db, index: index).filter { !ids.contains($0.id) } } ?? []
    }
    public var all: [Exercise] { direct + also }
}
