// Reconoce cada ejercicio por palabras de su nombre: nombre corto, cómo se
// hace y qué músculos usa. Versión Swift de exercise-guide.js.
import Foundation

public struct ExerciseGuide: Sendable, Identifiable {
    public let key: String, name: String, img: String, muscles: String
    let m: [[String]], no: [String]
    public let how: [String]
    public var id: String { key }
    init(_ key: String, _ name: String, _ img: String, _ muscles: String, _ m: [[String]], _ no: [String], _ how: [String]) {
        self.key = key; self.name = name; self.img = img; self.muscles = muscles
        self.m = m.map { $0.map { " " + ExerciseGuide.norm($0).trimmingCharacters(in: .whitespaces) } }
        self.no = no.map { " " + ExerciseGuide.norm($0).trimmingCharacters(in: .whitespaces) }
        self.how = how
    }

    public static let all: [ExerciseGuide] = GuideData.all
    static let byKey = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0) })
    public static func guide(key: String) -> ExerciseGuide? { byKey[key] ?? CrossfitMove.guide(key: key) }
    // Reparto de referencia: zona → parte (suma 100).
    public var anatomy: [String: Double]? { GuideData.anatomy[key] ?? CrossfitMove.anatomy(key: key) }

    // " press de banca ": minúsculas, sin tildes, solo letras y números.
    public static func norm(_ s: String) -> String {
        var out = " "
        for u in s.decomposedStringWithCanonicalMapping.lowercased().unicodeScalars {
            if (u.value >= 0x300 && u.value <= 0x36F) { continue }
            if (u.value >= 97 && u.value <= 122) || (u.value >= 48 && u.value <= 57) { out.unicodeScalars.append(u) }
            else if !out.hasSuffix(" ") { out.append(" ") }
        }
        if !out.hasSuffix(" ") { out.append(" ") }
        return out
    }
    private func score(_ n: String) -> Int {
        if no.contains(where: n.contains) { return 0 }
        var s = 0
        for group in m {
            guard let hit = group.first(where: n.contains) else { return 0 }
            s += 10 + hit.count - 1
        }
        return s
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: ExerciseGuide?] = [:]
    public static func match(_ name: String) -> ExerciseGuide? {
        if let g = CrossfitMove.guide(name: name) { return g }          // los de CrossFit, por su nombre completo
        let n = norm(name)
        lock.lock(); defer { lock.unlock() }
        if let c = cache[n] { return c }
        var best: ExerciseGuide?, top = 0
        // Un estiramiento no es el ejercicio de ese músculo, y no tiene dibujo.
        if !n.hasPrefix(" estir"), !n.hasPrefix(" stretch") { for g in all { let s = g.score(n); if s > top { best = g; top = s } } }
        cache[n] = .some(best)
        return best
    }
}

public extension Settings {
    // Guía de un ejercicio, respetando la que se eligió a mano. nil si no hay.
    func guide(for ex: Exercise) -> ExerciseGuide? {
        let chosen = raw["exerciseGuide"][String(ex.id)].string
        if chosen == "none" { return nil }
        if let chosen, let g = ExerciseGuide.guide(key: chosen) { return g }
        return ExerciseGuide.match(ex.name)
    }
    // Nombre corto para mostrar: el propio, el del catálogo si ya es corto, o el de la guía.
    func displayName(_ ex: Exercise) -> String {
        if let alias = raw["exerciseAliases"][String(ex.id)].string, !alias.isEmpty { return alias }
        var clean = ex.name.replacingOccurrences(of: #"\s*\([^)]*\)\s*"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        if clean.isEmpty { clean = ex.name }
        if clean.count <= 24 { return clean }
        return guide(for: ex)?.name ?? clean
    }
    // El nombre original, solo si dice algo distinto al corto.
    func technicalName(_ ex: Exercise) -> String {
        ExerciseGuide.norm(displayName(ex)) == ExerciseGuide.norm(ex.name) ? "" : ex.name
    }
    // Para buscar: usar con ExerciseGuide.norm(lo escrito).
    func searchText(_ ex: Exercise) -> String {
        ExerciseGuide.norm([ex.name, displayName(ex), guide(for: ex)?.name ?? ""].joined(separator: " "))
    }
}
