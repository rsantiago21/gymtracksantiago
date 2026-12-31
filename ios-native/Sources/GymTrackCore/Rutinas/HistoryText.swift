// Textos del historial (history.js).
import Foundation

public enum HistoryText {
    // Etiqueta de cada serie: "C", "D", "F" o el número (el calentamiento no cuenta).
    public static func labels(_ sets: [SetRecord]) -> [String] {
        var n = 0
        return sets.map { s in
            if !s.isWarmup { n += 1 }
            return s.kind.short.isEmpty ? String(n) : s.kind.short
        }
    }
    // "60 kg × 8", "12 reps", "45 s", "20 min · 5,2 km"
    public static func set(_ s: SetRecord, type: String, units: Units) -> String {
        if type == "cardio" { return "\(minutes(s.durationSec)) min" + ((s.distanceKm ?? 0) > 0 ? " · \(Num.text(s.distanceKm!, max: 2)) km" : "") }
        if let d = s.durationSec, d > 0 { return "\(d) s" + (s.w > 0 ? " · \(units.full(s.w))" : "") }
        return s.w > 0 || type == "weight" ? "\(units.full(s.w)) × \(s.reps)" : "\(s.reps) reps"
    }
    private static func minutes(_ sec: Int?) -> Int { Int((Double(sec ?? 0) / 60).rounded()) }
    // "5 ejercicios · 15 series · 5 400 kg · 62 min". Sin contar calentamientos.
    public static func summary(_ w: Workout, units: Units) -> String {
        let vol = units.display(w.volume).rounded(), n = w.workSetCount
        let cardio = w.ex.filter { $0.type == "cardio" }.reduce(0) { $0 + $1.sets.reduce(0) { $0 + minutes($1.durationSec) } }
        return ["\(w.ex.count) \(w.ex.count == 1 ? "ejercicio" : "ejercicios")", "\(n) \(n == 1 ? "serie" : "series")", vol > 0 ? "\(Num.grouped(vol)) \(units.label)" : "",
                cardio > 0 ? "\(cardio) min cardio" : "", (w.durationMinutes ?? 0) > 0 ? "\(w.durationMinutes!) min" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    public static func dateTime(_ d: Date, now: Date = Date()) -> String {
        let year = Dates.calendar.component(.year, from: d)
        let day = year == Dates.calendar.component(.year, from: now) ? Dates.weekDayMonth(d) : Dates.long(d)
        return "\(day) · \(Dates.hour(d))"
    }

    // Todas las palabras tienen que estar en el nombre, los ejercicios o las notas.
    public static func search(_ list: [Workout], _ query: String, name: (WorkoutBlock) -> String) -> [Workout] {
        let words = ExerciseGuide.norm(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return list }
        return list.filter { w in
            let t = ExerciseGuide.norm(([w.name, w.notes] + w.ex.flatMap { b in [b.name, name(b), b.muscleGroup] + b.sets.map(\.note) }).joined(separator: " "))
            return words.allSatisfy(t.contains)
        }
    }

    public struct Month: Identifiable, Sendable { public let id: String, title: String, workouts: [Workout] }
    public static func byMonth(_ list: [Workout]) -> [Month] {
        var out: [(String, [Workout])] = []
        for w in list {
            let k = String(Dates.iso(w.date).prefix(7))
            if out.last?.0 == k { out[out.count - 1].1.append(w) } else { out.append((k, [w])) }
        }
        return out.map { k, l in let t = Dates.month(l[0].date); return Month(id: k, title: t.prefix(1).uppercased() + t.dropFirst(), workouts: l) }
    }
    // Cada ejercicio hecho con sus sesiones, de la más nueva a la más vieja.
    public struct Sessions: Identifiable, Sendable {
        public let name: String, exerciseId: Int?, type: String, items: [(workout: Workout, block: WorkoutBlock)]
        public var id: String { name.lowercased() }
    }
    public static func byExercise(_ list: [Workout]) -> [Sessions] {
        var out: [String: [(workout: Workout, block: WorkoutBlock)]] = [:]
        for w in list { for b in w.ex { out[b.name.lowercased(), default: []].append((w, b)) } }
        return out.values.map { Sessions(name: $0[0].block.name, exerciseId: $0[0].block.exerciseId, type: $0[0].block.type, items: $0) }
            .sorted { $0.name.compare($1.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedAscending }
    }
}
