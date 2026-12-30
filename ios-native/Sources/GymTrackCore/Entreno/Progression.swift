// Lo de la vez anterior, cuándo subir el peso y el resumen de la semana.
// Mismas reglas que js/core/progression.js.
import Foundation

public enum Progression {
    public struct Session: Hashable, Sendable { public var date: Date; public var sets: [SetRecord] }
    // El entreno más reciente (por fecha) que tiene ese ejercicio.
    public static func previous(_ name: String, _ workouts: [Workout], before: Date = .distantFuture) -> Session? {
        let k = Records.key(name)
        var best: Session?
        for w in workouts where w.date < before {
            if let b = best, w.date <= b.date { continue }
            guard let block = w.ex.first(where: { Records.key($0.name) == k }), !block.sets.isEmpty else { continue }
            best = Session(date: w.date, sets: block.sets)
        }
        return best
    }
    // Para cada fila (por su tipo), la serie equivalente de la vez anterior:
    // calentamiento con calentamiento, serie de trabajo con serie de trabajo.
    public static func match(_ prev: [SetRecord], kinds: [SetKind]) -> [SetRecord?] {
        let warm = prev.filter(\.isWarmup), work = prev.filter { !$0.isWarmup }
        var wi = 0, ki = 0
        return kinds.map { k in
            if k == .warmup { wi += 1; return warm[safe: wi - 1] }
            ki += 1; return work[safe: ki - 1]
        }
    }

    // Peso en la unidad que se ve, con los decimales que tenga.
    static func unit(_ kg: Double, _ u: Units) -> Double { u.isLb ? Units.round(kg * Units.lbPerKg, 1) : Units.round(kg, 2) }

    // Salto de peso que se usa en este ejercicio, en la unidad que se ve.
    public static func step(_ name: String, _ workouts: [Workout], units: Units) -> Double {
        let k = Records.key(name)
        var seen = Set<Double>()
        for w in workouts { for b in w.ex where Records.key(b.name) == k { for s in b.sets where s.w > 0 { seen.insert(unit(s.w, units)) } } }
        let list = seen.sorted()
        var gap = Double.infinity
        for (a, b) in zip(list, list.dropFirst()) {
            let g = Units.round(b - a, 2)
            if g >= 0.5 && g < gap { gap = g }
        }
        let (lo, hi, def) = units.isLb ? (2.5, 10.0, 5.0) : (1.0, 5.0, 2.5)
        return gap.isFinite ? min(hi, max(lo, gap)) : def
    }

    public struct Bump: Codable, Hashable, Sendable {
        public var fromKg, toKg: Double        // para guardar
        public var from, to: Double            // en la unidad que se ve
        public var reps, sets: Int
        public var step: Double
    }
    // Sugerencia de subir: solo peso × reps, si la vez anterior todas las series
    // de trabajo fueron con el mismo peso y ninguna bajó de las reps de la primera.
    public static func bump(_ prev: [SetRecord], name: String, workouts: [Workout], units: Units, type: String = "weight") -> Bump? {
        guard type.isEmpty || type == "weight" else { return nil }
        let work = prev.filter { $0.kind != .warmup && $0.kind != .drop }
        guard let first = work.first, first.w > 0, first.reps >= 1 else { return nil }
        guard work.allSatisfy({ abs($0.w - first.w) < 0.01 && $0.reps >= first.reps }) else { return nil }
        let step = step(name, workouts, units: units)
        let from = unit(first.w, units), to = Units.round(from + step, 2)
        return Bump(fromKg: first.w, toKg: units.isLb ? Units.round(to / Units.lbPerKg, 2) : to, from: from, to: to, reps: first.reps, sets: work.count, step: step)
    }

    // ---------- Semana: de lunes a ahora, contra la pasada hasta el mismo momento ----------
    public struct Stats: Hashable, Sendable { public var count = 0, sets = 0; public var volume = 0.0 }
    public struct WeekRecord: Hashable, Sendable { public var name: String; public var w: Double; public var reps: Int; public var gain: Double }
    public struct Week: Sendable { public var start: Date; public var current: Stats, previous: Stats; public var records: [WeekRecord] }

    static func stats(_ ws: [Workout]) -> Stats {
        Stats(count: ws.count, sets: ws.reduce(0) { $0 + $1.workSetCount }, volume: ws.reduce(0) { $0 + $1.volume })
    }
    public static func week(_ workouts: [Workout], now: Date = Date()) -> Week {
        let start = Dates.startOfWeek(now), prevStart = Dates.addDays(start, -7), prevNow = now.addingTimeInterval(-7 * 86400)
        let cur = workouts.filter { $0.date >= start && $0.date <= now }
        let prev = workouts.filter { $0.date >= prevStart && $0.date <= prevNow }
        return Week(start: start, current: stats(cur), previous: stats(prev), records: records(cur, workouts))
    }
    // La mejor serie de la semana supera lo mejor de antes de ese entreno (1RM estimado).
    static func records(_ week: [Workout], _ all: [Workout]) -> [WeekRecord] {
        var best: [String: (name: String, s: SetRecord, t: Date)] = [:]
        var order: [String] = []
        for w in week { for b in w.ex { for s in b.workSets where s.w > 0 && s.reps > 0 {
            let k = Records.key(b.name)
            if best[k] == nil { order.append(k) }
            if best[k] == nil || s.e1rm > best[k]!.s.e1rm { best[k] = (b.name, s, w.date) }
        } } }
        var out: [WeekRecord] = []
        for k in order {
            let (name, s, t) = best[k]!
            var before = 0.0
            for w in all where w.date < t { for b in w.ex where Records.key(b.name) == k { for x in b.workSets { before = max(before, x.e1rm) } } }
            if before > 0 && s.e1rm > before + 0.01 { out.append(WeekRecord(name: name, w: s.w, reps: s.reps, gain: s.e1rm / before - 1)) }
        }
        return out.sorted { $0.gain > $1.gain }
    }
}
