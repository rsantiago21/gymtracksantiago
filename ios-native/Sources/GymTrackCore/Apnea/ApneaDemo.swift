// Datos de mentira de apnea para el iPhone simulado.
import Foundation

extension ApneaData {
    public static func demo(now: Date = Date()) -> ApneaData {
        var d = ApneaData()
        d.plan = ApneaPlan(days: ["monday", "wednesday", "friday", Dates.dayKey(now)], at: 1)
        let today = Dates.startOfDay(now).addingTimeInterval(7 * 3600)
        let marks: [(back: Int, sec: Double, contraction: Double?)] = [(98, 98, 58), (77, 112, 66), (56, 118, nil), (35, 131, 81), (19, 127, 79), (6, 142, 90)]
        for (i, m) in marks.enumerated() { d.add(ApneaRecord(sec: m.sec, contraction: m.contraction, date: Dates.addDays(today, -m.back), id: "ap_demo_r\(i)")) }
        for i in 0..<10 {
            let back = 2 + (9 - i) * 5, type: ApneaType = i % 2 == 0 ? .co2 : .o2
            let date = Dates.addDays(today, -back).addingTimeInterval(1800)
            let record = d.records.last { ($0.date ?? now) < date }?.sec ?? 98
            var rounds = Apnea.table(type, record: record).map { ApneaResult(breathe: $0.breathe, hold: $0.hold, held: $0.hold, full: true) }
            if i % 4 == 1, let last = rounds.indices.last { rounds[last].held = rounds[last].hold * 4 / 5; rounds[last].full = false }
            d.add(ApneaSession(type: type, record: record, rounds: rounds, stopped: false, date: date, id: "ap_demo_s\(i)"))
        }
        return d
    }
}
