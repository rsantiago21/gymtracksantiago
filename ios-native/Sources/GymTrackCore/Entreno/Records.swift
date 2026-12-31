// Récords por ejercicio. Mismas reglas que js/core/records.js:
//  - Solo cuentan series de trabajo (sin calentamiento) con reps.
//  - Una serie es récord si ninguna anterior la iguala o supera a la vez en
//    peso y en reps. Más peso que nunca = récord de peso; si no, de reps.
//  - La primera vez de un ejercicio no cuenta como récord.
import Foundation

public enum Records {
    public static func key(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    public static func e1rm(_ w: Double, _ reps: Int) -> Double { w * (1 + Double(reps) / 30) }

    public struct Mark: Codable, Hashable, Sendable {
        public var w: Double, reps: Int
        public init(w: Double, reps: Int) { self.w = w; self.reps = reps }
    }
    // Series de trabajo de un ejercicio en todos los entrenos guardados.
    public static func workSets(_ workouts: [Workout], name: String) -> [Mark] {
        let k = key(name)
        return workouts.flatMap { w in
            w.ex.filter { key($0.name) == k }.flatMap { b in b.workSets.filter { $0.reps > 0 }.map { Mark(w: $0.w, reps: $0.reps) } }
        }
    }

    public enum Kind: String, Codable, Sendable { case weight, reps }
    public struct Hit: Hashable, Sendable { public var kind: Kind; public var prevW: Double; public var prevReps: Int }
    // ¿Esta serie es récord frente a las anteriores? Con la marca que supera.
    public static func classify(w: Double, reps: Int, previous: [Mark]) -> Hit? {
        guard reps > 0, !previous.isEmpty else { return nil }
        if previous.contains(where: { $0.w >= w - 0.001 && $0.reps >= reps }) { return nil }
        let maxW = previous.map(\.w).max()!
        if w > maxW + 0.001 {
            return Hit(kind: .weight, prevW: maxW, prevReps: previous.filter { abs($0.w - maxW) < 0.001 }.map(\.reps).max()!)
        }
        let top = previous.filter { $0.w >= w - 0.001 }.sorted { $0.reps != $1.reps ? $0.reps > $1.reps : $0.w < $1.w }.first ?? Mark(w: w, reps: 0)
        return Hit(kind: .reps, prevW: top.w, prevReps: top.reps)
    }

    public struct Best: Hashable, Sendable {
        public var w: Double, reps: Int, date: Date
        public var e1rm: Double { Records.e1rm(w, reps) }
    }
    public struct ExerciseRecord: Hashable, Sendable, Identifiable {
        public var name: String, key: String
        public var heaviest: Best, mostReps: Best, best1rm: Best?
        public var lastRecord: Date
        public var sets: Int
        public var id: String { key }
    }
    // Uno por ejercicio con series de trabajo, del récord más nuevo al más viejo.
    public static func all(_ workouts: [Workout]) -> [ExerciseRecord] {
        var map: [String: ExerciseRecord] = [:]
        for wk in workouts.sorted(by: { $0.date < $1.date }) {
            for b in wk.ex {
                let k = key(b.name)
                guard !k.isEmpty else { continue }
                for s in b.workSets where s.reps > 0 {
                    let cur = Best(w: s.w, reps: s.reps, date: wk.date)
                    guard var r = map[k] else {
                        map[k] = ExerciseRecord(name: b.name, key: k, heaviest: cur, mostReps: cur, best1rm: s.w > 0 ? cur : nil, lastRecord: wk.date, sets: 1)
                        continue
                    }
                    r.name = b.name; r.sets += 1
                    if s.w > r.heaviest.w + 0.001 || (abs(s.w - r.heaviest.w) < 0.001 && s.reps > r.heaviest.reps) { r.heaviest = cur; r.lastRecord = max(r.lastRecord, wk.date) }
                    if s.reps > r.mostReps.reps || (s.reps == r.mostReps.reps && s.w > r.mostReps.w + 0.001) { r.mostReps = cur; r.lastRecord = max(r.lastRecord, wk.date) }
                    if s.w > 0, cur.e1rm > (r.best1rm?.e1rm ?? 0) + 0.01 { r.best1rm = cur; r.lastRecord = max(r.lastRecord, wk.date) }
                    map[k] = r
                }
            }
        }
        return map.values.sorted { $0.lastRecord != $1.lastRecord ? $0.lastRecord > $1.lastRecord : $0.name.localizedCompare($1.name) == .orderedAscending }
    }
}
