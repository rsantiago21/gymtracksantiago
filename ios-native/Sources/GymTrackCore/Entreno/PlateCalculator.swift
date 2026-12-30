// Calculadora de discos y conversión (js/features/calculator.js).
// Todo en la unidad elegida, no en kg.
import Foundation

public struct PlateCalculator: Hashable, Sendable {
    public static func plates(_ unit: String) -> [Double] { unit == "lb" ? [45, 35, 25, 10, 5, 2.5] : [20, 15, 10, 5, 2.5, 1.25] }
    public static func bars(_ unit: String) -> [Double] { unit == "lb" ? [45, 35, 25] : [20, 15, 10] }

    // Lo más que se puede poner, y cuántos discos entran: unos 15 finos en cada
    // manga de una barra olímpica; en una máquina, el doble. Igual que en la web.
    public static func limit(_ unit: String) -> Double { unit == "lb" ? 1100 : 500 }
    public static func room(bar: Bool) -> Int { bar ? 15 : 30 }

    public private(set) var unit: String
    public private(set) var bar: Double
    public private(set) var isBar: Bool            // barra (discos por lado) o máquina
    public private(set) var target: Double?        // peso escrito
    public private(set) var loaded: [Double] = []  // por lado (barra) o en total (máquina), de mayor a menor
    public private(set) var fromTarget = true      // los discos salen del peso escrito
    public private(set) var limitText: String?     // por qué no subió lo último que tocó

    public init(unit: String = "kg", isBar: Bool = true, target: Double? = nil) {
        self.unit = unit == "lb" ? "lb" : "kg"; self.isBar = isBar
        bar = PlateCalculator.bars(self.unit)[0]
        if let target, target > 0 { setTarget(target) }
    }
    public var plates: [Double] { PlateCalculator.plates(unit) }
    public var bars: [Double] { PlateCalculator.bars(unit) }
    public var maxWeight: Double { PlateCalculator.limit(unit) }
    public var total: Double { let s = loaded.reduce(0, +); return isBar ? bar + s * 2 : s }
    public var stepSize: Double { plates.last! * (isBar ? 2 : 1) }

    private mutating func solve() {
        guard fromTarget else { return }
        loaded = []
        guard let t = target, t > 0 else { return }
        var left = isBar ? (t - bar) / 2 : t
        for p in plates { while left >= p - 0.001 { loaded.append(p); left -= p } }
    }
    // Los discos puestos a mano se quedan; si así se pasan del máximo o no entran, se vuelven a armar.
    private mutating func keepOrSolve() {
        limitText = nil
        if fromTarget { solve() }
        else if total > maxWeight + 0.001 || loaded.count > PlateCalculator.room(bar: isBar) { setTarget(total) }
        else { target = loaded.isEmpty ? nil : total }
    }
    private var overText: String { "El máximo es \(PlateCalculator.text(maxWeight)) \(unit)" }

    public mutating func setTarget(_ v: Double?) {
        let over = (v ?? 0) > maxWeight + 0.001
        limitText = over ? overText : nil
        target = over ? maxWeight : v; fromTarget = true; solve()
    }
    public mutating func setMode(bar on: Bool) { isBar = on; keepOrSolve() }
    public mutating func setBar(_ b: Double) { bar = b; keepOrSolve() }
    // Va al múltiplo del paso que sigue.
    public mutating func step(_ dir: Int) {
        let s = stepSize, base = target ?? (loaded.isEmpty ? (isBar ? bar : 0) : total)
        var next = dir > 0 ? (base / s + 1e-9).rounded(.down) * s + s : (base / s - 1e-9).rounded(.up) * s - s
        if isBar && next < bar { next = bar }
        setTarget(Units.round(max(0, next), 2))
    }
    // Misma barra en la otra unidad (20 kg ↔ 45 lb) y el peso al disco más cercano.
    public mutating func setUnit(_ u: String) {
        let new = u == "lb" ? "lb" : "kg"
        guard new != unit else { return }
        let i = bars.firstIndex(of: bar) ?? 0
        let t = target ?? (loaded.isEmpty ? nil : total)
        unit = new
        bar = bars[safe: i] ?? bars[0]
        if let t { target = Units.round(((new == "lb" ? t * Units.lbPerKg : t / Units.lbPerKg) / stepSize).rounded() * stepSize, 2) }
        setTarget(target.map { min($0, maxWeight) })
    }
    public mutating func add(_ p: Double) {
        limitText = nil
        if total + p * (isBar ? 2 : 1) > maxWeight + 0.001 { limitText = overText; return }
        if loaded.count >= PlateCalculator.room(bar: isBar) { limitText = "Ya no caben más discos" + (isBar ? " en la barra" : ""); return }
        loaded.append(p); loaded.sort(by: >)
        fromTarget = false; target = Units.round(total, 2)
    }
    public mutating func remove(at i: Int) {
        guard loaded.indices.contains(i) else { return }
        limitText = nil
        loaded.remove(at: i)
        fromTarget = false; target = loaded.isEmpty && !isBar ? nil : Units.round(total, 2)
    }
    public mutating func clear() { target = nil; loaded = []; fromTarget = true; limitText = nil }

    // [(20, 2), (5, 1)]: cuántos de cada uno.
    public var groups: [(plate: Double, count: Int)] {
        var out: [(plate: Double, count: Int)] = []
        for p in loaded { if let i = out.firstIndex(where: { $0.plate == p }) { out[i].count += 1 } else { out.append((p, 1)) } }
        return out
    }
    public static func text(_ v: Double) -> String { Num.text(v, max: 2) }
    // Mensaje cuando no hay discos que mostrar.
    public var emptyText: String? {
        if target == nil && loaded.isEmpty { return "Escribí el peso o tocá los discos" }
        if isBar, fromTarget, let t = target, t < bar { return "Es menos que la barra sola (\(PlateCalculator.text(bar)) \(unit))" }
        return loaded.isEmpty && isBar ? "Solo la barra" : nil
    }
    public var note: String? {
        if emptyText != nil && emptyText != "Solo la barra" { return nil }
        if fromTarget, let t = target, abs(total - t) > 0.01 { return "Exacto no se puede: queda en \(PlateCalculator.text(total)) \(unit)" }
        return fromTarget ? nil : "Total: \(PlateCalculator.text(total)) \(unit)"
    }

    // Conversión kg ↔ lb, a 2 decimales.
    public static func toLb(_ kg: Double) -> Double { Units.round(kg * Units.lbPerKg, 2) }
    public static func toKg(_ lb: Double) -> Double { Units.round(lb / Units.lbPerKg, 2) }
}
