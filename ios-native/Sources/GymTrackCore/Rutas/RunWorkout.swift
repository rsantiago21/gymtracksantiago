// Carreras preparadas: series (rápido y descanso), calentar, enfriar, o una sola
// meta. Es la versión Swift de js/features/rutas/run.js: mismos nombres y claves.
//
// Las que crea él viven en los ajustes de la cuenta (settings.runWorkouts):
//   {"id":"8x400","name":"8 × 400 m","warm":{"s":600},"reps":8,"work":{"m":400},"rest":{"s":90},"cool":{"s":300}}
// Una meta es {"s": segundos}, {"m": metros} o {} (hasta tocar Siguiente). Para
// apuntar a una carrera desde otro lado (un plan semanal) basta su id: RunWorkouts.find.
import Foundation

public struct RunGoal: Codable, Hashable, Sendable {
    public var s: Double?, m: Double?
    public init(s: Double? = nil, m: Double? = nil) { self.s = s; self.m = s == nil ? m : nil }
    public static func time(_ s: Double) -> RunGoal { RunGoal(s: s) }
    public static func distance(_ m: Double) -> RunGoal { RunGoal(m: m) }
    public static let open = RunGoal()
    public var isOpen: Bool { s == nil && m == nil }

    // Lo que se puede leer de un archivo o de la cuenta, dentro de lo razonable.
    var tidy: RunGoal {
        if let s, s.isFinite, s > 0 { return RunGoal(s: min(36_000, max(5, s.rounded()))) }
        if let m, m.isFinite, m > 0 { return RunGoal(m: min(200_000, max(50, m.rounded()))) }
        return .open
    }
    // "400 m", "1,5 km", "1:30 min", "10 min"
    public var text: String {
        if let s { return RunText.time(s) }
        if let m { return RunText.meters(m) }
        return "sin límite"
    }
    public var spoken: String {
        if let s { return RunText.spokenTime(s) }
        if let m { return RunText.spokenMeters(m) }
        return ""
    }
}

public enum RunKind: String, Codable, Sendable {
    case warm, work, rest, cool      // pasos de una carrera preparada
    case lap, km                     // vuelta a la pista, kilómetro
    case extra                       // lo corrido después del último paso
    public var label: String {
        switch self {
        case .warm: return "Calentar"
        case .work: return "Rápido"
        case .rest: return "Descanso"
        case .cool: return "Enfriar"
        case .lap: return "Vuelta"
        case .km: return "Km"
        case .extra: return "Extra"
        }
    }
}

public struct RunStep: Codable, Hashable, Sendable {
    public var kind: RunKind, rep: Int, reps: Int, goal: RunGoal
    // "Rápido 3 de 8", "Descanso"
    public var title: String {
        switch kind {
        case .work: return reps > 1 ? "Rápido \(rep) de \(reps)" : "Correr"
        default: return kind.label
        }
    }
    public var spoken: String {
        let what = kind == .work ? (reps > 1 ? (rep == reps ? "Última. Rápido" : "Rápido") : "A correr") : kind == .rest ? "Descanso" : kind == .warm ? "Calentar" : "Enfriar"
        return goal.isOpen ? what : "\(what). \(goal.spoken)"
    }
}

public struct RunWorkout: Codable, Hashable, Identifiable, Sendable {
    public var id: String, name: String
    public var warm: RunGoal?, reps: Int, work: RunGoal, rest: RunGoal?, cool: RunGoal?

    public init(id: String = "c-" + UUID().uuidString.lowercased(), name: String, warm: RunGoal? = nil, reps: Int = 1, work: RunGoal, rest: RunGoal? = nil, cool: RunGoal? = nil) {
        self.id = id; self.name = name; self.warm = warm; self.reps = reps; self.work = work; self.rest = rest; self.cool = cool
    }
    public static let maxReps = 50, nameMax = 60

