// Comida de mentira de los últimos 10 días (iPhone simulado y pruebas).
import Foundation

extension Food {
    public static func demo(now: Date = Date()) -> Log {
        var log = Log()
        let plan: [(String, Double, [(String, Double, Bool)])] = [              // tiempo, hora, (alimento, cantidad, ¿por cantidad?)
            ("Desayuno", 7.5, [("huevo", 3, true), ("pan-integral", 2, true), ("banano", 1, true), ("leche-descremada", 250, false)]),
            ("Almuerzo", 12.75, [("pollo-pechuga-cocida", 180, false), ("arroz-cocido", 220, false), ("frijoles-negros", 120, false), ("aguacate", 60, false)]),
            ("Merienda", 16, [("yogur-griego", 200, false), ("avena", 40, false), ("almendras", 20, false)]),
            ("Cena", 19.5, [("res-magra-cocida", 170, false), ("papa-cocida", 250, false), ("brocoli", 120, false), ("aceite", 1, true)]),
        ]
        let today = Dates.startOfDay(now)
        for back in stride(from: 9, through: 0, by: -1) where back != 6 {        // un día sin anotar
            let d = Dates.addDays(today, -back)
            for (m, part) in plan.enumerated() {
                if back == 0 && m > 1 { break }                                  // hoy van dos comidas
                if back == 4 && m == 2 { continue }
                for (i, x) in part.2.enumerated() where (back + i + m) % 7 != 5 {
                    guard let f = byId[x.0] else { continue }
                    let scale = [1.0, 0.85, 1.1, 0.95][(back + i) % 4]
                    let grams = x.2 ? x.1 * (f.unit?.g ?? 1) : (x.1 * scale / 5).rounded() * 5
                    log.entries.append(Entry(id: "d\(back)-\(m)-\(i)", date: Dates.iso(d), meal: part.0,
                                             createdAt: (d.timeIntervalSince1970 + part.1 * 3600 + Double(i)) * 1000,
                                             what: Eaten(f, grams: grams, qty: x.2 ? x.1 : nil)))
                }
            }
        }
        log.saved = [Saved(id: "demo1", name: "Batido post-entreno", items: [
            Eaten(name: "Proteína en polvo", protein: 24, kcal: 120), Eaten(byId["leche-descremada"]!, grams: 300), Eaten(byId["banano"]!, grams: 118, qty: 1),
        ], createdAt: nil)]
        log.scans = [Scan(id: "demo1", date: Dates.iso(Dates.addDays(today, -20)), weight: 79.4, bodyFat: 17.2, lean: 65.7, muscle: 37.4, visceral: 6, water: 60.1, note: "InBody del gym")]
        log.goals.auto = true
        return log
    }
}
