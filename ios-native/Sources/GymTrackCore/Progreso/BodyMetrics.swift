// Fórmulas del cuerpo. Versión Swift de js/core/body-metrics.js.
// Todas devuelven nil si falta algún dato.
import Foundation

public enum BodyMetrics {
    // Como toFixed() de JavaScript: redondea el valor exacto y los empates van hacia afuera.
    public static func fixed(_ v: Double, _ decimals: Int) -> Double {
        guard v.isFinite else { return v }
        let k = pow(10, Double(decimals)), a = abs(v), x = a * k
        if (-x).addingProduct(a, k) == 0, x - x.rounded(.down) == 0.5 { return (x.rounded(.down) + 1) / k * (v < 0 ? -1 : 1) }
        return Double(String(format: "%.\(decimals)f", v)) ?? v
    }
    private static func ok(_ v: Double?) -> Double? { v.flatMap { $0.isFinite && $0 != 0 ? $0 : nil } }

    // ---------- IMC ----------
    public static func bmi(kg: Double?, heightCm: Double?) -> Double? {
        guard let w = ok(kg), let c = ok(heightCm) else { return nil }
        let h = c / 100
        return fixed(w / (h * h), 1)
    }
    public static func bmiCategory(_ bmi: Double?) -> String {
        guard let b = bmi else { return "" }
        if b < 18.5 { return "Bajo peso" }
        if b < 25 { return "Normal" }
        if b < 30 { return "Sobrepeso" }
        if b < 35 { return "Obesidad I" }
        if b < 40 { return "Obesidad II" }
        return "Obesidad III"
    }
    // Quien entrena mucho pesa más por músculo: los límites suben.
    public static func bmiCategory(_ bmi: Double?, activity: String?) -> String {
        guard let b = bmi else { return "" }
        let active = activity == "active" || activity == "very_active"
        if b < 18.5 { return "Bajo peso" }
        if b < (active ? 28.2 : 25) { return "Normal" }
        if b < (active ? 33.7 : 30) { return "Sobrepeso" }
        if b < 40 { return "Obesidad" }
        return "Obesidad severa"
    }

    // ---------- TMI (masa triponderal) ----------
    public static func tmi(kg: Double?, heightCm: Double?) -> Double? {
        guard let w = ok(kg), let c = ok(heightCm) else { return nil }
        let h = c / 100
        return fixed(w / (h * h * h), 2)
    }
    public static func tmiCategory(_ tmi: Double?) -> String {
        guard let t = tmi else { return "" }
        if t < 12.5 { return "Bajo" }
        if t < 15.5 { return "Normal" }
        if t < 17.5 { return "Sobrepeso" }
        return "Obesidad"
    }

    // ---------- Peso ideal (Devine, 1974) ----------
    public static func idealWeight(heightCm: Double?, sex: String?) -> Double? {
        guard let h = ok(heightCm), let s = sex, !s.isEmpty else { return nil }
        return fixed((s == "m" ? 50 : 45.5) + 2.3 * ((h - 152.4) / 2.54), 1)
    }

    // ---------- Kcal en reposo (Mifflin-St Jeor) y con actividad ----------
    public static func bmr(kg: Double?, heightCm: Double?, age: Int?, sex: String?) -> Double? {
        guard let w = ok(kg), let h = ok(heightCm), let age, let s = sex, !s.isEmpty else { return nil }
        let base = 10 * w + 6.25 * h - 5 * Double(age)
        return (base + (s == "m" ? 5 : -161) + 0.5).rounded(.down)      // Math.round
    }
    public static let activities: [(id: String, label: String, factor: Double, detail: String)] = [
        ("sedentary", "Sedentario", 1.2, "0 días/sem"), ("light", "Ligero", 1.375, "1-3 días/sem"), ("moderate", "Moderado", 1.55, "3-5 días/sem"),
        ("active", "Activo", 1.725, "6-7 días/sem"), ("very_active", "Muy activo", 1.9, "2x día"),
    ]
    public static func tdee(bmr: Double?, activity: String?) -> Double? {
        guard let b = ok(bmr), let f = activities.first(where: { $0.id == activity })?.factor else { return nil }
        return (b * f + 0.5).rounded(.down)
    }

    // ---------- % de grasa US Navy (cuello, cintura, altura; en mujeres también cadera) ----------
    public static func navyFat(sex: String?, heightCm: Double?, neck: Double?, waist: Double?, hips: Double?) -> Double? {
        guard let s = sex, !s.isEmpty, let h = ok(heightCm), let n = ok(neck), let w = ok(waist) else { return nil }
        let v: Double
        if s == "m" { v = 86.010 * log10(w - n) - 70.041 * log10(h) + 36.76 }
        else {
            guard let c = ok(hips) else { return nil }
            v = 163.205 * log10(w + c - n) - 97.684 * log10(h) - 78.387
        }
        return v.isFinite && v > 0 ? fixed(v, 1) : nil
    }

    // ---------- Edad ----------
    public static func age(_ birthdate: String?, now: Date = Date()) -> Int? {
        guard let b = birthdate.flatMap(Dates.day) else { return nil }
        return Dates.calendar.dateComponents([.year], from: Dates.startOfDay(b), to: now).year
    }

    // ---------- Riesgo por cintura (OMS) ----------
    public static func waistRisk(_ waistCm: Double?, sex: String?) -> String? {
        guard let w = ok(waistCm), let s = sex, !s.isEmpty else { return nil }
        let (high, moderate): (Double, Double) = s == "m" ? (102, 94) : (88, 80)
        return w >= high ? "high" : w >= moderate ? "moderate" : "low"
    }
    public static func waistRiskLabel(_ risk: String?) -> String {
        ["low": "Sin riesgo", "moderate": "Riesgo aumentado", "high": "Riesgo alto"][risk ?? ""] ?? ""
    }
}
