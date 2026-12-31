// Puntaje de fuerza por grupo muscular (0 a 100). Versión Swift de
// js/features/body/strength-score.js (ahí está explicado cómo se calcula).
import Foundation

public struct StrengthScore: Sendable {
    public struct Group: Sendable {
        public let score: Int, label: String, level: Double
        public let bestName: String, bestExerciseId: Int, bestE1rm: Double
    }
    public struct Item: Sendable { public let exerciseId: Int, name: String, key: String, e1rm: Double, level: Double, score: Double? }
    public struct GroupInfo: Sendable, Identifiable { public let id: String, label: String, zones: [String] }

    public let bodyweight: Double?
    public let overall: Int?, overallLabel: String
    public let groups: [String: Group]
    public let exercises: [Item]
    // Sin peso corporal no hay nivel: solo se comparan los grupos entre sí.
    public var relative: Bool { bodyweight == nil }

    public static let days = 90
    // Peso relativo al corporal de un nivel intermedio. lower: tren inferior.
    // bw: parte del peso corporal que movés. assist: el peso anotado es ayuda.
    public struct Standard: Sendable { public let r: Double, lower: Bool, bw: Double, assist: Bool }
    private static func s(_ r: Double, lower: Bool = false, bw: Double = 0, assist: Bool = false) -> Standard { .init(r: r, lower: lower, bw: bw, assist: assist) }
    public static let standards: [String: Standard] = {
        var o: [String: Standard] = [:]
        let upper: [String: Double] = [
            // Pecho
            "bench": 1.0, "bench_incline": 0.85, "bench_incline_smith": 0.85, "bench_decline": 1.05, "bench_machine": 0.95, "bench_close": 0.85,
            "bench_db": 0.37, "bench_incline_db": 0.32, "fly_machine": 0.7, "fly_cable": 0.25, "fly_db": 0.22, "fly_incline": 0.2,
            // Espalda
            "pulldown": 0.85, "pulldown_close": 0.85, "pulldown_straight": 0.4, "pullover": 0.35, "row_bb": 0.9, "row_tbar": 0.9,
            "row_cable": 0.85, "row_machine": 0.85, "row_db": 0.45, "shrug": 1.4, "row_upright": 0.5,
            // Hombros
            "ohp": 0.65, "ohp_machine": 0.6, "ohp_db": 0.27, "arnold": 0.25, "lateral": 0.15, "frontraise": 0.17, "reardelt": 0.15, "facepull": 0.45,
            // Brazos
            "curl": 0.5, "curl_cable": 0.45, "curl_preacher": 0.42, "curl_db": 0.22, "curl_hammer": 0.24, "curl_concentration": 0.2,
            "curl_incline": 0.18, "wristcurl": 0.5, "tri_pushdown": 0.55, "tri_rope": 0.45, "tri_overhead": 0.4, "tri_skull": 0.45, "tri_kickback": 0.12,
            // Abdomen
            "crunch_cable": 0.8, "crunch_machine": 0.8,
        ]
        let lower: [String: Double] = [
            "deadlift": 1.75, "deadlift_sumo": 1.75, "deadlift_romanian": 1.25, "goodmorning": 0.7,
            "squat": 1.4, "squat_front": 1.15, "squat_smith": 1.4, "squat_hack": 1.6, "squat_goblet": 0.5, "squat_bulgarian": 0.35,
            "legpress": 2.6, "lunge": 0.35, "stepup": 0.3, "legext": 1.0, "legcurl": 0.75, "legcurl_seated": 0.8, "calf": 1.5, "calf_seated": 1.0,
            "hipthrust": 1.6, "glutebridge": 1.4, "abductor": 1.1, "adductor": 1.1, "abductor_cable": 1.1, "adductor_cable": 1.1,
        ]
        for (k, r) in upper { o[k] = s(r) }
        for (k, r) in lower { o[k] = s(r, lower: true) }
        o["pushup"] = s(1.15, bw: 0.65); o["dips"] = s(1.45, bw: 1)
        o["pullup"] = s(1.35, bw: 1); o["chinup"] = s(1.4, bw: 1); o["pullup_assist"] = s(1.35, bw: 1, assist: true)
        o["row_inverted"] = s(0.75, bw: 0.5)
        return o
    }()

    public static let groupInfo: [GroupInfo] = [
        .init(id: "chest", label: "Pecho", zones: ["chest", "chest_upper", "chest_mid", "chest_lower"]),
        .init(id: "back", label: "Espalda", zones: ["lats", "lower_back"]),
        .init(id: "traps", label: "Trapecio", zones: ["traps"]),
        .init(id: "shoulders", label: "Hombros", zones: ["front_delts", "side_delts", "rear_delts"]),
        .init(id: "biceps", label: "Bíceps", zones: ["biceps_long", "biceps_short"]),
        .init(id: "triceps", label: "Tríceps", zones: ["triceps_long", "triceps_lateral"]),
        .init(id: "forearms", label: "Antebrazos", zones: ["forearm_flexors", "forearm_extensors"]),
        .init(id: "abs", label: "Abdomen", zones: ["abs", "obliques"]),
        .init(id: "glutes", label: "Glúteos", zones: ["glutes", "hip_flexors"]),
        .init(id: "quads", label: "Cuádriceps", zones: ["quads"]),
        .init(id: "hamstrings", label: "Femorales", zones: ["hamstrings"]),
        .init(id: "calves", label: "Pantorrillas", zones: ["calves", "tibialis"]),
    ]
    private static let zoneGroup: [String: String] = {
        var o: [String: String] = [:]
        for g in groupInfo { for z in g.zones { o[z] = g.id } }
        return o
    }()
    public static func group(forZone zone: String) -> String? { zoneGroup[zone] }

