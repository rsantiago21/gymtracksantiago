// Resumen del peso en Progreso: cambio en 30 días, ritmo y lo que falta para
// cada meta. Versión Swift de renderSummary (js/features/progress/bodyweight.js).
import Foundation

public struct BodySummary: Equatable, Sendable {
    // Una meta con lo de hoy y lo que falta.
    public struct Goal: Equatable, Sendable {
        public var goal: Double?, now: Double?, left: Double?
        public var done = false, down = false
        public var unit: String, missing: String           // qué hacer si no hay dato de hoy
        public var goalText: String { goal.map { "\(Num.text($0)) \(unit)" } ?? "" }
        public var nowText: String { now.map { "\(Num.text($0)) \(unit)" } ?? "" }
        public var leftText: String { left.map { "\(Num.text($0))\u{00a0}\(unit)" } ?? "" }
        // "↓ 5,9 kg": la flecha dice hacia dónde ir.
        public var arrow: String {
            guard goal != nil else { return "" }
            guard now != nil else { return missing }
            return done ? "¡cumplida!" : "\(down ? "↓" : "↑")\u{00a0}\(leftText)"
        }
        // Lo mismo en palabras, para VoiceOver.
        public var spoken: String {
            guard goal != nil else { return "sin meta" }
            guard now != nil else { return missing }
            return done ? "meta cumplida" : "\(down ? "bajar" : "subir") \(leftText)"
        }
    }
    public struct Trend: Equatable, Sendable { public let perWeek: Double, days: Int }   // kg por semana

    public var weight: Double?             // en la unidad que se ve
    public var weightKg: Double?
    public var date: String?
    public var change = ""
    public var pace = "—", paceHint = "Faltan datos (2+ semanas)"
    public var weightGoal: Goal, fatGoal: Goal
    public var fatNote = ""

    public init(weights: [BodyweightLog], measurements: [Measurement], profile: UserProfile, goals: UserGoals, units: Units) {
        let logs = weights.sorted { $0.date < $1.date }
        let last = logs.last
        weight = last.map { units.display($0.weight) }
        weightKg = last?.weight
        date = last?.date

        let fat = BodySummary.bodyFat(weights: logs, measurements: measurements, profile: profile)
        weightGoal = BodySummary.weightGoal(goals.targetWeightKg, last: last?.weight, units: units)
        fatGoal = BodySummary.fatGoal(goals.targetBodyFatPct, now: fat?.main.value)
        if let f = fat {
            fatNote = "\(f.main.method) · \(BodySummary.shortDate(f.main.date))"
            if let o = f.other, abs(o.value - f.main.value) >= 2 {
                fatNote += " (\(o.navy ? "Navy" : "registrado"): \(BodySummary.one(o.value)) %)"
            }
        }
        guard let last else { return }

        // Cambio contra el registro más cercano a hace 30 días
        let t = BodySummary.dayNumber(last.date)
        let ref30 = logs.last { BodySummary.dayNumber($0.date) <= t - 30 }
        change = "Primer registro"
        if let ref = ref30 ?? (logs.count > 1 ? logs.first : nil), ref != last {
            let delta = units.display(last.weight) - units.display(ref.weight)
            change = "\(BodySummary.signed(delta)) \(units.label) " + (ref30 != nil ? "en 30 días" : "desde \(BodySummary.shortDate(ref.date))")
        }

        // Ritmo y cuándo se llega a la meta
        guard let trend = BodySummary.trend(logs) else { return }
        let r = trend.perWeek, weeks = Int((Double(trend.days) / 7).rounded())
        pace = "\(BodySummary.signed(units.display(abs(r)) * (r < 0 ? -1 : 1))) \(units.label)/sem"
        paceHint = "\(abs(r) < 0.05 ? "Estable" : r < 0 ? "Bajando" : "Subiendo") · últimas \(weeks) semanas"
        if let goal = goals.targetWeightKg, goal > 0, abs(r) >= 0.05, abs(goal - last.weight) >= 0.3 {
            let left = goal - last.weight
            if (r < 0) == (left < 0) {
                let w = abs(left / r)
                if w > 104 { paceHint += " · meta en más de 2 años a este ritmo" }
                else if let from = Dates.day(last.date) {
                    let eta = from.addingTimeInterval(w * 7 * 86400)
                    paceHint += " · meta en ~\(max(1, Int(w.rounded()))) sem a este ritmo (\(BodySummary.monthYear(eta)))"
                }
            } else { paceHint += " · a este ritmo te alejás de la meta" }
        }
    }

    // MARK: - Piezas

