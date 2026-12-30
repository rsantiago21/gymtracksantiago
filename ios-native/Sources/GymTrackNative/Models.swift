// Datos de GymTrack, tal como están en Supabase (mismas tablas que la web).
import Foundation

struct Exercise: Codable, Identifiable, Hashable {
    let id: Int
    let userId: String?
    var name: String
    var muscleGroup: String?
    var type: String?
}

struct Routine: Codable, Identifiable, Hashable {
    let id: Int
    var name: String
    var scheduledDay: String?
    var createdAt: String?
}

struct RoutineExercise: Codable, Hashable {
    let routineId: Int
    let exerciseId: Int
    let position: Int
}

struct WorkoutRow: Codable, Identifiable, Hashable {
    let id: Int
    var name: String
    var performedAt: String
    var durationMinutes: Int?
    var workoutType: String?
    var notes: String?
}

struct WorkoutSetRow: Codable, Identifiable, Hashable {
    let id: Int
    let workoutId: Int?
    let exerciseId: Int?
    var setNumber: Int
    var weightKg: Double?
    var reps: Int?
    var durationSec: Int?
    var distanceKm: Double?
    var note: String?
}

// Tipo de serie. Viaja como etiqueta al inicio de la nota, igual que en la
// web (js/core/set-kind.js): "[calentamiento]", "[drop]", "[fallo]".
enum SetKind: String, Codable, CaseIterable {
    case normal, warmup, drop, failure

    var short: String {
        switch self {
        case .normal: return ""
        case .warmup: return "C"
        case .drop: return "D"
        case .failure: return "F"
        }
    }

    var label: String {
        switch self {
        case .normal: return "Normal"
        case .warmup: return "Calentamiento"
        case .drop: return "Drop set"
        case .failure: return "Al fallo"
        }
    }

    private var tag: String? {
        switch self {
        case .normal: return nil
        case .warmup: return "calentamiento"
        case .drop: return "drop"
        case .failure: return "fallo"
        }
    }

    var next: SetKind {
        let all = SetKind.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    static func decode(_ raw: String?) -> (kind: SetKind, note: String) {
        let text = raw ?? ""
        let trimmed = text.drop(while: { $0 == " " })
        guard trimmed.hasPrefix("["), let close = trimmed.firstIndex(of: "]") else { return (.normal, text) }
        let tag = trimmed[trimmed.index(after: trimmed.startIndex)..<close].lowercased()
        let kind = SetKind.allCases.first { $0.tag == tag }
        guard let kind else { return (.normal, text) }
        let rest = trimmed[trimmed.index(after: close)...].trimmingCharacters(in: .whitespaces)
        return (kind, rest)
    }

    static func encode(_ kind: SetKind, note: String?) -> String? {
        let text = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let out: String
        if let tag = kind.tag { out = "[\(tag)]" + (text.isEmpty ? "" : " " + text) } else { out = text }
        return out.isEmpty ? nil : out
    }
}

// Un entreno ya guardado, armado para mostrar (ejercicios con sus series).
struct WorkoutDetail: Identifiable, Hashable {
    struct Block: Identifiable, Hashable {
        var id: String { "\(exerciseId ?? -1)-\(name)" }
        let exerciseId: Int?
        let name: String
        var sets: [DoneSet]
    }
    struct DoneSet: Hashable {
        let weight: Double
        let reps: Int
        let kind: SetKind
        let note: String
    }
    let id: Int
    let name: String
    let date: Date
    let durationMinutes: Int?
    var blocks: [Block]

    var workSetCount: Int { blocks.reduce(0) { $0 + $1.sets.filter { $0.kind != .warmup }.count } }
    var volume: Double {
        blocks.reduce(0) { acc, b in acc + b.sets.filter { $0.kind != .warmup }.reduce(0) { $0 + $1.weight * Double($1.reps) } }
    }
}

// Fechas de Supabase ("2026-12-29T15:00:00.123456+00:00") y de la web ("...Z").
enum GTDate {
    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let withMillis: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func parse(_ s: String) -> Date? {
        var text = s.replacingOccurrences(of: " ", with: "T")
        var fraction = 0.0
        // Quitar la fracción de segundo (puede tener 1 a 6 cifras) y sumarla aparte.
        if let dot = text.firstIndex(of: ".") {
            var end = text.index(after: dot)
            while end < text.endIndex, text[end].isNumber { end = text.index(after: end) }
            fraction = Double("0" + text[dot..<end]) ?? 0
            text.removeSubrange(dot..<end)
        }
        if !text.hasSuffix("Z") && !text.contains("+") && text.filter({ $0 == "-" }).count < 3 { text += "Z" }
        guard let d = plain.date(from: text) else { return nil }
        return d.addingTimeInterval(fraction)
    }

    // Igual que toISOString() de JavaScript.
    static func iso(_ d: Date) -> String { withMillis.string(from: d) }
}

// Números como los escribe la gente: "62,5" o "62.5".
func parseNumber(_ s: String) -> Double? {
    let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
    return t.isEmpty ? nil : Double(t)
}

func formatKg(_ v: Double) -> String {
    if v == v.rounded() { return String(Int(v)) }
    return String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
}
