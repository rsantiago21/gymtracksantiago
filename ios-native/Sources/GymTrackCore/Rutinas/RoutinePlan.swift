// Plan por ciclos de una rutina (opcional). Versión Swift de routine-plan.js.
// Vive en settings.routinePlans[id de rutina], con la misma forma que la web:
//   { enabled, startDate, cycleDays, phases: [{ sets, reps, pct, more, add, newMax }], refs: { nombre: kg },
//     only, others, min, raised, asked, once, name, next }      (qué es cada uno: routine-plan.js)
//
//   if let plan = RoutinePlan.active(for: rutina, settings: store.settings),
//      let t = plan.targets(for: ejercicio, units: store.units) { t.sets ... t.info }
import Foundation

public struct RoutinePlan: Hashable, Sendable {
    // Una semana (o ciclo). Si la rutina va varios días, el primero va acá y los demás en more.
    public struct Phase: Hashable, Sendable {
        public var sets: Int                // 0 = ese día no toca
        public var reps: String             // "12" o "10/8/6"
        public var pct: String              // "82,5" o "70/75/80"
        public var add: Double              // kg fijos de más
        public var more: [Phase]
        public var newMax: Bool             // al llegar se pide el máximo nuevo
        public init(sets: Int, reps: String, pct: String, add: Double = 0, more: [Phase] = [], newMax: Bool = false) {
            self.sets = sets; self.reps = reps; self.pct = pct; self.add = add; self.more = more; self.newMax = newMax
        }
        init(json j: JSON) {
            func text(_ v: JSON) -> String { v.string ?? v.number.map(RoutinePlan.text) ?? "" }
            let n = j["sets"].int
            sets = n == 0 ? 0 : max(1, min(99, n ?? 1)); reps = text(j["reps"]); pct = text(j["pct"])
            add = j["add"].number ?? 0; newMax = j["newMax"].bool ?? false
            more = (j["more"].array ?? []).map(Phase.init(json:))
        }
        var json: JSON {
            var o: JSON = ["sets": .number(Double(sets)), "reps": .string(reps), "pct": .string(pct)]
            if add != 0 { o["add"] = .number(add) }
            if newMax { o["newMax"] = true }
            if !more.isEmpty { o["more"] = .array(more.map(\.json)) }
            return o
        }
        public var isRest: Bool { sets == 0 }
        // "4×10 al 70%"
        public func summary(_ units: Units) -> String {
            if isRest { return "hoy no toca" }
            let r = RoutinePlan.list(reps).map(RoutinePlan.text).joined(separator: "/"), nums = RoutinePlan.list(pct)
            let p = nums.map(RoutinePlan.text).joined(separator: "/")
            let kg = add == 0 ? "" : " + \(units.full(add))"
            // Series distintas entre sí: basta con hasta dónde llega.
            if nums.count > 3, let top = nums.max() { return "\(sets) series, hasta \(RoutinePlan.text(top))%\(kg)" }
            return "\(sets)×\(r.isEmpty ? "?" : r)\(p.isEmpty ? "" : " al \(p)%")\(kg)"
        }
    }
    public var enabled: Bool
    public var startDate: String            // "AAAA-MM-DD"
    public var cycleDays: Int
    public var phases: [Phase]
    public var refs: [String: Double]       // nombre en minúsculas → kg (el 100 %)
    public var only: [String]?              // los que siguen los ciclos, en minúsculas; nil = todos
    public var others: [Int]?               // series que suman o restan los demás en cada ciclo
    public var cardio: [String: [Double]] = [:]   // cardio: minutos por ciclo; sigue de una vuelta a la otra
    public var raised: Int?                 // última vuelta en la que ya se preguntó al terminar
    public var asked: String?               // última semana en la que ya se pidió el máximo, "vuelta.semana"
    public var once = false                 // no se repite
    public var name = ""                    // nombre del ciclo listo
    public var next: [[String]] = []        // ciclos listos que siguen; varios juntos = elegir uno
    public var days: [String] = []          // los días de la rutina (no se guarda acá)

