// Lo que se le manda al coach (función "ai-chat") y cómo se cuentan sus
// errores. Versión Swift de coach.js.
import Foundation

public struct CoachMessage: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var role: String                // "user" o "assistant"
    public var text: String
    public init(role: String, text: String) { id = UUID().uuidString; self.role = role; self.text = text }
    public var isUser: Bool { role == "user" }
}

public enum CoachText {
    // La función solo mira los últimos 20 mensajes y tienen que empezar por el usuario.
    public static func body(_ messages: [CoachMessage], context: String) -> JSON {
        let last = messages.suffix(20).drop { !$0.isUser }
        return ["messages": .array(last.map { ["role": .string($0.role), "text": .string($0.text)] }), "context": .string(context)]
    }

    // Número como lo escribe JavaScript: 60, 62.5.
    private static func js(_ v: Double) -> String { v == v.rounded() && abs(v) < 1e15 ? String(Int(v)) : String(v) }
    private static func js(_ v: Double?) -> String { v.map(js) ?? "?" }
    private static let kinds: [SetKind: String] = [.warmup: " (calentamiento)", .drop: " (drop set)", .failure: " (al fallo)"]

    // Resumen corto de los datos del usuario.
    public static func context(_ db: Database, now: Date = Date()) -> String {
        var lines: [String] = []
        let p = db.profile
        if !(p.sex ?? "").isEmpty || !(p.birthdate ?? "").isEmpty || (p.heightCm ?? 0) > 0 || !(p.goal ?? "").isEmpty {
            let age = p.birthdate.flatMap(Dates.parse).flatMap { Dates.calendar.dateComponents([.year], from: $0, to: now).year }
            lines.append("Perfil: \(p.sex ?? "?"), \(age.map(String.init) ?? "?") años, \(js(p.heightCm))cm, actividad \(p.activityLevel ?? "?"), objetivo \(p.goal ?? "?").")
        }
        let weights = db.bodyweight.sorted { $0.date > $1.date }.prefix(5)
        if !weights.isEmpty { lines.append("Peso (últimos 5): " + weights.map { "\($0.date): \(js($0.weight))kg" }.joined(separator: ", ")) }
        if !db.routines.isEmpty {
            lines.append("Rutinas:")
            for r in db.routines {
                let names = r.exerciseIds.compactMap { db.exercise($0)?.name }.joined(separator: ", ")
                lines.append("  • \(r.name)\((r.scheduledDay ?? "").isEmpty ? "" : " (\(r.scheduledDay!))"): \(names)")
            }
        }
        let recent = db.workouts.sorted { $0.date > $1.date }.prefix(5)
        if !recent.isEmpty {
            lines.append("Últimos entrenamientos:")
            for w in recent {
                let detail = w.ex.map { b -> String in
                    let sets = b.sets.map { "\(js($0.w))kg×\($0.reps)\(kinds[$0.kind] ?? "")" }.joined(separator: "/")
                    return "\(b.name): \(sets)"
                }
                lines.append("  • \(Dates.iso(w.date)) \(w.name): \(detail.joined(separator: " | "))")
            }
        }
        let g = db.goals
        if g.targetWeightKg != nil || g.targetBodyFatPct != nil {
            lines.append("Objetivos: peso \(js(g.targetWeightKg))kg, grasa \(js(g.targetBodyFatPct))%.")
        }
        return lines.joined(separator: "\n")
    }

    // Las viñetas y los títulos de Markdown, como texto que se lee bien.
    public static func tidy(_ text: String) -> String {
        text.components(separatedBy: "\n").map { line -> String in
            let body = line.drop { $0 == " " }, indent = String(repeating: " ", count: line.count - body.count)
            if body.hasPrefix("* ") || body.hasPrefix("- ") { return indent + "• " + body.dropFirst(2) }
            if body.hasPrefix("#") {
                let title = body.drop { $0 == "#" }
                if title.hasPrefix(" ") { return "**\(title.dropFirst().replacingOccurrences(of: "**", with: ""))**" }
            }
            return line
        }.joined(separator: "\n")
    }

    // Por qué no respondió, en una línea.
    public static func error(status: Int?, message: String) -> String {
        let clean = message.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let low = clean.lowercased()
        if status == 401 || status == 403 || low.hasPrefix("sin sesión") { return "Tu sesión venció. Cerrá sesión y volvé a entrar, y probá de nuevo." }
        if status == 404 { return "El coach no está instalado en el servidor (falta la función \"ai-chat\" en Supabase)." }
        if low.contains("gemini_api_key") || low.contains("secret") {
            return "El coach todavía no tiene su clave: falta el secreto GEMINI_API_KEY en Supabase (Edge Functions, Secrets)."
        }
        if let status {
            let detail = clean == "Error \(status)" ? "" : ": " + String(clean.prefix(260))
            return "El coach respondió con un error (\(status)\(detail)). Probá de nuevo en un rato."
        }
        return "No pude conectar con el coach. Revisá tu internet y probá de nuevo."
    }
}