    // Lo guardado puede venir de otra versión: lo que falte o no sirva se acomoda.
    public init?(json j: JSON) {
        guard let id = j["id"].string, RouteCloud.isSafe(id) else { return nil }
        func goal(_ k: String) -> RunGoal? { j[k].object == nil ? nil : RunGoal(s: j[k]["s"].number, m: j[k]["m"].number).tidy }
        guard let work = goal("work"), !work.isOpen else { return nil }
        self.init(id: id, name: String((j["name"].string ?? "").trimmed.prefix(Self.nameMax)), warm: goal("warm"), reps: min(Self.maxReps, max(1, j["reps"].int ?? 1)),
                  work: work, rest: goal("rest"), cool: goal("cool"))
        if name.isEmpty { name = autoName }
    }
    public var json: JSON {
        func g(_ v: RunGoal?) -> JSON { v.map { ["s": JSON($0.s), "m": JSON($0.m)] as JSON }.map { j in .object((j.object ?? [:]).filter { $0.value != .null }) } ?? .null }
        var o: [String: JSON] = ["id": .string(id), "name": .string(name), "reps": .number(Double(reps)), "work": g(work)]
        for (k, v) in [("warm", g(warm)), ("rest", g(rest)), ("cool", g(cool))] where v != .null { o[k] = v }
        return .object(o)
    }

    // Después de la última rápida no hay descanso: se pasa a enfriar.
    public var steps: [RunStep] {
        var out: [RunStep] = []
        if let warm { out.append(RunStep(kind: .warm, rep: 0, reps: reps, goal: warm)) }
        for i in 1...max(1, reps) {
            out.append(RunStep(kind: .work, rep: i, reps: reps, goal: work))
            if let rest, i < reps { out.append(RunStep(kind: .rest, rep: i, reps: reps, goal: rest)) }
        }
        if let cool { out.append(RunStep(kind: .cool, rep: 0, reps: reps, goal: cool)) }
        return out
    }
    public var isIntervals: Bool { reps > 1 }
    public var autoName: String { reps > 1 ? "\(reps) × \(work.text)" : work.text }
    // "Calentar 10 min · 8 × 400 m · descanso 1:30 min · enfriar 5 min"
    public var detail: String {
        var p: [String] = []
        if let warm { p.append(warm.isOpen ? "Calentar" : "Calentar \(warm.text)") }
        p.append(autoName)
        if let rest, reps > 1 { p.append(rest.isOpen ? "descanso libre" : "descanso \(rest.text)") }
        if let cool { p.append(cool.isOpen ? "enfriar" : "enfriar \(cool.text)") }
        return p.joined(separator: " · ")
    }
}

public enum RunWorkouts {
    // Listas para usar. Los id no cambian: un plan puede apuntar a ellos.
    public static let ready: [RunWorkout] = [
        RunWorkout(id: "suave-30", name: "Suave 30 min", work: .time(1800)),
        RunWorkout(id: "5k", name: "5 km", work: .distance(5000)),
        RunWorkout(id: "10x1min", name: "10 × 1 min", warm: .time(600), reps: 10, work: .time(60), rest: .time(60), cool: .time(300)),
        RunWorkout(id: "8x400", name: "8 × 400 m", warm: .time(600), reps: 8, work: .distance(400), rest: .time(90), cool: .time(300)),
        RunWorkout(id: "5x1000", name: "5 × 1 km", warm: .time(600), reps: 5, work: .distance(1000), rest: .time(120), cool: .time(300)),
        RunWorkout(id: "ritmo-20", name: "Ritmo 20 min", warm: .time(600), work: .time(1200), cool: .time(300)),
    ]
    public static func own(_ settings: JSON) -> [RunWorkout] {
        var seen = Set(ready.map(\.id))
        return (settings["runWorkouts"].array ?? []).compactMap { RunWorkout(json: $0) }.filter { seen.insert($0.id).inserted }
    }
    public static func find(_ id: String, _ settings: JSON) -> RunWorkout? { ready.first { $0.id == id } ?? own(settings).first { $0.id == id } }
    // Guarda una (nueva o cambiada) sin tocar las que esta versión no entienda.
    public static func save(_ w: RunWorkout, _ settings: inout JSON) {
        var list = settings["runWorkouts"].array ?? []
        if let i = list.firstIndex(where: { $0["id"].string == w.id }) { list[i] = w.json } else { list.append(w.json) }
        settings["runWorkouts"] = .array(list)
    }
    public static func delete(_ id: String, _ settings: inout JSON) {
        settings["runWorkouts"] = .array((settings["runWorkouts"].array ?? []).filter { $0["id"].string != id })
    }
}

