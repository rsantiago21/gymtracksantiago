// El coach y las metas de comida: él propone, la app calcula con sus números y se aplica
// con un toque. Versión Swift de js/features/coach-goal.js: si cambia una, cambia la otra
// (PlanComidaTests compara las dos). "ai-chat" no cambia.
import Foundation

public struct GoalProposal: Codable, Hashable, Sendable {
    public var goal: Food.GoalKind, deficit: Double, days: Int
    public init(goal: Food.GoalKind, deficit: Double = 0, days: Int = 0) { self.goal = goal; self.deficit = deficit; self.days = days }
}

public enum CoachGoal {
    typealias Rx = RoutineText.Rx
    static let maxDays = 84
    private static let tag = Rx("[*_]*\\[?\\s*META\\s*:?\\s+(cut|maintain|bulk|definir|mantener|subir)\\b[^\\d\\]\\n]*(\\d{1,4})?[^\\d\\]\\n]*(\\d{1,3})?[^\\]\\n]*\\]?[*_]*")
    private static let fence = Rx("`{1,3}\\s*`{0,3}\\s*$"), gaps = Rx("\\n{3,}")
    private static let wants = Rx("\\b(cambi|ajust|aplic|pon|haz|hace|configur|baj|activ|arranc|empec|empez|calcul)")
    private static let about = Rx("deficit|calorias|kcal|corte")
    private static let kcal = Rx("(\\d{3,4})(?:\\s*(?:-|–|a|y)\\s*(\\d{3,4}))?\\s*(?:kcal|calorias)"), span = Rx("(\\d{1,2})\\s*(dias|semanas?)")

    private static func deficit(_ text: String) -> Double {
        let t = searchKey(text)
        guard t.contains("deficit") else { return 0 }
        return kcal.hits(t).compactMap { Double($0[2] ?? $0[1] ?? "") }.first { $0 >= 100 && $0 <= 1200 } ?? 0
    }
    private static func days(_ texts: [String]) -> Int {
        for t in texts { if let m = span.hits(searchKey(t)).last, let n = Int(m[1] ?? "") { return n * (m[2] == "dias" ? 1 : 7) } }
        return 0
    }
    // reply: lo que contestó. before: los mensajes de antes; el último es la pregunta.
    public static func read(_ reply: String, _ before: [CoachMessage]) -> (text: String, goal: GoalProposal?) {
        if let m = tag.first(reply), let word = m[1]?.lowercased() {
            let goal: Food.GoalKind = ["cut", "definir"].contains(word) ? .cut : ["bulk", "subir"].contains(word) ? .bulk : .maintain
            let a = Int(m[2] ?? "") ?? 0, b = Int(m[3] ?? "") ?? 0
            let rest = (reply as NSString).replacingCharacters(in: m.range, with: "")
            let text = gaps.replaceAll(fence.replaceFirst(rest, "")) { _ in "\n\n" }.trimmingCharacters(in: .whitespacesAndNewlines)
            return (text, GoalProposal(goal: goal, deficit: goal == .cut ? Double(a) : 0, days: min(maxDays, goal == .cut ? b : a > 0 ? a : b)))
        }
        // Sin el renglón: solo si pidió un cambio y se está hablando de un déficit con número
        let mine = before.filter(\.isUser).map(\.text), last = mine.last ?? "", said = before.last { !$0.isUser }?.text ?? ""
        guard wants.test(searchKey(last)), about.test(searchKey(last)) || about.test(searchKey(said)) else { return (reply, nil) }
        guard let d = [reply, last, said].lazy.map(deficit).first(where: { $0 > 0 }) else { return (reply, nil) }
        return (reply, GoalProposal(goal: .cut, deficit: d, days: min(maxDays, days(mine.reversed().prefix(10).map { $0 }))))
    }

    // Lo que el coach ve de las metas de comida.
    public static func context(_ log: Food.Log, db: Database, today: String = Dates.iso()) -> String {
        let t = Food.computeTargets(log, db: db, today: today), day = Food.daySummary(log, day: today, targets: t), g = day.goals
        func n(_ v: Double?) -> String { v.map { String(Int($0.rounded())) } ?? "?" }
        var lines: [String] = []
        if t.ok { lines.append("Comida: gasto diario estimado \(n(t.tdee)) kcal, en reposo \(n(t.ree)). Déficit máximo que permite la app: \(n(t.limit)) kcal al día.") }
        else { lines.append("Comida: para calcular sus calorías falta \(t.missing.joined(separator: ", ")).") }
        if !g.isEmpty {
            let cut = t.ok ? String(Food.cutText(t).dropLast()) : ""
            lines.append("Meta de comida en uso: \((g.kcal ?? 0) > 0 ? n(g.kcal) : "?") kcal y \((g.protein ?? 0) > 0 ? n(g.protein) : "?") g de proteína al día (\(g.auto ? (cut.isEmpty ? t.goal.label : cut) : "puesta a mano")).")
        }
        if day.kcal > 0 { lines.append("Comió hoy: \(n(day.kcal)) kcal y \(n(day.protein)) g de proteína.") }
        if let p = log.plan { lines.append("Tiene un plan de comida en la app\(p.kind == .auto ? ": \(p.meals) comidas al día" : ", que pegó como texto"). Está en Comida.") }
        else { lines.append("No tiene plan de comida: se arma en Comida, \"Plan de comida\".") }
        return lines.joined(separator: "\n")
    }
}
