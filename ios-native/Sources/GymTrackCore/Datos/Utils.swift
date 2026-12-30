// Ayudas de js/core/utils.js: unidades, fechas y números.
import Foundation

public struct Units: Hashable, Sendable {
    public static let lbPerKg = 2.20462
    public var label: String               // "kg" o "lb"
    public init(_ label: String) { self.label = label }
    public var isLb: Bool { label == "lb" }
    static func round(_ v: Double, _ d: Int) -> Double { let k = pow(10, Double(d)); return (v * k).rounded() / k }
    // kg guardados → número en la unidad que se ve (1 decimal).
    public func display(_ kg: Double) -> Double { Units.round(isLb ? kg * Units.lbPerKg : kg, 1) }
    // Lo que se escribió → kg para guardar.
    public func toKg(_ v: Double) -> Double { isLb ? Units.round(v / Units.lbPerKg, 2) : v }
    // "62,5" (sin unidad) y "62,5 kg".
    public func text(_ kg: Double) -> String { Num.text(display(kg)) }
    public func full(_ kg: Double) -> String { "\(text(kg)) \(label)" }
}

public enum Num {
    // Número como lo escribe la gente: "62,5" o "62.5".
    public static func parse(_ s: String) -> Double? {
        let t = s.replacingOccurrences(of: ",", with: ".").filter { $0.isNumber || $0 == "." || $0 == "-" }
        return t.isEmpty ? nil : Double(t)
    }
    // Con coma y sin decimales de más.
    public static func text(_ v: Double, max decimals: Int = 1) -> String {
        let r = Units.round(v, decimals)
        if r == r.rounded(), abs(r) < 9e15 { return String(Int(r)) }
        var s = String(format: "%.\(decimals)f", r)
        while s.hasSuffix("0") { s.removeLast() }
        return s.replacingOccurrences(of: ".", with: ",")
    }
    // Miles separados como en es-CR: 12 500.
    public static func grouped(_ v: Double) -> String {
        guard v.isFinite, abs(v) < 9e15 else { return text(v, max: 0) }
        let n = Int(v.rounded()), digits = String(abs(n))
        var out = ""
        for (i, c) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append("\u{00a0}") }
            out.append(c)
        }
        return (n < 0 ? "-" : "") + out
    }
}