    private static func round1(_ v: Double) -> Double { (v * 10).rounded() / 10 }
    static func weightGoal(_ target: Double?, last: Double?, units: Units) -> Goal {
        var g = Goal(goal: nil, now: last.map(units.display), left: nil, unit: units.label, missing: "anotá tu peso")
        guard let t = target, t > 0 else { return g }
        g.goal = units.display(t)
        fill(&g, done: last.map { abs(t - $0) < 0.3 } ?? false)
        return g
    }
    // La grasa se cumple al llegar o quedar por debajo.
    static func fatGoal(_ target: Double?, now: Double?) -> Goal {
        var g = Goal(goal: nil, now: now.map(round1), left: nil, unit: "%", missing: "falta medirla")
        guard let t = target, t > 0 else { return g }
        g.goal = t
        fill(&g, done: now.map { $0 <= t } ?? false)
        return g
    }
    private static func fill(_ g: inout Goal, done: Bool) {
        guard let goal = g.goal, let now = g.now else { return }
        let left = round1(abs(goal - now))
        g.left = left; g.done = done || left == 0; g.down = goal < now
    }

    public struct Fat: Equatable, Sendable {
        public let value: Double, date: String, navy: Bool
        public var method: String { navy ? "US Navy (medidas)" : "registrado con el peso" }
    }
    // % de grasa de hoy: lo más nuevo entre lo anotado con el peso y lo que sale de las medidas.
    public static func bodyFat(weights: [BodyweightLog], measurements: [Measurement], profile: UserProfile) -> (main: Fat, other: Fat?)? {
        let m = measurements.filter { ($0.values["waist"] ?? 0) > 0 && ($0.values["neck"] ?? 0) > 0 }.max { $0.date < $1.date }
        let navy = m.flatMap { m in
            BodyMetrics.navyFat(sex: profile.sex, heightCm: profile.heightCm, neck: m.values["neck"], waist: m.values["waist"], hips: m.values["hips"])
                .map { Fat(value: $0, date: m.date, navy: true) }
        }
        let logged = weights.filter { $0.bodyFat != nil }.max { $0.date < $1.date }.map { Fat(value: $0.bodyFat!, date: $0.date, navy: false) }
        guard let main = [logged, navy].compactMap({ $0 }).first else { return nil }
        guard let l = logged, let n = navy else { return (main, nil) }
        return l.date >= n.date ? (l, n) : (n, l)
    }

    // Tendencia de las últimas semanas (mínimos cuadrados), o nil si faltan datos.
    public static func trend(_ logs: [BodyweightLog]) -> Trend? {
        guard logs.count >= 2, let last = logs.last else { return nil }
        let t = dayNumber(last.date)
        for days in [28, 56, 120] {
            let win = logs.filter { dayNumber($0.date) >= t - days }
            guard win.count >= 3, let first = win.first, t - dayNumber(first.date) >= 10 else { continue }
            let xs = win.map { Double(dayNumber($0.date) - dayNumber(first.date)) }, ys = win.map(\.weight), n = Double(win.count)
            let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
            var num = 0.0, den = 0.0
            for (x, y) in zip(xs, ys) { num += (x - mx) * (y - my); den += (x - mx) * (x - mx) }
            return den > 0 ? Trend(perWeek: num / den * 7, days: days) : nil
        }
        return nil
    }

    // Días desde 1970 de una fecha "AAAA-MM-DD", sin depender de la zona horaria.
    public static func dayNumber(_ iso: String) -> Int {
        let p = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return 0 }
        let y = p[1] <= 2 ? p[0] - 1 : p[0], era = y / 400, yoe = y - era * 400
        let doy = (153 * (p[1] + (p[1] > 2 ? -3 : 9)) + 2) / 5 + p[2] - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    // ---------- Textos ----------
    // Siempre con un decimal: "82,0".
    public static func one(_ v: Double) -> String { String(format: "%.1f", BodyMetrics.fixed(v, 1)).replacingOccurrences(of: ".", with: ",") }
    public static func signed(_ v: Double) -> String {
        let r = (v * 10 + 0.5).rounded(.down) / 10
        return r == 0 ? "0,0" : (r > 0 ? "+" : "−") + one(abs(r))
    }
    private static func formatter(_ f: String) -> DateFormatter { let d = DateFormatter(); d.locale = Dates.locale; d.dateFormat = f; return d }
    private static let fDay = formatter("d MMM"), fMonth = formatter("MMM yyyy")
    public static func shortDate(_ d: Date) -> String { fDay.string(from: d).replacingOccurrences(of: ".", with: "") }        // 5 dic
    public static func shortDate(_ iso: String) -> String { Dates.day(iso).map { shortDate($0) } ?? iso }
    public static func longDate(_ iso: String) -> String { Dates.day(iso).map(Dates.long) ?? iso }
    static func monthYear(_ d: Date) -> String { fMonth.string(from: d).replacingOccurrences(of: ".", with: "") }
}
