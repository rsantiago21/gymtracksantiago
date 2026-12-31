// Mapa de calor: series hechas × reparto de músculos de cada ejercicio.
// Versión Swift de js/features/body/heatmap.js (ahí está explicado el porqué).
import Foundation

public struct Heat: @unchecked Sendable {
    private let anatomy: [Int: [AnatomyRow]]
    private let exercises: [Int: Exercise]
    private let settings: Settings
    private final class Cache { var v: [Int: [String: Double]?] = [:]; let lock = NSLock() }
    private let cache = Cache()

    public init(_ db: Database, settings: Settings) {
        anatomy = Dictionary(grouping: db.anatomy.filter { !$0.zoneId.isEmpty && $0.percent > 0 }, by: \.exerciseId)
        exercises = Dictionary(db.exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        self.settings = settings
    }

    // Pecho alto, medio y bajo según el nombre guardado o el ejercicio.
    private static func chest(_ text: String, _ key: String) -> [String: Double] {
        let t = text.lowercased()
        func has(_ w: String...) -> Bool { w.contains(where: t.contains) }
        if has("superior", "clavicular", "alto") { return ["chest_upper": 1] }
        if has("inferior", "bajo", "abdominal") { return ["chest_lower": 1] }
        if key.contains("incline") { return ["chest_upper": 0.5, "chest_mid": 0.4, "chest_lower": 0.1] }
        if key.contains("decline") || key.contains("dips") { return ["chest_upper": 0.05, "chest_mid": 0.35, "chest_lower": 0.6] }
        return ["chest_upper": 0.2, "chest_mid": 0.6, "chest_lower": 0.2]
    }

    // Reparto de un ejercicio: zona → parte, que suman 1. nil si no se sabe.
    public func shares(_ block: WorkoutBlock) -> [String: Double]? {
        guard let id = block.exerciseId else { return nil }
        return shares(exercises[id] ?? Exercise(id: id, name: block.name, muscleGroup: block.muscleGroup))
    }
    public func shares(_ ex: Exercise) -> [String: Double]? {
        cache.lock.lock(); defer { cache.lock.unlock() }
        if let c = cache.v[ex.id] { return c }
        let guide = settings.guide(for: ex)
        var raw: [String: Double] = [:]
        func add(_ zone: String, _ v: Double, _ text: String) {
            if zone == "chest" { for (z, f) in Heat.chest(text, guide?.key ?? "") { raw[z, default: 0] += v * f } }
            else { raw[zone, default: 0] += v }
        }
        if let rows = anatomy[ex.id] { rows.forEach { add($0.zoneId, $0.percent, $0.muscleText) } }
        else if let ref = guide?.anatomy { ref.forEach { add($0, $1, "") } }
        else { Zones.zones(forGroup: ex.muscleGroup).forEach { add($0, 1, "") } }
        let total = raw.values.reduce(0, +)
        let out: [String: Double]? = total > 0 ? raw.mapValues { $0 / total } : nil
        cache.v[ex.id] = .some(out)
        return out
    }

    // Series que cuentan: las que tienen algo registrado, sin calentamiento.
    static func count(_ b: WorkoutBlock) -> Int {
        let work = b.workSets
        let done = work.filter { $0.reps > 0 || $0.w > 0 || ($0.durationSec ?? 0) > 0 || ($0.distanceKm ?? 0) > 0 }.count
        return done > 0 ? done : work.count
    }
    // Series por zona (repartidas) de unos bloques, hechos o planeados.
    public func sets(blocks: [WorkoutBlock]) -> [String: Double] {
        var out: [String: Double] = [:]
        for b in blocks {
            let n = Double(Heat.count(b))
            guard n > 0, let s = shares(b) else { continue }
            for (z, f) in s { out[z, default: 0] += n * f }
        }
        return out
    }
    public func sets(_ workouts: [Workout], days: Int = 7, now: Date = Date()) -> [String: Double] {
        let r = Dates.lastDays(days, now: now)
        return sets(blocks: workouts.filter { r.contains($0.date) }.flatMap(\.ex))
    }

    // Totales → 0...1, respecto a la zona más trabajada.
    public static func normalize(_ totals: [String: Double]) -> [String: Double] {
        let top = totals.values.max() ?? 0
        return top > 0 ? totals.mapValues { $0 / top } : [:]
    }

    public struct Top: Hashable, Sendable, Identifiable {
        public let zone: String, label: String, detail: String, sets: Double, heat: Double
        public var id: String { zone }
    }
    static func group(_ zone: String) -> (String, String)? {
        if zone.hasPrefix("biceps") { return ("biceps", "Bíceps") }
        if zone.hasPrefix("triceps") { return ("triceps", "Tríceps") }
        return nil
    }
    // Los músculos que más se trabajan. Las cabezas del bíceps y del tríceps van juntas.
    public static func top(_ totals: [String: Double], limit: Int = 6, minShare: Double = 0.2) -> [Top] {
        var sum: [String: Double] = [:], label: [String: String] = [:], first: [String: String] = [:]
        for zone in totals.keys.sorted() {
            let (k, l) = group(zone) ?? (zone, Zones.label(zone))
            sum[k, default: 0] += totals[zone] ?? 0
            label[k] = l
            if first[k] == nil { first[k] = zone }
        }
        let max = sum.values.max() ?? 0
        guard max > 0 else { return [] }
        return sum.filter { $0.value / max >= minShare }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(limit).map {
            Top(zone: first[$0.key]!, label: label[$0.key]!, detail: group(first[$0.key]!) == nil ? Zones.detail(first[$0.key]!) : "", sets: $0.value, heat: $0.value / max)
        }
    }
    // "12,5 series", de media en media serie.
    public static func setsText(_ v: Double, unit: String = "series") -> String {
        let r = Swift.max(0.5, (v * 2).rounded() / 2)
        return "\(Num.text(r)) \(unit == "series" && r == 1 ? "serie" : unit)"
    }
    // Para el mensaje al tocar un músculo: "Dorsales (dorsal ancho): 8 series · 14% del trabajo".
    public static func zoneText(_ totals: [String: Double], _ zone: String, unit: String = "series") -> String {
        let all = totals.values.filter { $0 > 0 }.reduce(0, +)
        func pct(_ v: Double) -> Int { all > 0 ? Int((v / all * 100).rounded()) : 0 }
        if zone == "chest", totals["chest"] == nil {
            let parts = [("chest_upper", "alto"), ("chest_mid", "medio"), ("chest_lower", "bajo")]
            let v = parts.reduce(0) { $0 + (totals[$1.0] ?? 0) }
            guard v > 0 else { return "Pecho: sin series" }
            let each = parts.filter { (totals[$0.0] ?? 0) > 0 }.map { "\($0.1) \(setsText(totals[$0.0]!, unit: unit))" }.joined(separator: ", ")
            return "Pecho: \(setsText(v, unit: unit)) · \(pct(v))% del trabajo (\(each))"
        }
        var v = totals[zone] ?? 0, label = Zones.label(zone), detail = Zones.detail(zone)
        if let (k, l) = group(zone) { label = l; detail = ""; v = totals.filter { group($0.key)?.0 == k }.values.reduce(0, +) }
        guard v > 0 else { return "\(label): sin series" }
        return "\(label)\(detail.isEmpty ? "" : " (\(detail))"): \(setsText(v, unit: unit)) · \(pct(v))% del trabajo"
    }
}
