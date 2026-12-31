// Series de calentamiento para llegar al peso de trabajo. Mismas cuentas que
// js/core/warmup.js: con barra, la barra sola y subidas a la mitad, a poco más
// de dos tercios y, si el peso es grande, a un 85 %; sin barra, una o dos más
// livianas. Se redondea hacia abajo a un peso que se pueda armar.
import Foundation

public enum Warmup {
    public struct Step: Hashable, Sendable { public var w: Double, reps: Int }      // w en la unidad que se muestra

    private static let noBar = "mancuerna|dumbbell|polea|cable|m[aá]quina|machine|smith|multipower|kettlebell|pesa rusa|prensa|hack|goblet|copa|banda|jal[oó]n|pec ?deck|peso corporal|bodyweight|landmine|b[uú]lgara|split|pistol"
    private static let withBar = "barra|barbell|sentadilla|squat|peso muerto|deadlift|press de banca|bench press|press militar|press plano|hip thrust|cargada|clean|arranque|snatch"
    // Con barra pero chica o que no parte de 20 kg: se calienta como los demás.
    private static let smallBar = "barra z|barra ez|ez bar|curl|franc[eé]s|skull|extensi"
    private static func has(_ s: String, _ p: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }

    public static func usesBar(_ name: String, equipment: String = "") -> Bool {
        if has(name, noBar) || has(name, smallBar) { return false }
        if has(equipment, "barra|barbell") { return !has(equipment, noBar) }
        if has(equipment, noBar) { return false }
        return has(name, withBar)
    }

    public static func steps(_ work: Double, lb: Bool = false, bar: Bool) -> [Step] {
        let b = lb ? 45.0 : 20.0, step = lb ? 5.0 : 2.5
        var plan: [(Double, Int)]
        if bar {
            guard work >= b * 1.5 else { return [] }
            plan = [(b, 10)]
            if work >= b * 2.5 { plan += [(work * 0.5, 5), (work * 0.7, 3)] } else { plan += [(work * 0.7, 4)] }
            if work >= b * 4 { plan.append((work * 0.85, 1)) }
        } else {
            guard work >= b else { return [] }
            plan = work >= b * 2 ? [(work * 0.5, 8), (work * 0.75, 4)] : [(work * 0.5, 8)]
        }
        var out: [Step] = []
        for (raw, reps) in plan {
            var v = Units.round((raw / step + 1e-6).rounded(.down) * step, 2)
            if bar { v = max(b, v) }
            if v > 0, v <= work * 0.9, out.last.map({ v >= $0.w + work * 0.1 }) ?? true { out.append(Step(w: v, reps: reps)) }
        }
        return out
    }

    // ¿Entra caliente? Sus músculos ya trabajaron en series hechas de otros ejercicios.
    public static func alreadyWarm(_ shares: [String: Double]?, done: [[String: Double]?]) -> Bool { done.contains { Swap.overlap(shares, $0) >= 0.5 } }
}

public extension WorkoutDraft {
    // Series que se le pueden agregar a un ejercicio, o vacío. prev: la vez anterior de cada fila.
    func warmup(for id: UUID, prev: (Int) -> SetRecord?, equipment: String, units: Units) -> [Warmup.Step] {
        guard let b = blocks.first(where: { $0.id == id }), b.type == "weight", !b.sets.contains(where: { $0.done || $0.kind == .warmup }),
              let s = b.sets.first else { return [] }
        let w = [s.w, s.target?.w, prev(0)?.w].compactMap { $0 }.first { $0 > 0 } ?? 0
        return Warmup.steps(units.fineValue(w), lb: units.isLb, bar: Warmup.usesBar(b.exercise.name, equipment: equipment))
    }
    mutating func addWarmup(_ steps: [Warmup.Step], to id: UUID, units: Units) {
        guard let i = blocks.firstIndex(where: { $0.id == id }), !steps.isEmpty else { return }
        blocks[i].sets.insert(contentsOf: steps.map { DraftSet(w: units.toKg($0.w), reps: $0.reps, kind: .warmup) }, at: 0)
        currentId = blocks[i].sets[0].id
    }
    // Quita el calentamiento que todavía no se hizo.
    mutating func removeWarmup(from id: UUID) {
        guard let i = blocks.firstIndex(where: { $0.id == id }) else { return }
        let left = blocks[i].sets.filter { $0.kind != .warmup || $0.done }
        if !left.isEmpty { blocks[i].sets = left; if find(currentId) == nil { currentId = nil } }
    }
}
