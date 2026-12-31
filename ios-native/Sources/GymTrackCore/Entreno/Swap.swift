// "La máquina está ocupada": ejercicios que trabajan los mismos músculos, según
// los porcentajes de cada uno (igual que js/core/swap.js), y el cambio en sí.
import Foundation

public enum Swap {
    // Cuánto se parecen dos ejercicios por sus músculos: 0 nada, 1 iguales.
    public static func overlap(_ a: [String: Double]?, _ b: [String: Double]?) -> Double {
        guard let a, let b else { return 0 }
        return a.reduce(0) { $0 + min($1.value, b[$1.key] ?? 0) }
    }
    public struct Match: Hashable, Identifiable, Sendable {
        public var exercise: Exercise, match: Double
        public var id: Int { exercise.id }
        public var percent: Int { Int((match * 100).rounded()) }
    }
    // Los más parecidos primero; a parecido casi igual, los que más hiciste.
    // skip: los que ya están en el entreno.
    public static func similar(to ex: Exercise, in all: [Exercise], skip: Set<Int> = [], uses: [Int: Int] = [:], limit: Int = 10,
                               shares: (Exercise) -> [String: Double]?) -> [Match] {
        guard let mine = shares(ex) else { return [] }
        let found = all.filter { $0.id != ex.id && !skip.contains($0.id) && $0.type == ex.type }
            .map { Match(exercise: $0, match: overlap(mine, shares($0))) }.filter { $0.match >= 0.5 }
        return Array(found.sorted { a, b in
            let x = (a.match * 10).rounded(), y = (b.match * 10).rounded()
            if x != y { return x > y }
            let u = uses[a.id] ?? 0, v = uses[b.id] ?? 0
            if u != v { return u > v }
            return a.match != b.match ? a.match > b.match : a.exercise.name < b.exercise.name
        }.prefix(limit))
    }
}

public extension WorkoutDraft {
    // El mismo ejercicio con otro: quedan las series y su meta de reps o segundos.
    // El peso es el del nuevo, de su vez anterior.
    private static func fresh(_ sets: [DraftSet], last: [SetRecord]?) -> [DraftSet] {
        let work = (last ?? []).filter { !$0.isWarmup }
        return sets.filter { $0.kind != .warmup }.enumerated().map { i, s in
            var s = s
            s.w = (work[safe: i] ?? work.last).flatMap { $0.w > 0 ? $0.w : nil }
            s.target?.w = nil
            if s.target == DraftTarget() { s.target = nil }
            s.recordShown = nil
            return s
        }
    }
    // Todo el bloque pasa al ejercicio nuevo, también lo hecho (se había elegido mal).
    // Si se anota distinto (peso o segundos), las series quedan vacías.
    mutating func replace(_ id: UUID, with ex: Exercise, last: [SetRecord]? = nil) {
        guard let i = blocks.firstIndex(where: { $0.id == id }) else { return }
        let same = blocks[i].type == ex.type, old = blocks[i].sets
        blocks[i].exercise = ex
        blocks[i].planInfo = nil
        if same {
            blocks[i].sets = old.filter(\.done) + Self.fresh(old.filter { !$0.done }, last: last)
        } else { blocks[i].sets = old.filter { $0.kind != .warmup }.map { _ in DraftSet() } }
        if blocks[i].sets.isEmpty { blocks[i].sets = [DraftSet()] }
        if find(currentId) == nil { currentId = nil }
    }
    // Lo hecho se queda con su ejercicio y las series que faltaban siguen con el nuevo.
    mutating func split(_ id: UUID, with ex: Exercise, last: [SetRecord]? = nil) {
        guard let i = blocks.firstIndex(where: { $0.id == id }), blocks[i].doneCount > 0 else { replace(id, with: ex, last: last); return }
        let left = blocks[i].sets.filter { !$0.done && $0.kind != .warmup }
        var sets = blocks[i].type == ex.type ? Self.fresh(left, last: last) : left.map { _ in DraftSet() }
        if sets.isEmpty { sets = Self.fresh([DraftSet()], last: last) }
        blocks[i].sets.removeAll { !$0.done }
        blocks.insert(DraftBlock(exercise: ex, sets: sets), at: i + 1)
        currentId = sets[0].id
    }
}
