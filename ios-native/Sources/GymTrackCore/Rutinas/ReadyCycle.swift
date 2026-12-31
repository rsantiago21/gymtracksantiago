// Ciclos listos para "Planificar por ciclos". Los mismos de plan-cycles.js (ahí
// dice de dónde sale cada uno); las pruebas comparan uno por uno con la web.
import Foundation

public struct ReadyCycle: Hashable, Identifiable, Sendable {
    public let id: String, name: String
    public let days: Int                    // por semana
    public let level: String, source: String, text: String
    public var once = false                 // no se repite
    public var weekdays: String?            // días fijos: "monday,wednesday..."
    public var care = ""
    public let phases: [RoutinePlan.Phase]  // una por semana

    public static func find(_ id: String) -> ReadyCycle? { all.first { $0.id == id } }
    // "4 días por semana · 13 semanas"
    public var length: String { "\(days) días por semana · " + (phases.count == 1 ? "se repite cada semana" : "\(phases.count) semanas") }
    public var fullText: String { care.isEmpty ? text : text + " " + care }

    // Series de los demás ejercicios mientras corre un ciclo: una más en las semanas
    // antes del final y una menos en la última, que es la fácil.
    public static func others(for weeks: Int) -> [Int]? {
        guard weeks >= 3 else { return nil }
        return (0..<weeks).map { $0 == weeks - 1 ? -1 : $0 >= weeks - 1 - weeks / 3 ? 1 : 0 }
    }

    private typealias Phase = RoutinePlan.Phase
    private static let rest = Phase(sets: 0, reps: "", pct: "")
    private static func d(_ sets: Int, _ reps: String, _ pct: String) -> Phase { Phase(sets: sets, reps: reps, pct: pct) }
    // Los días de una semana. add: kg de más en todos.
    private static func week(_ days: Phase..., add: Double = 0, newMax: Bool = false) -> Phase {
        var list = days
        for i in list.indices { list[i].add = add }
        var first = list[0]
        first.more = Array(list.dropFirst()); first.newMax = newMax
        return first
    }
    private static let smolovDays = "monday,wednesday,friday,saturday"
    private static let smolovCare = "Mientras dure, sin otros ejercicios de pierna y con cardio corto y suave. Usá el 90 % de tu máximo y soltá el ciclo si algo te duele."

