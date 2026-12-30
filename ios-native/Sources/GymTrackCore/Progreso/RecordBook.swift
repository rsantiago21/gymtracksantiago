// "Mis récords": la mejor marca de cada ejercicio (js/core/records.js).
// Solo series de trabajo con reps. 1RM estimado: peso × (1 + reps / 30).
import Foundation

public struct RecordBook: Sendable {
    public struct Mark: Hashable, Sendable { public let w: Double, reps: Int, date: Date; public var e1rm: Double { w * (1 + Double(reps) / 30) } }
    public struct Entry: Sendable, Identifiable {
        public let key: String
        public var name: String, exerciseId: Int?
        public var heaviest: Mark, mostReps: Mark, best1rm: Mark?
        public var lastDate: Date
        public var sets = 0
        public var id: String { key }
    }
    public let entries: [Entry]

    public init(_ workouts: [Workout]) {
        var map: [String: Entry] = [:]
        // Del más viejo al más nuevo; con la misma hora, en el orden en que venían.
        for (_, w) in workouts.enumerated().sorted(by: { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }) {
            for b in w.ex {
                let key = b.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !key.isEmpty else { continue }
                for s in b.sets where !s.isWarmup && s.reps > 0 {
                    let m = Mark(w: s.w, reps: s.reps, date: w.date)
                    var e = map[key] ?? Entry(key: key, name: b.name, exerciseId: nil, heaviest: m, mostReps: m, best1rm: s.w > 0 ? m : nil, lastDate: w.date)
                    e.name = b.name; e.exerciseId = b.exerciseId ?? e.exerciseId; e.sets += 1
                    if m.w > e.heaviest.w + 0.001 || (abs(m.w - e.heaviest.w) < 0.001 && m.reps > e.heaviest.reps) { e.heaviest = m; e.lastDate = m.date }
                    if m.reps > e.mostReps.reps || (m.reps == e.mostReps.reps && m.w > e.mostReps.w + 0.001) { e.mostReps = m; e.lastDate = m.date }
                    if m.w > 0, m.e1rm > (e.best1rm?.e1rm ?? -1) + 0.01 { e.best1rm = m; e.lastDate = m.date }
                    map[key] = e
                }
            }
        }
        entries = map.values.sorted { a, b in
            a.lastDate != b.lastDate ? a.lastDate > b.lastDate : a.name.compare(b.name, options: [.caseInsensitive, .diacriticInsensitive], locale: Dates.locale) == .orderedAscending
        }
    }

    public func search(_ text: String, name: (Entry) -> String = { $0.name }) -> [Entry] {
        let q = searchKey(text)
        return q.isEmpty ? entries : entries.filter { searchKey($0.name).contains(q) || searchKey(name($0)).contains(q) }
    }
}