    public static let defaultPhases = [Phase(sets: 3, reps: "12", pct: "65"), Phase(sets: 4, reps: "10", pct: "70"),
                                       Phase(sets: 4, reps: "8", pct: "75"), Phase(sets: 5, reps: "5", pct: "82,5")]
    public init(enabled: Bool = false, startDate: String = Dates.iso(), cycleDays: Int = 15, phases: [Phase] = RoutinePlan.defaultPhases, refs: [String: Double] = [:]) {
        self.enabled = enabled; self.startDate = startDate; self.cycleDays = cycleDays; self.phases = phases; self.refs = refs
    }

    // MARK: - Leer y guardar

    public init?(json j: JSON) {
        guard j.object != nil else { return nil }
        let start = j["startDate"].string ?? ""
        enabled = j["enabled"].bool ?? false
        startDate = Dates.day(start) == nil ? Dates.iso() : String(start.prefix(10))
        cycleDays = max(1, Int((j["cycleDays"].number.flatMap { $0 == 0 || !$0.isFinite ? nil : min($0, 3650) } ?? 15).rounded()))
        phases = (j["phases"].array ?? []).map(Phase.init(json:))
        refs = (j["refs"].object ?? [:]).compactMapValues { $0 == "" ? nil : $0.number }
        only = j["only"].array?.compactMap(\.string)
        others = j["others"].array?.map { $0.int ?? 0 }
        if others?.isEmpty == true { others = nil }
        cardio = (j["min"].object ?? [:]).compactMapValues { $0.array?.map { $0.number ?? 0 } }
        raised = j["raised"].int; asked = j["asked"].string
        once = j["once"].bool ?? false; name = j["name"].string ?? ""
        next = (j["next"].array ?? []).map { n in n.array?.compactMap(\.string) ?? [n.string].compactMap { $0 } }.filter { !$0.isEmpty }
    }
    public var json: JSON {
        var o: JSON = ["enabled": .bool(enabled), "startDate": .string(startDate), "cycleDays": .number(Double(cycleDays)),
                       "phases": .array(phases.map(\.json)), "refs": .object(refs.mapValues(JSON.number))]
        if let only { o["only"] = .array(only.map(JSON.string)) }
        if let others { o["others"] = .array(others.map { JSON.number(Double($0)) }) }
        if !cardio.isEmpty { o["min"] = .object(cardio.mapValues { .array($0.map(JSON.number)) }) }
        if let raised { o["raised"] = .number(Double(raised)) }
        if let asked { o["asked"] = .string(asked) }
        if once { o["once"] = true }
        if !name.isEmpty { o["name"] = .string(name) }
        if !next.isEmpty { o["next"] = .array(next.map { $0.count == 1 ? .string($0[0]) : .array($0.map(JSON.string)) }) }
        return o
    }
    // El plan guardado de una rutina, aunque esté apagado.
    public static func saved(for routineId: Int?, settings: Settings) -> RoutinePlan? {
        guard let id = routineId else { return nil }
        return RoutinePlan(json: settings["routinePlans"][String(id)])
    }
    // El plan que manda hoy: encendido y con ciclos. nil = rutina normal.
    public static func active(for routine: Routine?, settings: Settings) -> RoutinePlan? {
        guard let routine, var p = saved(for: routine.id, settings: settings), p.enabled, !p.phases.isEmpty else { return nil }
        p.days = routine.days
        return p
    }

    // MARK: - En qué ciclo va

