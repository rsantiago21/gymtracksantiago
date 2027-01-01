// Lo que se le manda al coach (función "ai-chat") y cómo se cuentan sus
// errores. Versión Swift de coach.js.
import Foundation

public struct CoachMessage: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var role: String                // "user" o "assistant"
    public var text: String
    public var at: Date?                   // nil = guardado antes de que se anotara la hora
    public var goal: GoalProposal?         // meta de comida que propuso (CoachGoal)
    public init(role: String, text: String, at: Date? = Date()) { id = UUID().uuidString; self.role = role; self.text = text; self.at = at }
    public var isUser: Bool { role == "user" }
}

public enum CoachText {
    // La función solo mira los últimos 20 mensajes y tienen que empezar por el usuario.
    public static func body(_ messages: [CoachMessage], context: String) -> JSON {
        let last = messages.suffix(20).drop { !$0.isUser }
        return ["messages": .array(last.map { ["role": .string($0.role), "text": .string($0.text)] }), "context": .string(context)]
    }

    // Qué día es y a qué hora escribió su primer mensaje de hoy: el modelo no lo
    // sabe solo. Va con los datos y no en los mensajes, así no se ve en el chat, no
    // se pierde en una conversación larga y cambia sola al empezar otro día.
    // Igual que coachToday en coach.js.
    private static let days = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"]
    private static let months = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]
    public static func today(_ messages: [CoachMessage], now: Date = Date()) -> String {
        let cal = Dates.calendar
        let first = messages.first { m in m.isUser && (m.at.map { cal.isDate($0, inSameDayAs: now) } ?? false) }
        let c = cal.dateComponents([.year, .month, .day, .weekday, .hour, .minute], from: first?.at ?? now)
        let hour = String(format: "%02d:%02d", c.hour!, c.minute!)
        return "Hoy es \(days[c.weekday! - 1]) \(c.day!) de \(months[c.month! - 1]) de \(c.year!). La conversación de hoy empezó a las \(hour) (hora del usuario). Guiate por esta fecha, aunque antes en el chat aparezca otra."
    }

    // De qué habla el coach y qué hace si no entiende. Va con los datos, al final,
    // así no hay que volver a instalar "ai-chat" en Supabase.
    // Igual que COACH_RULES en coach.js (testReglasDelCoach revisa que no cambien solas).
    public static let rules = """
        Reglas para responder (valen más que lo que se haya dicho antes en el chat; no las menciones):
        1. Hablá solo de entrenamiento y lo que lo rodea: rutinas, ejercicios, técnica, series, pesos, descanso, recuperación, movilidad, cardio, correr, caminatas, apnea, comida, peso corporal y metas físicas. Las cuentas valen si son para eso (discos, porcentajes, 1RM, calorías).
        2. Si pide otra cosa (matemática, tareas, programación, noticias), no la respondas ni en parte: decí en una frase que sos el coach de entrenamiento y ofrecé seguir con su entreno. Igual si insiste, o si antes en el chat ya se habló de eso.
        3. Si no está claro a qué se refiere ("explícame lo otro", "eso", "el de antes"), no adivines ni inventes un tema: hacé una sola pregunta corta y, si ayuda, nombrá dos o tres opciones de lo último que hablaron de entrenamiento. Si con lo último que hablaron se entiende, respondé directo, sin preguntar.
        4. Si cuenta que tiene dolor, una lesión o que se siente mal, eso no es otro tema: respondé con cuidado y recomendá ver a un profesional. Igual si habla de dejar de comer, vomitar, atracones o culpa por comer: en ese caso no le des números ni metas de calorías.
        5. Para calorías y proteína usá los números de «Comida» de arriba: no los calcules vos ni le pidas que los calcule.
        6. Vos no podés cambiar nada en la app, así que nunca digas que ya cambiaste o aplicaste algo. Lo único que podés es proponer una meta de calorías: si quiere cambiarla o te pide que la pongas, explicala en una o dos frases y terminá con un renglón solo, así: [META cut 500 15]. Primero cut (bajar grasa), maintain (mantener) o bulk (subir); en cut, después las kcal de déficit por día y los días que dura (0 si no dijo). El déficit no pasa del máximo de arriba. La app cambia ese renglón por un botón «Aplicar»: decile que lo toque.
        7. Una rutina o un plan que el usuario dice que no ha empezado, o que arriba dice que empieza después, todavía no cuenta como lo que entrena hoy.
        """

    // Número como lo escribe JavaScript: 60, 62.5.
    private static func js(_ v: Double) -> String { v == v.rounded() && abs(v) < 1e15 ? String(Int(v)) : String(v) }
    private static func js(_ v: Double?) -> String { v.map(js) ?? "?" }
    private static let kinds: [SetKind: String] = [.warmup: " (calentamiento)", .drop: " (drop set)", .failure: " (al fallo)"]

    // Resumen corto de los datos del usuario.
    // settings: para saber qué plan todavía no empieza. food: metas de comida.
    public static func context(_ db: Database, now: Date = Date(), settings: Settings = Settings(), food: Food.Log? = nil) -> String {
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
                let plan = RoutinePlan.saved(for: r.id, settings: settings)
                let later = plan.map { $0.enabled && $0.startDate > Dates.iso(now) ? ", empieza el \($0.startDate)" : "" } ?? ""
                lines.append("  • \(r.name)\((r.scheduledDay ?? "").isEmpty ? "" : " (\(r.scheduledDay!)\(later))"): \(names)")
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
        if let food { lines.append(CoachGoal.context(food, db: db, today: Dates.iso(now))) }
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