// ---------- Lo que queda guardado con la ruta ----------
public struct RunLap: Codable, Hashable, Sendable {
    public var kind: RunKind, n: Int                  // número de rápida, vuelta o kilómetro
    public var s: Double, m: Double
    public init(kind: RunKind, n: Int, s: Double, m: Double) { self.kind = kind; self.n = n; self.s = s; self.m = m }
    public var title: String {
        if kind == .lap || kind == .km, n == 0 { return "Final" }           // el pedazo que quedó al terminar
        if kind == .work, n == 0 { return "Correr" }                        // una sola meta: no es una serie
        return n > 0 ? "\(kind.label) \(n)" : kind.label
    }
}
public struct RunRecord: Codable, Hashable, Sendable {
    public var workout: String?, name: String?        // la carrera preparada, si hubo
    public var lapM: Double?                          // corrida en pista: metros de cada vuelta
    public var laps: [RunLap]
    public init(workout: String? = nil, name: String? = nil, lapM: Double? = nil, laps: [RunLap] = []) { self.workout = workout; self.name = name; self.lapM = lapM; self.laps = laps }
    public var distance: Double { laps.reduce(0) { $0 + $1.m } }
    // Los descansos parado no cuentan para el ritmo.
    public var movingTime: Double { laps.reduce(0) { $0 + ($1.kind == .rest && $1.m < $1.s * 0.5 ? 0 : $1.s) } }
    // Promedio de las rápidas (nil si no hubo varias).
    public var fast: (s: Double, m: Double, count: Int)? {
        let f = laps.filter { $0.kind == .work }
        return f.count > 1 ? (f.reduce(0) { $0 + $1.s } / Double(f.count), f.reduce(0) { $0 + $1.m } / Double(f.count), f.count) : nil
    }

    // Va en el GPX de la cuenta como un texto corto.
    public var text: String {
        let r = RunRecord(workout: workout, name: name, lapM: lapM, laps: laps.map { RunLap(kind: $0.kind, n: $0.n, s: ($0.s * 10).rounded() / 10, m: ($0.m * 10).rounded() / 10) })
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(r)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
    public init?(text: String) {
        guard text.utf8.count < 200_000, let r = try? JSONDecoder().decode(RunRecord.self, from: Data(text.utf8)),
              r.laps.allSatisfy({ $0.s.isFinite && $0.m.isFinite && $0.s >= 0 && $0.m >= 0 }) else { return nil }
        self = r
    }
}

public enum RunText {
    static func num(_ v: Double, _ d: Int) -> String {
        var t = String(format: "%.\(d)f", v)
        if d > 0 { while t.hasSuffix("0") { t.removeLast() }; if t.hasSuffix(".") { t.removeLast() } }
        return t.replacingOccurrences(of: ".", with: ",")
    }
    public static func meters(_ m: Double) -> String { m < 1000 ? "\(Int(m.rounded())) m" : "\(num(m / 1000, 2)) km" }
    public static func time(_ s: Double) -> String {
        let t = Int(s.rounded())
        if t < 60 { return "\(t) s" }
        return t % 60 == 0 ? "\(t / 60) min" : "\(RouteFormat.duration(s)) min"
    }
    public static func spokenMeters(_ m: Double) -> String {
        if m < 1000 { return "\(Int(m.rounded())) metros" }
        return m == 1000 ? "un kilómetro" : "\(num(m / 1000, 2)) kilómetros"
    }
    public static func spokenTime(_ s: Double) -> String {
        let t = max(0, Int(s.rounded())), h = t / 3600, m = t % 3600 / 60, sec = t % 60
        var p: [String] = []
        if h > 0 { p.append(h == 1 ? "una hora" : "\(h) horas") }
        if m > 0 { p.append(m == 1 ? "un minuto" : "\(m) minutos") }
        if sec > 0 { p.append(sec == 1 ? "un segundo" : "\(sec) segundos") }
        return p.isEmpty ? "cero segundos" : p.joined(separator: " ")
    }
}
