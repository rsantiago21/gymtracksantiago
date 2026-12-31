// Lo que la app les deja a los widgets de la pantalla de inicio. Van las rutinas
// de cada día y lo ya entrenado, no "lo de hoy": así el widget pasa solo al día
// que sigue aunque no se abra la app.
import Foundation

public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public struct Plan: Codable, Hashable, Sendable {
        public var name: String
        public var exercises: [String]
        public init(name: String, exercises: [String]) { self.name = name; self.exercises = exercises }
    }
    public struct Done: Codable, Hashable, Sendable {
        public var day: String               // "AAAA-MM-DD" del teléfono
        public var name: String
        public var sets: Int
        public var minutes: Int?
        public init(day: String, name: String, sets: Int, minutes: Int?) { self.day = day; self.name = name; self.sets = sets; self.minutes = minutes }
    }
    public var signedIn = false
    public var theme = "black", accent = "#0ee8e1"
    public var goal = 5                      // entrenos por semana
    public var plans: [String: [Plan]] = [:] // "monday" → rutinas de ese día
    public var done: [Done] = []             // últimas dos semanas, del más nuevo al más viejo
    public var streak = 0                    // semanas seguidas, contadas hasta streakWeek
    public var streakWeek = ""               // lunes de la última semana con entreno
    public var apneaDays: [String] = []
    public var apneaNext = ApneaType.co2     // la tabla que toca
    public var apneaDone: String?            // último día con una tabla terminada
    public var apneaDoneType: ApneaType?

    public init() {}
    public init(db: Database, settings: Settings, apnea: ApneaData, now: Date = Date()) {
        signedIn = true
        theme = settings.theme; accent = settings.accent; goal = settings.weeklySessionGoal
        let index = ExerciseIndex(db.exercises, archived: settings.archivedExercises)
        for r in db.routines {
            let names = r.exerciseIds.compactMap { index.byId[$0] }.map { settings.displayName(index.find($0.name) ?? $0) }
            for day in Set((r.scheduledDay ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }) where Dates.weekKeys.contains(day) {
                plans[day, default: []].append(Plan(name: r.name, exercises: names))
            }
        }
        let since = Dates.addDays(Dates.startOfWeek(now), -7)
        done = db.workouts.filter { $0.date >= since }.sorted { $0.date > $1.date }
            .map { Done(day: Dates.iso($0.date), name: $0.name, sets: $0.workSetCount, minutes: $0.durationMinutes) }
        streak = WeekSummary.streak(db.workouts, now: now)
        if streak > 0, let last = db.workouts.map(\.date).max() { streakWeek = Dates.iso(Dates.startOfWeek(last)) }
        apneaDays = apnea.plan.days
        apneaNext = apnea.nextTable
        if let last = apnea.finishedTables.last, let d = last.date { apneaDone = Dates.iso(d); apneaDoneType = last.table }
    }

    // MARK: - Un día

    public enum Apnea: Hashable, Sendable { case none, pending(ApneaType), done(ApneaType) }
    public struct Mark: Hashable, Sendable {
        public let letter: String, label: String
        public let done: Bool, planned: Bool, today: Bool
    }
    public struct Day: Hashable, Sendable {
        public enum Kind: Hashable, Sendable { case done, training, apnea, rest }
        public let kind: Kind
        public let plans: [Plan]             // rutinas de ese día
        public let done: [Done]              // entrenos ya hechos ese día
        public let apnea: Apnea
        public let next: String              // "Sigue: Jalón, mañana" ("" = nada programado)
        public let week: [Mark]              // de lunes a domingo
        public let count: Int, goal: Int, streak: Int

        public var eyebrow: String { switch kind { case .done: return "HECHO"; case .training, .apnea: return "HOY TOCA"; case .rest: return "HOY" } }
        public var title: String {
            switch kind {
            case .done: return done.map(\.name).joined(separator: " + ")
            case .training: return plans.map(\.name).joined(separator: " + ")
            case .apnea: return "Apnea"
            case .rest: return "Descanso"
            }
        }
        public var exercises: [String] { plans.flatMap(\.exercises) }
        // Con dos rutinas el mismo día (fuerza y estirar), la que falta. Si hizo un entreno libre, no se sabe: nada.
        public var left: [Plan] {
            let names = done.map { searchKey($0.name) }, rest = plans.filter { p in !names.contains { $0.contains(searchKey(p.name)) } }
            return rest.count < plans.count ? rest : []
        }
        public var detail: String {
            switch kind {
            case .done:
                if !left.isEmpty { return "Falta: " + left.map(\.name).joined(separator: " + ") }
                let sets = done.reduce(0) { $0 + $1.sets }, min = done.compactMap(\.minutes).reduce(0, +)
                return "\(sets) \(sets == 1 ? "serie" : "series")" + (min > 0 ? " · \(min) min" : "")
            case .training: return exercises.isEmpty ? "Sin ejercicios todavía" : "\(exercises.count) \(exercises.count == 1 ? "ejercicio" : "ejercicios")"
            case .apnea: if case .pending(let t) = apnea { return t.label }; return ""
            case .rest: return next.isEmpty ? "No hay rutinas programadas" : next
            }
        }
        // La línea de apnea cuando el día ya muestra otra cosa.
        public var apneaLine: String? {
            switch apnea {
            case .none: return nil
            case .pending(let t): return kind == .apnea ? nil : "Apnea: \(t.label)"
            case .done: return "Apnea hecha"
            }
        }
        public var countText: String { "\(count) de \(goal)" }
        public var streakText: String { streak == 0 ? "" : "\(streak) \(streak == 1 ? "semana" : "semanas seguidas")" }
    }

    public func day(_ now: Date) -> Day {
        let key = Dates.dayKey(now), iso = Dates.iso(now), today = plans[key] ?? [], did = done.filter { $0.day == iso }
        let monday = Dates.startOfWeek(now)
        let apnea: Apnea = apneaDone == iso ? .done(apneaDoneType ?? .co2) : apneaDays.contains(key) ? .pending(apneaNext) : .none
        var kind = Day.Kind.rest
        if !did.isEmpty { kind = .done } else if !today.isEmpty { kind = .training } else if case .pending = apnea { kind = .apnea }

        let isos = (0..<7).map { Dates.iso(Dates.addDays(monday, $0)) }, trained = Set(done.map(\.day))
        let week = Dates.weekKeys.enumerated().map { i, k in
            Mark(letter: Self.letters[i], label: Dates.dayLabel(k), done: trained.contains(isos[i]), planned: !(plans[k] ?? []).isEmpty, today: isos[i] == iso)
        }
        var next = ""
        for n in 1...7 {
            let k = Dates.dayKey(Dates.addDays(now, n))
            guard let p = plans[k], !p.isEmpty else { continue }
            next = "Sigue: " + p.map(\.name).joined(separator: " + ") + ", " + (n == 1 ? "mañana" : Dates.dayLabel(k).lowercased())
            break
        }
        // La racha sigue viva la semana del último entreno y la que viene después.
        let alive = streakWeek == isos[0] || streakWeek == Dates.iso(Dates.addDays(monday, -7))
        return Day(kind: kind, plans: today, done: did, apnea: apnea, next: next, week: week,
                   count: done.filter { isos.contains($0.day) }.count, goal: max(1, goal), streak: alive ? streak : 0)
    }
    public static let letters = ["L", "M", "X", "J", "V", "S", "D"]

    // Cuándo cambia el widget sin abrir la app: ahora y cada medianoche de la semana que sigue.
    public static func moments(from now: Date) -> [Date] { [now] + (1...7).map { Dates.addDays(Dates.startOfDay(now), $0) } }

    // Lo que se ve en la galería, al elegir el widget.
    public static func sample(_ now: Date = Date()) -> WidgetSnapshot {
        var s = WidgetSnapshot()
        s.signedIn = true; s.goal = 4; s.streak = 6; s.streakWeek = Dates.iso(Dates.startOfWeek(now))
        s.plans = [Dates.dayKey(now): [Plan(name: "Empuje", exercises: ["Press de banca", "Press militar", "Elevaciones laterales", "Fondos"])],
                   Dates.dayKey(Dates.addDays(now, 2)): [Plan(name: "Jalón", exercises: ["Dominadas", "Remo con barra"])]]
        s.apneaDays = [Dates.dayKey(now)]
        return s
    }
}

// A dónde lleva cada widget. Ninguno empieza nada: solo abre la pantalla.
public enum WidgetLink: String, CaseIterable, Sendable {
    case hoy, semana, rutas, apnea, comida
    public var url: URL { URL(string: "gymtrack://\(rawValue)")! }
    public init?(_ url: URL) {
        guard url.scheme == "gymtrack", let h = url.host, let l = WidgetLink(rawValue: h) else { return nil }
        self = l
    }
}
