// Recuperación: después de entrenar un músculo pasa de rojo a verde en 2 a 3
// días. Versión Swift de js/features/body/recovery.js.
import Foundation

public struct Recovery: Hashable, Sendable {
    public var last: Date, readyAt: Date
    public var hours: Double               // lo que tarda en total
    public var left: Double                // horas que faltan
    public var pct: Double                 // 0 recién entrenado, 1 listo
    public var isReady: Bool { left <= 0 }

    public static let bigHours = 72.0, smallHours = 48.0
    static let lookbackDays = 7
    static let minShare = 0.1              // menos de esto es solo ayuda y no cansa el músculo
    static let bigZones: Set<String> = ["chest", "chest_upper", "chest_mid", "chest_lower", "quads", "hamstrings", "glutes", "lats", "lower_back"]
    public static func hours(for zone: String) -> Double { bigZones.contains(zone) ? bigHours : smallHours }

    // Pocas series efectivas: se recupera antes.
    static func volumeFactor(_ sets: Double) -> Double {
        let v = sets + 1e-9
        return v >= 3 ? 1 : v >= 1.5 ? 0.8 : v >= 0.75 ? 0.6 : 0
    }

    // Zona → recuperación. Solo salen las trabajadas en los últimos 7 días.
    public static func compute(_ workouts: [Workout], heat: Heat, now: Date = Date()) -> [String: Recovery] {
        let range = Dates.lastDays(lookbackDays, now: now)
        var out: [String: Recovery] = [:]
        for w in workouts where range.contains(w.date) && w.date <= now {
            var eff: [String: Double] = [:], family: [String: Double] = [:]
            for b in w.ex {
                let sets = Double(b.workSets.count)
                guard sets > 0, let shares = heat.shares(b) else { continue }
                for (zone, f) in shares where f >= minShare {
                    let z = zone.hasPrefix("chest_") ? "chest" : zone
                    eff[z, default: 0] += sets * f
                }
            }
            func fam(_ z: String) -> String { Zones.all[z]?.muscle ?? z }
            for (z, v) in eff { family[fam(z), default: 0] += v }
            for z in eff.keys {
                let factor = volumeFactor(family[fam(z)] ?? 0)
                guard factor > 0 else { continue }
                let h = hours(for: z) * factor
                let ready = w.date.addingTimeInterval(h * 3600)
                if let cur = out[z], ready <= cur.readyAt {
                    if w.date > cur.last { out[z]!.last = w.date }
                } else {
                    out[z] = Recovery(last: w.date, readyAt: ready, hours: h, left: 0, pct: 0)
                }
            }
        }
        for (z, r) in out {
            let left = max(0, r.readyAt.timeIntervalSince(now) / 3600)
            out[z]!.left = left
            out[z]!.pct = max(0, min(1, 1 - left / r.hours))
        }
        return out
    }

    // "Listo", "Listo en 5 h", "Listo en 1,5 días"
    public var text: String {
        if left <= 0 { return "Listo" }
        if left < 1 { return "Listo en menos de 1 h" }
        if left < 24 { return "Listo en \(Int(left.rounded(.up))) h" }
        let days = (left / 24 * 2).rounded(.up) / 2
        return "Listo en \(Num.text(days)) \(days == 1 ? "día" : "días")"
    }
}
