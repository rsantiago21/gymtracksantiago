// Recordatorios para anotar la comida: qué comidas, a qué hora y cuáles avisos
// se le dejan puestos al iPhone. Viven en el teléfono, como la comida.
import Foundation

extension Food {
    public struct Reminder: Hashable, Identifiable, Sendable {
        public var name: String, minutes: Int, on: Bool        // minutos desde las 0:00
        public var id: String { name.lowercased() }
    }
    // Un aviso de un día de la semana. repeats: todas las semanas; si no, una sola vez.
    public struct ReminderNotice: Hashable, Sendable {
        public var slot: Int, weekday: Int                     // 1 = domingo
        public var meal: String, when: DateComponents, repeats: Bool
        // "Anotá tu almuerzo", "Anotá tu media mañana"
        public var title: String { "Anotá tu \(meal.prefix(1).lowercased() + meal.dropFirst())" }
        public var body: String { "¿Qué comiste? Tocá para añadirlo." }
    }

    public struct Reminders: Codable, Hashable, Sendable {
        public static let max = 6                              // 6 × 7 días: iOS guarda 64 avisos por app
        public var on = false
        public var times: [String: Int] = [:]                  // solo las horas que se cambiaron
        public var off: [String] = []
        public init() {}
        public init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            on = (try? c.decode(Bool.self, forKey: .on)) ?? false
            times = (try? c.decode([String: Int].self, forKey: .times)) ?? [:]
            off = (try? c.decode([String].self, forKey: .off)) ?? []
        }

        // Las comidas del plan, si hay; si no, las cuatro de siempre.
        static func names(_ log: Log) -> [String] {
            var out: [String] = []
            func add(_ n: String?) { if let n = Food.standard(n), !out.contains(where: { Food.sameMeal($0, n) }) { out.append(n) } }
            if let p = log.plan {
                if p.kind == .text { p.text?.days.forEach { $0.meals.forEach { add($0.name) } } } else { planMeals[p.meals]?.forEach { add($0.name) } }
            }
            return out.isEmpty ? Food.meals.map(\.name) : Array(out.prefix(Self.max))
        }
        // La hora típica. Una comida con otro nombre va entre la de antes y la que sigue.
        static func usual(_ names: [String]) -> [Int] {
            let known = names.map { n in Food.meals.first { Food.sameMeal($0.name, n) }.map { Int($0.at * 60) } }
            var out: [Int] = []
            for i in names.indices {
                if let k = known[i] { out.append(k); continue }
                let next = known[i...].compactMap { $0 }.first, guess: Int
                switch (out.last, next) {
                case let (a?, b?) where b > a: guess = (a + b) / 2
                case let (a?, _): guess = min(a + 120, 22 * 60)
                case let (nil, b?): guess = Swift.max(5 * 60, b - 120)
                default: guess = 8 * 60
                }
                out.append(guess / 15 * 15)
            }
            return out
        }
        public func list(_ log: Log) -> [Reminder] {
            let names = Self.names(log)
            return zip(names, Self.usual(names)).map { n, usual in
                let k = n.lowercased(), t = times[k] ?? usual
                return Reminder(name: n, minutes: (0..<1440).contains(t) ? t : usual, on: !off.contains(k))
            }
        }
        public mutating func set(_ r: Reminder, minutes: Int) { times[r.id] = Swift.min(1439, Swift.max(0, minutes)) }
        public mutating func set(_ r: Reminder, on: Bool) { off.removeAll { $0 == r.id }; if !on { off.append(r.id) } }

        // Uno por comida y por día de la semana, que se repite solo aunque no se abra la app.
        // Si la comida de hoy ya se anotó y su hora no llegó, el de hoy pasa a la otra semana.
        public func notices(_ log: Log, now: Date = Date()) -> [ReminderNotice] {
            guard on else { return [] }
            let cal = Dates.calendar, today = cal.component(.weekday, from: now)
            let clock = cal.dateComponents([.hour, .minute], from: now), minute = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
            let done = Self.done(log, now)
            return list(log).enumerated().filter(\.element.on).flatMap { slot, r in
                (1...7).map { w in
                    var c = DateComponents(hour: r.minutes / 60, minute: r.minutes % 60)
                    let skip = w == today && r.minutes >= minute && done.contains(r.id)
                    if skip {
                        let d = cal.dateComponents([.year, .month, .day], from: Dates.addDays(now, 7))
                        c.year = d.year; c.month = d.month; c.day = d.day
                    } else { c.weekday = w }
                    return ReminderNotice(slot: slot, weekday: w, meal: r.name, when: c, repeats: !skip)
                }
            }
        }
        // Las comidas de hoy ya anotadas, en minúscula.
        static func done(_ log: Log, _ now: Date = Date()) -> Set<String> {
            let day = Dates.iso(now)
            return Set(log.entries.filter { $0.date == day }.map { $0.mealName.lowercased() })
        }
        // Los avisos que ya salieron y sobran: los de otros días y los de comidas anotadas.
        public func stale(_ log: Log, now: Date = Date()) -> [(slot: Int, weekday: Int)] {
            let today = Dates.calendar.component(.weekday, from: now), done = Self.done(log, now), l = list(log)
            return (0..<Self.max).flatMap { s in (1...7).filter { w in
                w != today || !on || s >= l.count || !l[s].on || done.contains(l[s].id)
            }.map { (s, $0) } }
        }
    }
}
