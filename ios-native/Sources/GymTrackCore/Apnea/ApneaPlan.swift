// Días de apnea de la semana y qué tabla toca (js/features/apnea/plan.js).
// Él elige cuántas veces por semana y la app reparte los días. Va una tabla
// por día, alternando CO2 y O2 según la última que terminó: si se salta un
// día, no pierde el turno.
import Foundation

public struct ApneaPlan: Hashable, Sendable {
    public var days: [String]              // de lunes a domingo
    public var at: Double                  // cuándo se cambió (ms), para saber cuál copia vale
    public init(days: [String] = [], at: Double = 0) {
        self.days = Dates.weekKeys.filter(days.contains)
        self.at = at
    }
    public init(json: JSON) {
        self.init(days: (json["days"].array ?? []).compactMap(\.string), at: json["at"].number ?? 0)
    }
    public var json: JSON { ["days": .array(days.map(JSON.string)), "at": .number(at)] }

    // Reparto por veces por semana, con el descanso lo más parejo posible.
    public static func spread(_ times: Int) -> [String] {
        let map: [Int: [Int]] = [1: [0], 2: [0, 3], 3: [0, 2, 4], 4: [0, 2, 4, 5], 5: [0, 1, 3, 4, 5], 6: [0, 1, 2, 3, 4, 5], 7: Array(0...6)]
        return (map[times] ?? []).map { Dates.weekKeys[$0] }
    }
    // De dos copias vale la que se cambió de última.
    public static func newest(_ a: ApneaPlan, _ b: ApneaPlan) -> ApneaPlan { b.at >= a.at ? b : a }
}

public struct ApneaPlanStatus: Hashable, Sendable {
    public struct Next: Hashable, Sendable { public var type: ApneaType; public var inDays: Int; public var day: String }
    public var today: ApneaType?           // la que toca hoy y falta
    public var done: ApneaType?            // la que ya se hizo hoy
    public var next: Next

    // nil si no hay días elegidos. Una tabla cortada antes de terminar no cuenta como hecha.
    public init?(_ data: ApneaData, now: Date = Date()) {
        let days = data.plan.days
        guard !days.isEmpty else { return nil }
        let turn = data.nextTable
        if let last = data.finishedTables.last, let d = last.date, Dates.iso(d) == Dates.iso(now) { done = last.table }
        let dow = Dates.calendar.component(.weekday, from: now) - 1
        today = done == nil && days.contains(Dates.dayKeys[dow]) ? turn : nil
        let i = (1...7).first { days.contains(Dates.dayKeys[(dow + $0) % 7]) } ?? 7
        next = Next(type: today != nil ? turn.other : turn, inDays: i, day: Dates.dayKeys[(dow + i) % 7])
    }
    public var nextWhen: String { next.inDays == 1 ? "mañana" : Dates.dayLabel(next.day).lowercased() }
}
