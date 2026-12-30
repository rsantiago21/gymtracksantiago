// Fotos y medidas por fecha, y la comparación de dos fechas
// (js/features/progress/photos.js). Las fotos viven solo en el teléfono.
import Foundation

public enum PhotoLog {
    public static let poses: [(id: String, label: String)] = [("frente", "Frente"), ("lado", "Lado"), ("espalda", "Espalda")]
    // up: hacia dónde es "mejor" el cambio, solo para el color de la diferencia.
    public static let fields: [(key: String, label: String, up: Bool)] = [
        ("biceps_r", "Brazo der.", true), ("biceps_l", "Brazo izq.", true), ("chest", "Pecho", true), ("waist", "Cintura", false),
    ]
    public static let remindDays = 28

    public struct Entry: Hashable, Sendable, Identifiable {
        public let date: String
        public var poses: Set<String>
        public var values: [String: Double]
        public init(date: String, poses: Set<String> = [], values: [String: Double] = [:]) { self.date = date; self.poses = poses; self.values = values }
        public var id: String { date }
        public var cover: String? { PhotoLog.poses.first { poses.contains($0.id) }?.id }
        public var hasMeasures: Bool { PhotoLog.fields.contains { values[$0.key] != nil } }
    }

    // Nombre del archivo de una foto: "2026-12-30-frente.jpg".
    public static func fileName(_ date: String, _ pose: String) -> String { "\(date)-\(pose).jpg" }
    public static func parse(_ file: String) -> (date: String, pose: String)? {
        guard file.hasSuffix(".jpg") else { return nil }
        let name = file.dropLast(4), date = String(name.prefix(10)), pose = String(name.dropFirst(11))
        guard date.count == 10, Dates.day(date) != nil, poses.contains(where: { $0.id == pose }) else { return nil }
        return (date, pose)
    }

    // Una entrada por fecha con fotos o con alguna de estas medidas, la más nueva primero.
    public static func entries(files: [String], measurements: [Measurement]) -> [Entry] {
        var map: [String: Entry] = [:]
        for f in files { if let (d, p) = parse(f) { map[d, default: Entry(date: d)].poses.insert(p) } }
        for m in measurements {
            let d = String(m.date.prefix(10))
            if map[d] != nil || fields.contains(where: { m.values[$0.key] != nil }) { map[d, default: Entry(date: d)].values = m.values }
        }
        return map.values.sorted { $0.date > $1.date }
    }

    public static func days(_ a: String, _ b: String) -> Int { BodySummary.dayNumber(b) - BodySummary.dayNumber(a) }

    public static func subtitle(_ last: Entry?, today: String = Dates.iso()) -> (text: String, due: Bool) {
        guard let last else { return ("Brazo, pecho y cintura, una vez al mes", false) }
        let d = days(last.date, today)
        if d >= remindDays { return ("Último registro hace \(d) días: ya toca el de este mes", true) }
        return (d <= 0 ? "Último registro: hoy" : "Último registro hace \(d) día\(d == 1 ? "" : "s")", false)
    }

    // Peso (kg) del mismo día, o el más cercano dentro de 3 días.
    public static func weight(near date: String, _ logs: [BodyweightLog]) -> Double? {
        var best: Double?, gap = 4
        for b in logs { let d = abs(days(b.date, date)); if d < gap { best = b.weight; gap = d } }
        return best
    }

    public struct Row: Hashable, Sendable, Identifiable {
        public let label: String, before: String, after: String, change: String
        public let good: Bool?             // nil: sin color
        public var id: String { label }
    }
    public static func compare(_ a: Entry, _ b: Entry, weights: [BodyweightLog], units: Units) -> [Row] {
        func row(_ label: String, _ x: Double?, _ y: Double?, _ unit: String, up: Bool?) -> Row? {
            guard x != nil || y != nil else { return nil }
            var change = "—", good: Bool?
            if let x, let y {
                let d = BodyMetrics.fixed(y - x, 1)
                change = "\(d > 0 ? "+" : "")\(Num.text(d)) \(unit)"
                if d != 0, let up { good = (d > 0) == up }
            }
            return Row(label: label, before: x.map { Num.text($0) } ?? "—", after: y.map { Num.text($0) } ?? "—", change: change, good: good)
        }
        var out = fields.compactMap { row($0.label, a.values[$0.key], b.values[$0.key], "cm", up: $0.up) }
        if let r = row("Peso", weight(near: a.date, weights).map(units.display), weight(near: b.date, weights).map(units.display), units.label, up: nil) { out.append(r) }
        return out
    }
}
