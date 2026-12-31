// Corregir un entreno guardado (js/features/workout-fix.js): qué se cambió y
// qué filas de Supabase hay que tocar. Lo que no se toca queda idéntico.
import Foundation

public struct WorkoutFix: Hashable, Sendable {
    public struct Row: Hashable, Identifiable, Sendable {
        public var id = UUID()
        public var set: SetRecord
        public let origin: Int?            // qué serie era, o nil si se agregó
    }
    public struct Block: Hashable, Identifiable, Sendable {
        public let id: Int
        public let was: WorkoutBlock
        public var rows: [Row]
        // Con qué campos se corrige: una serie anotada en segundos, en segundos.
        public var type: String {
            if was.type == "cardio" || was.type == "time" { return was.type }
            return !was.sets.isEmpty && was.sets.allSatisfy { ($0.durationSec ?? 0) > 0 && $0.reps == 0 } ? "time" : was.type
        }
        public var labels: [String] {
            var n = 0
            return rows.map { r in if r.set.kind != .warmup { n += 1 }; return r.set.kind.short.isEmpty ? "\(n)" : r.set.kind.short }
        }
    }
    public var blocks: [Block]
    public init(_ w: Workout) {
        blocks = w.ex.enumerated().map { i, b in Block(id: i, was: b, rows: b.sets.enumerated().map { Row(set: $1, origin: $0) }) }
    }

    // Arranca igual a la última, que es lo que casi siempre faltó anotar.
    public mutating func add(to block: Int) {
        guard let i = blocks.firstIndex(where: { $0.id == block }) else { return }
        var s = blocks[i].rows.last?.set ?? blocks[i].was.sets.last ?? SetRecord()
        s.note = ""; s.kind = .normal
        blocks[i].rows.append(Row(set: s, origin: nil))
    }
    public mutating func remove(_ id: UUID) { for i in blocks.indices { blocks[i].rows.removeAll { $0.id == id } } }
    public mutating func update(_ id: UUID, _ f: (inout SetRecord) -> Void) {
        for i in blocks.indices { if let j = blocks[i].rows.firstIndex(where: { $0.id == id }) { f(&blocks[i].rows[j].set) } }
    }

    // Las series que quedan. La nota del ejercicio viaja en la primera: si se quita esa, pasa a la que sigue.
    private func kept(_ b: Block) -> [Row] {
        var rows = b.rows.filter { $0.set.w > 0 || $0.set.reps > 0 || ($0.set.durationSec ?? 0) > 0 || ($0.set.distanceKm ?? 0) > 0 }
        if let note = b.was.sets.first?.note, !note.isEmpty, !rows.isEmpty, !rows.contains(where: { $0.set.note == note }) { rows[0].set.note = note }
        return rows
    }
    public var result: [WorkoutBlock] {
        blocks.compactMap { b in
            var out = b.was
            out.sets = kept(b).map(\.set)
            return out.sets.isEmpty ? nil : out
        }
    }
    public var changed: Bool { result != blocks.map(\.was) }

    public struct Change: Hashable, Sendable { public var id: Int, set: SetRecord, number: Int }
    public struct Add: Hashable, Sendable { public var exerciseId: Int, set: SetRecord, number: Int }
    public struct Plan: Hashable, Sendable { public var changes: [Change] = [], adds: [Add] = [], deletes: [Int] = [] }
    // ids: el número de fila de cada serie, por ejercicio y en su orden.
    public func plan(ids: [[Int]]) -> Plan {
        var p = Plan()
        for (b, row) in zip(blocks, ids) {
            let rows = kept(b), used = Set(rows.compactMap(\.origin))
            for (i, r) in rows.enumerated() {
                if let o = r.origin, row.indices.contains(o) {
                    if r.set != b.was.sets[o] || o != i { p.changes.append(.init(id: row[o], set: r.set, number: i + 1)) }
                } else if let e = b.was.exerciseId { p.adds.append(.init(exerciseId: e, set: r.set, number: i + 1)) }
            }
            p.deletes += row.enumerated().filter { !used.contains($0.offset) }.map(\.element)
        }
        return p
    }
}
