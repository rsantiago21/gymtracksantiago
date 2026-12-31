// Lo que se pregunta al terminar un ciclo, o al llegar a una semana que se
// calcula con el máximo nuevo. Versión Swift de pendingRaise y answerRaise
// (routine-plan.js). Nada cambia ni empieza solo: siempre espera la respuesta.
import Foundation

public struct CycleQuestion: Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case newMax, end }
    public struct Item: Hashable, Sendable {
        public let key: String, name: String
        public let from: Double?, to: Double?      // kg; to solo al terminar
    }
    public let kind: Kind
    public let round: Int
    public let mark: String?                       // "vuelta.semana"
    public let items: [Item]
    public let next: [ReadyCycle]                  // para elegir el que sigue
    public let cycleName: String                   // "" si no era uno listo
    public let done: Bool                          // el que terminó no se repite

    // nil si no hay nada que preguntar.
    public static func pending(for routine: Routine, settings: Settings, index: ExerciseIndex, on when: Date = Date()) -> CycleQuestion? {
        guard let plan = RoutinePlan.active(for: routine, settings: settings) else { return nil }
        let c = plan.current(when), units = Units(settings.units)
        if c.notStarted { return nil }
        let lifts = index.exercises(of: routine).filter { $0.type == "weight" && plan.follows($0.name) }
        func ref(_ e: Exercise) -> Double? { plan.refs[RoutinePlan.key(e.name)].flatMap { $0 > 0 ? $0 : nil } }

        if !c.done, !lifts.isEmpty, let at = (0...c.index).last(where: { plan.phases[$0].newMax }) {
            let mark = "\(c.round).\(at)"
            if plan.asked != mark {
                let items = lifts.map { Item(key: RoutinePlan.key($0.name), name: $0.name, from: ref($0), to: nil) }
                return CycleQuestion(kind: .newMax, round: c.round, mark: mark, items: items, next: [], cycleName: plan.name, done: false)
            }
        }
        if c.round < 2 || (plan.raised ?? 1) >= c.round { return nil }
        let next = (plan.next.first ?? []).compactMap(ReadyCycle.find)
        let items: [Item] = c.done ? [] : lifts.compactMap { e in
            guard let from = ref(e) else { return nil }
            let to = RoutinePlan.roundToPlates(from + step(e, plan, settings, units), units)
            return Item(key: RoutinePlan.key(e.name), name: e.name, from: from, to: to)
        }
        if items.isEmpty && next.isEmpty { return nil }
        return CycleQuestion(kind: .end, round: c.round, mark: nil, items: items, next: next, cycleName: plan.name, done: c.done)
    }
    // 5 kg en piernas y 2,5 en el resto; si la vuelta es de una sola semana, siempre 2,5.
    private static func step(_ e: Exercise, _ plan: RoutinePlan, _ settings: Settings, _ units: Units) -> Double {
        let guide = settings.guide(for: e)?.key ?? ""
        let leg = ["squat", "legpress", "deadlift", "hipthrust", "glutebridge"].contains { guide.hasPrefix($0) }
        let big = leg && plan.phases.count > 1
        return units.toKg(units.isLb ? (big ? 10 : 5) : (big ? 5 : 2.5))
    }

    // Días a los que pasa la rutina si el ciclo pide unos fijos. nil = los que tiene.
    public static func days(for cycle: ReadyCycle, _ routine: Routine) -> String? {
        cycle.weekdays == routine.scheduledDay ? nil : cycle.weekdays
    }
    // "lunes, miércoles, viernes, sábado"
    public static func daysText(_ days: String) -> String {
        days.split(separator: ",").map { Dates.dayLabel(String($0)).lowercased() }.joined(separator: ", ")
    }

    // Guarda la respuesta en los ajustes. next: el ciclo que empieza (sin él, se repite
    // este). refs: máximos nuevos en kg. Los días de la rutina se cambian aparte, antes.
    public func answer(for routine: Routine, raise: Bool = false, next cycle: ReadyCycle? = nil, refs: [String: Double] = [:],
                       in s: inout JSON, on when: Date = Date()) {
        let id = String(routine.id)
        guard var p = RoutinePlan(json: s["routinePlans"][id]) else { return }
        if kind == .newMax {
            p.asked = mark
            for i in items { if let v = refs[i.key], v > 0 { p.refs[i.key] = v } }
        } else {
            if raise { for i in items { if let to = i.to { p.refs[i.key] = to } } }
            if let cycle, next.contains(cycle) {
                p.startDate = Dates.iso(Dates.addDays(p.current(when).nextChange, -p.length))
                let rest = Array(p.next.dropFirst())
                p.use(cycle)
                p.next = !rest.isEmpty ? rest : cycle.once ? [["volver"]] : []
                if p.others != nil { p.others = ReadyCycle.others(for: p.phases.count) }
            } else { p.raised = round }
        }
        s["routinePlans"][id] = p.json
    }
}

extension RoutinePlan {
    // Lo que deja puesto un ciclo listo al empezar.
    mutating func use(_ c: ReadyCycle) {
        phases = c.phases; cycleDays = 7; name = c.name; once = c.once
        raised = nil; asked = nil
    }
}