    public struct Current: Hashable, Sendable {
        public let index: Int               // 0 = primer ciclo
        public let phase: Phase
        public let round: Int               // cuántas veces se le dio la vuelta al plan
        public let notStarted: Bool
        public let nextChange: Date         // si no empezó, el día que empieza
        public let total: Int
        public let done: Bool               // terminó y no se repite
    }
    var length: Int { max(1, cycleDays) }
    public var word: String { cycleDays == 7 ? "Semana" : "Ciclo" }
    // "Semana 2/6", para la tarjeta de la rutina
    public func short(_ when: Date = Date()) -> String {
        let c = current(when)
        return c.done ? "Terminado" : "\(word) \(c.index + 1)/\(c.total)"
    }
    // Al terminar el último ciclo vuelve al primero.
    public func current(_ when: Date = Date()) -> Current {
        let phases = phases.isEmpty ? RoutinePlan.defaultPhases : phases
        let len = length
        let start = Dates.startOfDay(Dates.day(startDate) ?? when)
        let days = Dates.calendar.dateComponents([.day], from: start, to: Dates.startOfDay(when)).day ?? 0
        if days < 0 { return Current(index: 0, phase: phases[0], round: 1, notStarted: true, nextChange: start, total: phases.count, done: false) }
        let n = days / len
        let round = n / phases.count + 1
        return Current(index: n % phases.count, phase: phases[n % phases.count], round: round, notStarted: false,
                       nextChange: Dates.addDays(start, (n + 1) * len), total: phases.count, done: once && round > 1)
    }
    // Lo que toca ese día: el primer día de la rutina va en el ciclo y los siguientes
    // en more. Sin días elegidos, se reparten a lo largo del ciclo.
    public func session(_ when: Date = Date()) -> Phase {
        let c = current(when), all = [c.phase] + c.phase.more
        if all.count < 2 || c.notStarted { return c.phase }
        let today = Dates.startOfDay(when), from = Dates.addDays(c.nextChange, -length)
        if days.isEmpty {
            let d = Dates.calendar.dateComponents([.day], from: from, to: today).day ?? 0
            return all[max(0, min(all.count - 1, d * all.count / length))]
        }
        var n = 0, d = from
        while d < today { if days.contains(Dates.dayKey(d)) { n += 1 }; d = Dates.addDays(d, 1) }
        if !days.contains(Dates.dayKey(today)) { n = max(0, n - 1) }
        return all[n % all.count]
    }
    // "Semana 2 de 6 · 5×5 al 65% · cambia el 25 ene"
    public func label(_ when: Date = Date(), units: Units = Units("kg")) -> String {
        let c = current(when)
        if c.done { return "Terminaste \(name.isEmpty ? "el ciclo" : name)" }
        if c.notStarted { return "\(word) 1 de \(c.total) · empieza el \(RoutinePlan.day(c.nextChange))" }
        let what = only?.isEmpty == true ? "" : " · \(session(when).summary(units))"
        return "\(word) \(c.index + 1) de \(c.total)\(what) · cambia el \(RoutinePlan.day(c.nextChange))"
    }
    // "Después: 5×5 que sube, Smolov Junior o Smolov". "" si no hay nada elegido.
    public var nextText: String {
        let names = next.map { $0.compactMap { ReadyCycle.find($0)?.name }.joined(separator: " o ") }.filter { !$0.isEmpty }
        return names.isEmpty ? "" : "Después: " + names.joined(separator: ", ")
    }

    // ¿Este ejercicio sigue los ciclos?
    public func follows(_ name: String) -> Bool { only?.contains(RoutinePlan.key(name)) ?? true }
    // Series que suman o restan hoy los que no los siguen.
    public func othersDelta(_ when: Date = Date()) -> Int {
        guard let others, !others.isEmpty else { return 0 }
        let c = current(when)
        return c.done ? 0 : others[c.index % others.count]
    }
    // Minutos que tocan hoy en un ejercicio de cardio, o nil.
    public func minutes(for name: String, on when: Date = Date()) -> Double? {
        guard let list = cardio[RoutinePlan.key(name)], !list.isEmpty else { return nil }
        let c = current(when), m = list[((c.round - 1) * c.total + c.index) % list.count]
        return m > 0 ? m : nil
    }

