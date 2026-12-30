// Qué hay que cambiar en Salud para que tenga lo mismo que GymTrack. La cuenta
// se hace contra lo que ya se mandó (guardado en el teléfono), así nunca se
// anota dos veces y se puede reintentar.
import Foundation

extension Food {
    public enum Nutrient: String, Codable, CaseIterable, Sendable { case protein, kcal, carbs, fat }

    // Un dato de Salud: un nutriente de un alimento.
    public struct HealthPoint: Codable, Hashable, Sendable {
        public var entry: String, nutrient: Nutrient, value: Double
        public var date: Double                // segundos desde 1970
        public var name: String
        public var key: String { entry + "|" + nutrient.rawValue }
        public var syncId: String { "gymtrack.comida.\(entry).\(nutrient.rawValue)" }
        public var when: Date { Date(timeIntervalSince1970: date) }
    }
    public struct HealthLedger: Codable, Hashable, Sendable {
        public var since: String?              // desde qué día se anota
        public var sent: [String: HealthPoint] = [:]
        public init(since: String? = nil) { self.since = since }
    }

    // Hora del alimento: cuándo se anotó, o la hora típica de esa comida si se
    // anotó otro día.
    static func healthDate(_ e: Entry) -> Date {
        if let ms = e.createdAt, Dates.iso(date(ms)) == e.date { return date(ms) }
        let hours = meals.first { $0.name == e.mealName }?.at ?? 12
        return Dates.day(e.date).map { Dates.startOfDay($0).addingTimeInterval(hours * 3600) } ?? Date()
    }
    static func healthPoints(_ e: Entry) -> [HealthPoint] {
        let w = e.what, t = healthDate(e).timeIntervalSince1970
        return [(Nutrient.protein, w.protein), (.kcal, w.kcal), (.carbs, w.carbs ?? 0), (.fat, w.fat ?? 0)].compactMap { n, v in
            v > 0 ? HealthPoint(entry: e.id, nutrient: n, value: v, date: t, name: w.name) : nil
        }
    }

    // Cambios pendientes. Solo cuenta lo comido o anotado desde ledger.since y
    // los nutrientes con permiso.
    public static func healthPlan(_ log: Log, _ ledger: HealthLedger, allowed: Set<Nutrient>) -> (delete: [HealthPoint], save: [HealthPoint]) {
        guard let since = ledger.since else { return ([], []) }
        let start = Dates.day(since).map { Dates.startOfDay($0).timeIntervalSince1970 * 1000 } ?? .infinity
        let known = Set(ledger.sent.values.map(\.entry))
        var want: [String: HealthPoint] = [:]
        for e in log.entries where e.date >= since || (e.createdAt ?? 0) >= start || known.contains(e.id) {
            for p in healthPoints(e) where allowed.contains(p.nutrient) { want[p.key] = p }
        }
        let old = ledger.sent.values.filter { allowed.contains($0.nutrient) && want[$0.key] != $0 }.sorted { $0.key < $1.key }
        let new = want.values.filter { ledger.sent[$0.key] != $0 }.sorted { $0.key < $1.key }
        return (old, new)
    }
}