    // Nivel (1 = intermedio) → puntaje 0...100
    private static let curve: [(Double, Double)] = [(0, 0), (0.5, 20), (0.75, 40), (1, 60), (1.5, 80), (2, 100)]
    public static func score(level: Double) -> Double {
        guard level > 0 else { return 0 }
        for i in 1..<curve.count where level <= curve[i].0 {
            let (x0, y0) = curve[i - 1], (x1, y1) = curve[i]
            return y0 + (level - x0) / (x1 - x0) * (y1 - y0)
        }
        return 100
    }
    public static func label(_ score: Int) -> String {
        score >= 100 ? "Élite" : score >= 80 ? "Avanzado" : score >= 60 ? "Intermedio" : score >= 40 ? "Novato" : "Principiante"
    }
    // Máximo estimado (Epley); con muchas reps la fórmula exagera, por eso el tope.
    public static func estimate1RM(_ load: Double, reps: Int, cap: Int = 12) -> Double {
        guard load > 0, reps > 0 else { return 0 }
        return reps == 1 ? load : load * (1 + Double(min(reps, cap)) / 30)
    }
    // El último peso corporal anotado.
    public static func latestBodyweight(_ logs: [BodyweightLog]) -> Double? {
        logs.filter { $0.weight > 0 }.reduce(nil as BodyweightLog?) { a, b in a == nil || b.date >= a!.date ? b : a }?.weight
    }

    public static func compute(_ db: Database, settings: Settings, heat: Heat, now: Date = Date()) -> StrengthScore {
        let bw = latestBodyweight(db.bodyweight), female = db.profile.sex == "f"
        let range = Dates.lastDays(days, now: now)
        let byId = Dictionary(db.exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        // 1. Mejor máximo estimado por ejercicio.
        struct Best { let ex: Exercise, key: String, std: Standard; var e1rm = 0.0 }
        var best: [Int: Best] = [:], unknown: Set<Int> = []
        for w in db.workouts where range.contains(w.date) {
            for b in w.ex {
                guard let id = b.exerciseId, !unknown.contains(id) else { continue }
                if best[id] == nil {
                    let ex = byId[id] ?? Exercise(id: id, name: b.name, muscleGroup: b.muscleGroup, type: b.type)
                    guard let key = settings.guide(for: ex)?.key, let std = standards[key] else { unknown.insert(id); continue }
                    best[id] = Best(ex: ex, key: key, std: std)
                }
                let std = best[id]!.std
                for s in b.workSets {
                    var load = s.w
                    if std.bw > 0 {
                        guard let bw else { continue }
                        load = std.assist ? bw * std.bw - s.w : bw * std.bw + s.w
                    }
                    best[id]!.e1rm = max(best[id]!.e1rm, estimate1RM(load, reps: s.reps, cap: std.bw > 0 ? 30 : 12))
                }
            }
        }

        // 2. Nivel y puntaje por ejercicio. 3. Por grupo, según cuánto lo trabaja.
        struct Acc { var sum = 0.0, weight = 0.0, bestShare = 0.0, best: Item? }
        var items: [Item] = [], acc: [String: Acc] = [:]
        for id in best.keys.sorted() {
            guard let b = best[id], b.e1rm > 0 else { continue }
            let ref = b.std.r * (female ? (b.std.lower ? 0.75 : 0.65) : 1)
            let level = bw.map { b.e1rm / $0 / ref } ?? b.e1rm / ref
            let item = Item(exerciseId: id, name: b.ex.name, key: b.key, e1rm: b.e1rm, level: level, score: bw == nil ? nil : score(level: level))
            items.append(item)
            guard let shares = heat.shares(b.ex) else { continue }
            var byGroup: [String: Double] = [:]
            for (z, f) in shares { if let g = zoneGroup[z] { byGroup[g, default: 0] += f } }
            for (g, f) in byGroup where f >= 0.15 - 1e-9 {
                var a = acc[g] ?? Acc()
                a.sum += level * f; a.weight += f
                if f > a.bestShare + 1e-9 || (abs(f - a.bestShare) <= 1e-9 && item.e1rm > (a.best?.e1rm ?? 0)) { a.bestShare = f; a.best = item }
                acc[g] = a
            }
        }
        let levels = acc.filter { $0.value.weight > 0 }.mapValues { $0.sum / $0.weight }
        let top = levels.values.max() ?? 0
        var groups: [String: Group] = [:]
        for (g, level) in levels {
            guard let b = acc[g]?.best else { continue }
            let sc = bw != nil ? Int(score(level: level).rounded()) : top > 0 ? Int((level / top * 100).rounded()) : 0
            groups[g] = Group(score: sc, label: bw != nil ? label(sc) : "", level: level, bestName: b.name, bestExerciseId: b.exerciseId, bestE1rm: b.e1rm)
        }
        // 4. General: promedio de los grupos con datos.
        let overall = bw == nil || groups.isEmpty ? nil : Int((Double(groups.values.reduce(0) { $0 + $1.score }) / Double(groups.count)).rounded())
        return StrengthScore(bodyweight: bw, overall: overall, overallLabel: overall.map(label) ?? "", groups: groups, exercises: items)
    }

    // Zona → 0...1 para pintar la silueta con el puntaje.
    public var heat: [String: Double] {
        var out: [String: Double] = [:]
        for g in StrengthScore.groupInfo {
            guard let s = groups[g.id] else { continue }
            for z in g.zones { out[z] = max(0.04, min(1, Double(s.score) / 100)) }
        }
        return out
    }
}