    public static let all: [ReadyCycle] = [
        ReadyCycle(id: "volver", name: "5×5 para volver", days: 2, level: "Suave", source: "Método 5×5; porcentajes de GymTrack",
                   text: "Un día 5×5 y otro más liviano. La semana 6 es fácil.", phases: [
            week(d(5, "5", "60"), d(3, "5", "50")),
            week(d(5, "5", "65"), d(3, "5", "55")),
            week(d(5, "5", "67,5"), d(3, "5", "57,5")),
            week(d(5, "5", "70"), d(3, "5", "60")),
            week(d(5, "5", "72,5"), d(3, "5", "62,5")),
            week(d(3, "5", "60"), d(2, "5", "50")),
        ]),
        ReadyCycle(id: "sube", name: "5×5 que sube", days: 2, level: "Medio", source: "Método 5×5; porcentajes de GymTrack",
                   text: "Como el anterior, con más peso. La semana 6 es fácil.", phases: [
            week(d(5, "5", "67,5"), d(3, "5", "57,5")),
            week(d(5, "5", "70"), d(3, "5", "60")),
            week(d(5, "5", "72,5"), d(3, "5", "62,5")),
            week(d(5, "5", "75"), d(3, "5", "65")),
            week(d(5, "5", "77,5"), d(3, "5", "67,5")),
            week(d(3, "5", "60"), d(2, "5", "50")),
        ]),
        ReadyCycle(id: "texas", name: "Método Texas", days: 3, level: "Medio", source: "Coach (coachweb.com)",
                   text: "Volumen, día liviano y un 5 pesado. Cada semana te pregunta si subís.", phases: [
            week(d(5, "5", "76,5"), d(2, "5", "61"), d(1, "5", "85")),
        ]),
        ReadyCycle(id: "ruso", name: "Ciclo ruso", days: 3, level: "Duro", source: "Lift Vault",
                   text: "Para quien ya tiene buena base: casi todo al 80 % o más. Termina probando un máximo nuevo.", once: true, phases: [
            week(d(6, "2", "80"), d(6, "3", "80"), d(6, "2", "80")),
            week(d(6, "4", "80"), d(6, "2", "80"), d(6, "5", "80")),
            week(d(6, "2", "85"), d(6, "6", "80"), d(6, "2", "80")),
            week(d(5, "5", "85"), d(6, "2", "80"), d(4, "4", "90")),
            week(d(6, "2", "80"), d(3, "3", "95"), d(6, "2", "80")),
            week(d(2, "2", "100"), d(6, "2", "80"), d(1, "1", "105")),
        ]),
        ReadyCycle(id: "smolovjr", name: "Smolov Junior", days: 4, level: "Muy duro", source: "Lift Vault",
                   text: "Tres semanas de mucha sentadilla y una de descanso con prueba de máximo.", once: true,
                   weekdays: smolovDays, care: smolovCare, phases: [
            week(d(6, "6", "70"), d(7, "5", "75"), d(8, "4", "80"), d(10, "3", "85"), newMax: true),
            week(d(6, "6", "70"), d(7, "5", "75"), d(8, "4", "80"), d(10, "3", "85"), add: 5),
            week(d(6, "6", "70"), d(7, "5", "75"), d(8, "4", "80"), d(10, "3", "85"), add: 10),
            week(rest, rest, d(1, "1", "100"), rest),
        ]),
        ReadyCycle(id: "smolov", name: "Smolov", days: 4, level: "Muy duro", source: "Dragon Door y smolovjr.com",
                   text: "Trece semanas: entrada, base, cambio, fase intensa y prueba de máximo.", once: true,
                   weekdays: smolovDays, care: smolovCare, phases: [
            week(d(7, "8/8/8/5/2/2/1", "65/65/65/70/75/75/80"), d(7, "8/8/8/5/2/2/1", "65/65/65/70/75/75/80"), d(8, "5/5/5/5/3/2/2/1", "70/70/70/70/75/80/80/90"), rest, newMax: true),
            week(d(1, "5", "80"), d(1, "5", "82,5"), d(1, "5", "85"), rest),
            week(d(4, "9", "70"), d(5, "7", "75"), d(7, "5", "80"), d(10, "3", "85")),
            week(d(4, "9", "70"), d(5, "7", "75"), d(7, "5", "80"), d(10, "3", "85"), add: 10),
            week(d(4, "9", "70"), d(5, "7", "75"), d(7, "5", "80"), d(10, "3", "85"), add: 15),
            week(rest, rest, d(1, "1", "100"), rest),
            week(d(6, "2", "50"), d(6, "2", "55"), d(5, "3", "55"), rest, newMax: true),
            week(d(5, "3", "55"), d(5, "2", "60"), d(4, "2", "60"), rest),
            week(d(6, "3/4/4/4/4/5", "65/75/85/85/85/85"), d(6, "3/3/4/3/5/5", "60/70/80/90/85/85"), rest, d(7, "4", "65/70/80/80/80/80/80")),
            week(d(6, "4/4/4/3/4/4", "60/70/80/90/90/90"), d(7, "3", "65/75/85/90/90/90/95"), rest, d(7, "3/3/4/5/5/5/5", "65/75/85/90/90/90/90")),
            week(d(8, "3/3/3/5/5/5/5/5", "60/70/80/90/90/90/90/90"), d(5, "3", "60/70/80/95/95"), rest, d(7, "3", "65/75/85/95/95/95/95")),
            week(d(7, "3/4/5/5/5/5/5", "70/80/90/90/90/90/90"), d(6, "3", "70/80/95/95/95/95"), rest, d(5, "3/4/4/4/4", "75/90/95/95/95")),
            week(d(7, "3/3/5/5/4/4/4", "70/80/90/90/95/95/95"), d(5, "4", "75/85/85/85/85"), rest, d(1, "1", "100")),
        ]),
    ]
}