// Fechas. Todo en la zona del teléfono, como en la web.
public enum Dates {
    public static let locale = Locale(identifier: "es_CR")
    public static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.firstWeekday = 2; c.locale = locale; return c }
    public static let dayKeys = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    public static let weekKeys = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    public static func dayLabel(_ key: String?) -> String {
        ["monday": "Lunes", "tuesday": "Martes", "wednesday": "Miércoles", "thursday": "Jueves",
         "friday": "Viernes", "saturday": "Sábado", "sunday": "Domingo"][key ?? ""] ?? ""
    }
    public static func dayKey(_ d: Date = Date()) -> String { dayKeys[calendar.component(.weekday, from: d) - 1] }

    // "AAAA-MM-DD" local.
    public static func iso(_ d: Date = Date()) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    // Mediodía de ese día (así nunca cambia de día por la zona horaria).
    public static func day(_ iso: String) -> Date? {
        let p = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }
    public static func startOfDay(_ d: Date) -> Date { calendar.startOfDay(for: d) }
    public static func addDays(_ d: Date, _ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: d)! }
    // Lunes de esa semana, a las 0:00.
    public static func startOfWeek(_ d: Date = Date()) -> Date {
        let wd = calendar.component(.weekday, from: d)          // 1 = domingo
        return addDays(startOfDay(d), wd == 1 ? -6 : 2 - wd)
    }
    // Últimos n días, con hoy: [inicio del primero, fin de hoy].
    public static func lastDays(_ n: Int, now: Date = Date()) -> ClosedRange<Date> {
        addDays(startOfDay(now), -(n - 1))...addDays(startOfDay(now), 1).addingTimeInterval(-0.001)
    }
    // Días enteros de 24 h entre dos fechas (daysBetween de la web).
    public static func daysBetween(_ a: Date, _ b: Date) -> Int { Int(floor(b.timeIntervalSince(a) / 86400)) }

    private static func f(_ format: String) -> DateFormatter {
        let f = DateFormatter(); f.locale = locale; f.dateFormat = format; return f
    }
    private static let fShort = f("dd/MM"), fLong = f("dd MMM yyyy"), fWeek = f("EEE d"), fWeekMonth = f("EEE d MMM"), fMonth = f("LLLL yyyy"), fHour = f("h:mm")
    public static func short(_ d: Date) -> String { fShort.string(from: d) }                 // 30/12
    public static func long(_ d: Date) -> String { fLong.string(from: d).replacingOccurrences(of: ".", with: "") }   // 30 dic 2026
    public static func weekDay(_ d: Date) -> String { fWeek.string(from: d).replacingOccurrences(of: ".", with: "") } // mié 30
    public static func weekDayMonth(_ d: Date) -> String { fWeekMonth.string(from: d).replacingOccurrences(of: ".", with: "") }
    public static func month(_ d: Date) -> String { fMonth.string(from: d) }
    public static func hour(_ d: Date) -> String { fHour.string(from: d) + (calendar.component(.hour, from: d) < 12 ? " am" : " pm") }

    // "hoy", "ayer", "hace 3 días", "hace 2 semanas"...
    public static func ago(_ d: Date, now: Date = Date()) -> String {
        let n = calendar.dateComponents([.day], from: startOfDay(d), to: startOfDay(now)).day ?? 0
        if n <= 0 { return "hoy" }
        if n == 1 { return "ayer" }
        if n < 14 { return "hace \(n) días" }
        if n < 60 { return "hace \(Int((Double(n) / 7).rounded())) semanas" }
        return "hace \(Int((Double(n) / 30).rounded())) meses"
    }

    // Fechas de Supabase ("2026-12-29T15:00:00.123456+00:00") y de la web ("...Z").
    private static let plain: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()
    private static let millis: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    public static func parse(_ s: String) -> Date? {
        var t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "T")
        if t.count == 10 { return day(t) }
        var fraction = 0.0
        if let dot = t.firstIndex(of: ".") {
            var end = t.index(after: dot)
            while end < t.endIndex, t[end].isNumber { end = t.index(after: end) }
            fraction = Double("0" + t[dot..<end]) ?? 0
            t.removeSubrange(dot..<end)
        }
        if !t.hasSuffix("Z") && !t.contains("+") && t.filter({ $0 == "-" }).count < 3 { t += "Z" }
        if t.hasSuffix("+00") { t += ":00" }
        return plain.date(from: t)?.addingTimeInterval(fraction)
    }
    // Igual que toISOString() de JavaScript.
    public static func isoString(_ d: Date) -> String { millis.string(from: d) }
}

// Búsqueda sin tildes ni mayúsculas.
public func searchKey(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es")).lowercased()
        .trimmingCharacters(in: .whitespaces)
}

public extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

// Buscar ejercicios como en la web (findExerciseByName, activeExercises).
public struct ExerciseIndex: Sendable {
    public let byId: [Int: Exercise]
    private let byName: [String: [Exercise]]
    private let archived: Set<Int>
    public init(_ exercises: [Exercise], archived: Set<Int>) {
        byId = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        byName = Dictionary(grouping: exercises) { $0.name.lowercased() }
        self.archived = archived
    }
    // Si hay dos con el mismo nombre, el propio y sin archivar.
    public func find(_ name: String) -> Exercise? {
        let all = byName[name.lowercased()] ?? []
        let active = all.filter { !archived.contains($0.id) }
        let pool = active.isEmpty ? all : active
        return pool.first { $0.userId != nil } ?? pool.first
    }
    public func isArchived(_ id: Int) -> Bool { archived.contains(id) }
}