    // MARK: - Lo que toca

    public struct Target: Hashable, Sendable {
        public let w: Double?               // kg
        public let reps: Int?
        public let pct: Double?
        public init(w: Double?, reps: Int?, pct: Double?) { self.w = w; self.reps = reps; self.pct = pct }
    }
    public struct Targets: Hashable, Sendable { public let sets: [Target]; public let info: String }   // sin series = hoy no toca
    // nil si el ejercicio no lleva plan (por tiempo, cardio o fuera del ciclo) o si el ciclo terminó.
    public func targets(for ex: Exercise, units: Units, on when: Date = Date()) -> Targets? {
        guard ex.type != "time", ex.type != "cardio", follows(ex.name), !current(when).done else { return nil }
        let weight = ex.type == "weight", phase = session(when)
        if phase.isRest { return Targets(sets: [], info: label(when, units: units)) }
        let reps = RoutinePlan.list(phase.reps), pcts = RoutinePlan.list(phase.pct)
        func pick(_ l: [Double], _ i: Int) -> Double? { l.isEmpty ? nil : l[min(i, l.count - 1)] }
        let ref = refs[RoutinePlan.key(ex.name)].flatMap { $0 == 0 ? nil : $0 }
        let sets = (0..<max(1, phase.sets)).map { i -> Target in
            let pct = pick(pcts, i)
            var w: Double?
            if weight, let ref, let pct { w = RoutinePlan.roundToPlates(ref * pct / 100 + phase.add, units) }
            return Target(w: w, reps: pick(reps, i).map { Int($0.rounded()) }, pct: weight ? pct : nil)
        }
        return Targets(sets: sets, info: label(when, units: units) + (weight && ref == nil ? " · sin peso de referencia" : ""))
    }

    // Máximo de 1 repetición estimado con lo último que hiciste (Epley, reps hasta 12).
    public static func estimateMax(for ex: Exercise, workouts: [Workout]) -> Double? {
        let k = key(ex.name)
        for w in workouts {
            guard let b = w.ex.first(where: { key($0.name) == k }) else { continue }
            let best = b.workSets.map { $0.w * (1 + Double(min($0.reps, 12)) / 30) }.max() ?? 0
            if best > 0 { return best }
        }
        return nil
    }
    // Al disco más cercano en la unidad que se usa.
    public static func roundToPlates(_ kg: Double, _ units: Units) -> Double {
        let step = units.isLb ? 5.0 : 2.5
        return units.toKg((units.display(kg) / step).rounded() * step)
    }

    // MARK: - Ayudas

    public static func key(_ name: String) -> String { name.lowercased() }
    // "10/8/6" → [10, 8, 6]. Se acepta coma decimal.
    public static func list(_ s: String) -> [Double] { s.split(separator: "/").compactMap { number(String($0)) }.filter { $0 > 0 } }
    // parseNum de la web: ignora letras y se queda con el número del principio.
    static func number(_ s: String) -> Double? {
        var t = s
        if let c = t.firstIndex(of: ",") { t.replaceSubrange(c...c, with: ".") }
        var out = "", dot = false
        for c in t where (c.isASCII && c.isNumber) || c == "." || c == "-" {
            if c == "-" { if out.isEmpty { out = "-"; continue }; break }
            if c == "." { if dot { break }; dot = true }
            out.append(c)
        }
        return Double(out.hasSuffix(".") ? String(out.dropLast()) : out)
    }
    static func text(_ v: Double) -> String { (v == v.rounded() && abs(v) < 1e9 ? String(Int(v)) : "\(v)").replacingOccurrences(of: ".", with: ",") }
    private static let shortDay: DateFormatter = { let f = DateFormatter(); f.locale = Dates.locale; f.dateFormat = "d MMM"; return f }()
    static func day(_ d: Date) -> String { shortDay.string(from: d).replacingOccurrences(of: ".", with: "") }
}
