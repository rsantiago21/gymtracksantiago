// Los ejercicios de CrossFit con sus porcentajes por músculo. Versión Swift de
// crossfit-moves.js: los datos salen de ahí (RoutineTextData, scripts/crossfit.mjs).
// Si uno no está en el catálogo, la app lo crea en la cuenta al usarlo en una rutina.
import Foundation

public struct CrossfitMove: Hashable, Sendable {
    public struct Share: Hashable, Sendable { public let zone: String, text: String, role: String, percent: Double }
    public let name: String, type: String, group: String, radar: String
    public let pattern: String, equipment: String, focus: String
    public let anatomy: [Share]
    let also: [String], how: [String], img: String, muscles: String

    public static let all: [CrossfitMove] = RoutineTextData.moves.split(separator: "\n").map { line in
        let p = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        return CrossfitMove(
            name: p[0], type: p[1], group: p[2], radar: p[3], pattern: p[4], equipment: p[5], focus: p[6],
            anatomy: p[7].split(separator: ";").map { a in
                let x = a.split(separator: ":").map(String.init)
                return Share(zone: x[0], text: x[1], role: x[2], percent: Double(x[3])!)
            },
            also: p[8].split(separator: ",").map(String.init), how: p[9].split(separator: ";").map(String.init), img: p[10], muscles: p[11])
    }
    private static let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.name.lowercased(), $0) })
    public static func named(_ name: String) -> CrossfitMove? { byName[name.trimmingCharacters(in: .whitespaces).lowercased()] }

    // Como ejercicio, con sus músculos y su ficha. Sin guardar todavía lleva un id negativo.
    public var draft: Exercise {
        Exercise(id: -1 - (Self.all.firstIndex(of: self) ?? 0), name: name, muscleGroup: group, radarGroup: radar, type: type)
    }
    public func rows(_ id: Int) -> [AnatomyRow] { anatomy.map { AnatomyRow(exerciseId: id, muscleText: $0.text, zoneId: $0.zone, role: $0.role, percent: $0.percent) } }
    public func meta(_ id: Int) -> ExerciseMeta { ExerciseMeta(exerciseId: id, movementPattern: pattern, equipment: equipment, focus: focus) }

    // ---------- Cómo se hace ----------
    static func bare(_ n: String) -> String {
        n.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
    var guideKey: String { "cf_" + ExerciseGuide.norm(Self.bare(name)).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "_") }
    private static let guides = Dictionary(uniqueKeysWithValues: all.map { m in
        (m.guideKey, (guide: ExerciseGuide(m.guideKey, bare(m.name), m.img, m.muscles, [], [], m.how), move: m))
    })
    public static func guide(name: String) -> ExerciseGuide? { named(name).flatMap { guides[$0.guideKey]?.guide } }
    static func guide(key: String) -> ExerciseGuide? { guides[key]?.guide }
    static func anatomy(key: String) -> [String: Double]? { guides[key].map { g in Dictionary(uniqueKeysWithValues: g.move.anatomy.map { ($0.zone, $0.percent) }) } }
}
