// El entreno en curso: qué ejercicios, qué series y cómo va el reloj.
// Todo son funciones sin pantalla, con las mismas reglas que
// js/features/workout (index.js, draft.js, history-hints.js, gym-dock.js).
import Foundation

public struct DraftSet: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var w: Double?                  // kg; nil = sin escribir
    public var reps: Int?
    public var sec: Int?                   // segundos (en cardio se muestra en minutos)
    public var km: Double?
    public var kind: SetKind = .normal
    public var done = false
    public var target: DraftTarget?
    public var recordShown: String?        // para no celebrar dos veces la misma serie
    public init(w: Double? = nil, reps: Int? = nil, sec: Int? = nil, km: Double? = nil, kind: SetKind = .normal, done: Bool = false, target: DraftTarget? = nil) {
        self.w = w; self.reps = reps; self.sec = sec; self.km = km; self.kind = kind; self.done = done; self.target = target
    }
    public init(_ s: SetRecord) {
        self.init(w: s.w > 0 ? s.w : nil, reps: s.reps > 0 ? s.reps : nil, sec: (s.durationSec ?? 0) > 0 ? s.durationSec : nil,
                  km: (s.distanceKm ?? 0) > 0 ? s.distanceKm : nil, kind: s.kind)
    }
}

public struct DraftBlock: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var exercise: Exercise
    public var notes = ""
    public var sets: [DraftSet]
    public var planInfo: String?           // texto del plan por ciclos
    public init(exercise: Exercise, sets: [DraftSet] = [DraftSet()], planInfo: String? = nil) { self.exercise = exercise; self.sets = sets; self.planInfo = planInfo }

    public var type: String { exercise.type }
    public var doneCount: Int { sets.filter(\.done).count }
    public var isDone: Bool { !sets.isEmpty && sets.allSatisfy(\.done) }
    // "C", "D", "F" o el número (los calentamientos no cuentan).
    public var labels: [String] {
        var n = 0
        return sets.map { s in
            if s.kind != .warmup { n += 1 }
            return s.kind.short.isEmpty ? String(n) : s.kind.short
        }
    }

    // Bloque nuevo. last: series de la última vez; planned: lo que pide la rutina.
    public static func make(_ ex: Exercise, last: [SetRecord]?, planned: PlannedExercise? = nil, prefill: Bool = true) -> DraftBlock {
        if let info = planned?.planInfo, let t = planned?.targets, !t.isEmpty {
            return DraftBlock(exercise: ex, sets: t.map { DraftSet(target: $0) }, planInfo: info)
        }
        // Cardio con minutos por semana: una fila vacía y arriba lo que toca.
        if let info = planned?.planInfo { return DraftBlock(exercise: ex, planInfo: info) }
        let base = prefill ? last ?? [] : []
        if let planned {
            let work = base.filter { !$0.isWarmup }, target = planned.targets?.first ?? DraftTarget()
            let n = planned.sets ?? (work.isEmpty ? 1 : work.count)
            return DraftBlock(exercise: ex, sets: (0..<n).map { i in
                guard let s = work[safe: i] ?? work.last else { return DraftSet(target: target) }
                // El peso sale de la vez anterior; las reps quedan vacías con la meta en gris.
                var d = DraftSet(s)
                if target.reps != nil { d.reps = nil }
                if target.sec != nil { d.sec = nil }
                d.kind = work[safe: i]?.kind ?? .normal
                d.target = target
                return d
            })
        }
        return DraftBlock(exercise: ex, sets: base.isEmpty ? [DraftSet()] : base.map { DraftSet($0) })
    }
}

// Lo de la vez anterior para las filas de un ejercicio.
public struct BlockHints: Hashable, Sendable {
    public var prev: [SetRecord?]          // una por fila
    public var date: Date?
    public var bump: Progression.Bump?
    public static let none = BlockHints(prev: [], date: nil, bump: nil)
    public func prev(_ i: Int) -> SetRecord? { prev[safe: i] ?? nil }

    public static func make(_ b: DraftBlock, workouts: [Workout], units: Units) -> BlockHints {
        guard let p = Progression.previous(b.exercise.name, workouts) else { return .none }
        // Sin sugerencia si manda el plan, o si la vez anterior no llegaste arriba del rango.
        let top = b.sets.first?.target.flatMap { $0.repsMax ?? $0.reps } ?? 0
        let reached = top == 0 || p.sets.filter { $0.kind != .warmup && $0.kind != .drop }.allSatisfy { $0.reps >= top }
        let bump = b.planInfo == nil && reached ? Progression.bump(p.sets, name: b.exercise.name, workouts: workouts, units: units, type: b.type) : nil
        return BlockHints(prev: Progression.match(p.sets, kinds: b.sets.map(\.kind)), date: p.date, bump: bump)
    }
}

public struct WorkoutDraft: Codable, Hashable, Sendable {
    public var name: String
    public var blocks: [DraftBlock] = []
    public var startedAt: Date
    public var pausedSeconds = 0.0
    public var pausedAt: Date?
    public var currentId: UUID?            // serie que se eligió a mano
    public var finishedAt: Date?           // se está guardando: hora que hace de llave
    public init(name: String, startedAt: Date = Date()) { self.name = name; self.startedAt = startedAt }

    // ---------- Reloj ----------
    public var isPaused: Bool { pausedAt != nil }
    public func elapsed(_ now: Date = Date()) -> Double { max(0, (pausedAt ?? now).timeIntervalSince(startedAt) - pausedSeconds) }
    // Fecha desde la que un reloj que corre solo muestra el tiempo sin las pausas.
    public var clockStart: Date { startedAt.addingTimeInterval(pausedSeconds) }
    public mutating func pause(_ now: Date = Date()) { if pausedAt == nil { pausedAt = now } }
    public mutating func resume(_ now: Date = Date()) {
        guard let p = pausedAt else { return }
        pausedSeconds += max(0, now.timeIntervalSince(p)); pausedAt = nil
    }

    // ---------- Buscar ----------
    public struct Spot: Hashable, Sendable { public var block: Int, set: Int }
    public func find(_ id: UUID?) -> Spot? {
        guard let id else { return nil }
        for (i, b) in blocks.enumerated() { if let j = b.sets.firstIndex(where: { $0.id == id }) { return Spot(block: i, set: j) } }
        return nil
    }
    // La serie que toca: la elegida si falta; si no, la primera sin marcar.
    public var current: Spot? {
        if let s = find(currentId), !blocks[s.block].sets[s.set].done { return s }
        for (i, b) in blocks.enumerated() { if let j = b.sets.firstIndex(where: { !$0.done }) { return Spot(block: i, set: j) } }
        return nil
    }
    // El próximo ejercicio con series pendientes después del actual.
    public var nextBlock: Int? {
        let from = current.map { $0.block + 1 } ?? 0
        return blocks.indices.first { $0 >= from && blocks[$0].sets.contains { !$0.done } }
    }
    public var totalSets: Int { blocks.reduce(0) { $0 + $1.sets.count } }
    public var doneSets: Int { blocks.reduce(0) { $0 + $1.doneCount } }

    public mutating func select(set id: UUID) { if let s = find(id), !blocks[s.block].sets[s.set].done { currentId = id } }
    // Tocar un ejercicio lo vuelve el actual, en su primera serie pendiente.
    public mutating func select(block id: UUID) {
        guard let b = blocks.first(where: { $0.id == id }) else { return }
        if let c = current, blocks[c.block].id == id { return }
        if let s = b.sets.first(where: { !$0.done }) { currentId = s.id }
    }

    // ---------- Cambiar ----------
    public mutating func update(_ id: UUID, _ change: (inout DraftSet) -> Void) {
        guard let s = find(id) else { return }
        change(&blocks[s.block].sets[s.set])
    }
    // Una serie más. En un plan o con series puestas repite lo que toca en la última.
    public mutating func addSet(to id: UUID) {
        guard let i = blocks.firstIndex(where: { $0.id == id }) else { return }
        let s = DraftSet(target: blocks[i].sets.last?.target)
        blocks[i].sets.append(s)
        currentId = s.id
    }
    public mutating func removeSet(_ id: UUID) {
        guard let s = find(id), blocks[s.block].sets.count > 1 else { return }
        blocks[s.block].sets.remove(at: s.set)
        if currentId == id { currentId = nil }
    }
    public mutating func removeBlock(_ id: UUID) { blocks.removeAll { $0.id == id } }
    public mutating func move(_ id: UUID, by d: Int) {
        guard let i = blocks.firstIndex(where: { $0.id == id }), blocks.indices.contains(i + d) else { return }
        // La serie actual no cambia aunque cambie el orden.
        if currentId == nil, let c = current { currentId = blocks[c.block].sets[c.set].id }
        blocks.swapAt(i, i + d)
    }
    // Otro ejercicio en el mismo lugar. Si se anota distinto, las series empiezan de cero.
    public mutating func replace(_ id: UUID, with ex: Exercise) {
        guard let i = blocks.firstIndex(where: { $0.id == id }) else { return }
        let same = blocks[i].type == ex.type
        blocks[i].exercise = ex
        blocks[i].planInfo = nil
        if same { for j in blocks[i].sets.indices { blocks[i].sets[j].target = nil } } else { blocks[i].sets = [DraftSet()] }
    }

    // ---------- Marcar ----------
    // Completa lo que falta con la meta o con la vez anterior. nil si no hay con qué.
    public static func filled(_ s: DraftSet, type: String, prev: SetRecord?) -> DraftSet? {
        var s = s
        let t = s.target
        func pos(_ v: Int?) -> Int? { v.flatMap { $0 > 0 ? $0 : nil } }
        func pos(_ v: Double?) -> Double? { v.flatMap { $0 > 0 ? $0 : nil } }
        switch type {
        case "cardio":
            s.sec = pos(s.sec) ?? pos(prev?.durationSec); s.km = pos(s.km) ?? pos(prev?.distanceKm)
            return s.sec == nil ? nil : s
        case "time":
            s.sec = pos(s.sec) ?? t?.sec.map { DraftTarget.value($0, t?.secMax, prev?.durationSec) } ?? pos(prev?.durationSec)
            return s.sec == nil ? nil : s
        default:
            s.w = pos(s.w) ?? pos(t?.w) ?? pos(prev?.w)
            s.reps = pos(s.reps) ?? t?.reps.map { DraftTarget.value($0, t?.repsMax, prev?.reps) } ?? pos(prev?.reps)
            return s.reps == nil && (type == "reps" || s.w == nil) ? nil : s
        }
    }
    // ¿Se puede marcar? Como el ✓ de la web: con peso × reps hacen falta los dos,
    // salvo que haya una vez anterior o un plan que los diga.
    public func canFinish(_ id: UUID, prev: SetRecord?) -> Bool {
        guard let at = find(id) else { return false }
        let b = blocks[at.block], s = b.sets[at.set]
        if s.done { return true }
        guard let f = WorkoutDraft.filled(s, type: b.type, prev: prev) else { return false }
        return b.type != "weight" || prev != nil || b.planInfo != nil || ((f.w ?? 0) > 0 && (f.reps ?? 0) > 0)
    }
    public enum Toggle: Equatable, Sendable { case done, undone, missing }
    @discardableResult
    public mutating func toggle(_ id: UUID, prev: SetRecord?) -> Toggle {
        guard let at = find(id) else { return .missing }
        if blocks[at.block].sets[at.set].done { blocks[at.block].sets[at.set].done = false; return .undone }
        guard canFinish(id, prev: prev), var s = WorkoutDraft.filled(blocks[at.block].sets[at.set], type: blocks[at.block].type, prev: prev) else { return .missing }
        s.done = true
        blocks[at.block].sets[at.set] = s
        // Sigue en el mismo ejercicio si le queda algo; si no, en la primera que falte.
        currentId = (blocks[at.block].sets.dropFirst(at.set + 1).first { !$0.done } ?? blocks[at.block].sets.first { !$0.done })?.id
        return .done
    }

    // ---------- Subir peso ----------
    private static func counts(_ s: DraftSet) -> Bool { s.kind != .warmup && s.kind != .drop }
    // nil: no hay nada que sugerir. true: ya se está usando el peso nuevo.
    public func bumpApplied(_ id: UUID, _ bump: Progression.Bump?) -> Bool? {
        guard let bump, let b = blocks.first(where: { $0.id == id }) else { return nil }
        let rows = b.sets.filter(WorkoutDraft.counts)
        if rows.contains(where: { ($0.w ?? 0) >= bump.toKg - 0.01 }) { return true }
        return rows.contains { !$0.done } ? false : nil
    }
    // Pone el peso nuevo (o el de antes) en las series que faltan.
    public mutating func apply(_ bump: Progression.Bump, to id: UUID, on: Bool) {
        guard let i = blocks.firstIndex(where: { $0.id == id }) else { return }
        for j in blocks[i].sets.indices where !blocks[i].sets[j].done && WorkoutDraft.counts(blocks[i].sets[j]) { blocks[i].sets[j].w = on ? bump.toKg : bump.fromKg }
    }

    // ---------- Resumen y guardar ----------
    public struct Summary: Hashable, Sendable { public var exercises = 0, sets = 0, cardioMinutes = 0; public var volume = 0.0 }
    public var summary: Summary {
        var r = Summary(exercises: blocks.count)
        for b in blocks { for s in b.sets where s.done && s.kind != .warmup {
            r.sets += 1
            if b.type == "cardio" { r.cardioMinutes += Int((Double(s.sec ?? 0) / 60).rounded()) } else { r.volume += (s.w ?? 0) * Double(s.reps ?? 0) }
        } }
        return r
    }
    // Solo las series marcadas, con la forma que se guarda.
    public func finished() -> [WorkoutBlock] {
        blocks.compactMap { b in
            let sets = b.sets.filter(\.done).compactMap { s -> SetRecord? in
                switch b.type {
                case "cardio": return (s.sec ?? 0) > 0 ? SetRecord(durationSec: s.sec, distanceKm: s.km, kind: s.kind) : nil
                case "time": return (s.sec ?? 0) > 0 ? SetRecord(durationSec: s.sec, kind: s.kind) : nil
                default: return (s.w ?? 0) > 0 || (s.reps ?? 0) > 0 ? SetRecord(w: s.w ?? 0, reps: s.reps ?? 0, kind: s.kind) : nil
                }
            }
            guard !sets.isEmpty else { return nil }
            return WorkoutBlock(exerciseId: b.exercise.id, name: b.exercise.name, muscleGroup: b.exercise.muscleGroup, radarGroup: b.exercise.radarGroup,
                                type: b.type, sets: sets, notes: b.notes.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    // ---------- Récord ----------
    // Récord de la serie recién marcada, contra lo guardado y lo hecho hoy en ese ejercicio.
    public func record(_ id: UUID, workouts: [Workout]) -> (hit: Records.Hit, mark: Records.Mark)? {
        guard let at = find(id) else { return nil }
        let b = blocks[at.block], s = b.sets[at.set]
        guard s.done, s.kind != .warmup, b.type != "cardio", b.type != "time", let reps = s.reps, reps > 0 else { return nil }
        let w = s.w ?? 0
        guard s.recordShown != "\(w)x\(reps)" else { return nil }
        let saved = Records.workSets(workouts, name: b.exercise.name)
        guard !saved.isEmpty else { return nil }
        let today = b.sets.filter { $0.id != id && $0.done && $0.kind != .warmup && ($0.reps ?? 0) > 0 }.map { Records.Mark(w: $0.w ?? 0, reps: $0.reps ?? 0) }
        return Records.classify(w: w, reps: reps, previous: saved + today).map { ($0, Records.Mark(w: w, reps: reps)) }
    }
    // Los récords que siguen en pie al terminar: una serie corregida o desmarcada ya
    // no cuenta. Por ejercicio, el último de peso y el último de reps.
    public func records(workouts: [Workout]) -> [(exercise: Exercise, hit: Records.Hit, mark: Records.Mark)] {
        var out: [(exercise: Exercise, hit: Records.Hit, mark: Records.Mark)] = []
        for b in blocks where b.type != "cardio" && b.type != "time" {
            var before = Records.workSets(workouts, name: b.exercise.name)
            guard !before.isEmpty else { continue }
            for s in b.sets where s.done && s.kind != .warmup {
                guard let reps = s.reps, reps > 0 else { continue }
                let m = Records.Mark(w: s.w ?? 0, reps: reps)
                if let hit = Records.classify(w: m.w, reps: m.reps, previous: before) {
                    out.removeAll { $0.exercise.id == b.exercise.id && $0.hit.kind == hit.kind }
                    out.append((exercise: b.exercise, hit: hit, mark: m))
                }
                before.append(m)
            }
        }
        return out
    }
}

// Textos cortos de una serie.
public enum SetText {
    // "60 kg × 8", "8 reps", "45 s", "20 min · 3 km".
    public static func short(_ s: SetRecord, type: String, _ u: Units) -> String {
        if type == "cardio" { return "\(Int((Double(s.durationSec ?? 0) / 60).rounded())) min" + ((s.distanceKm ?? 0) > 0 ? " · \(Num.text(s.distanceKm!, max: 2)) km" : "") }
        if type == "time" || (s.w == 0 && s.reps == 0 && (s.durationSec ?? 0) > 0) { return "\(s.durationSec ?? 0) s" }
        return s.w > 0 ? "\(u.fine(s.w)) \(u.label) × \(s.reps)" : "\(s.reps) reps"
    }
    // Lo que se va a anotar en la serie que sigue (para el cuadro y la pantalla bloqueada).
    public static func next(_ s: DraftSet, type: String, prev: SetRecord?, _ u: Units) -> String {
        guard let f = WorkoutDraft.filled(s, type: type, prev: prev) else { return s.target?.text(u) ?? "" }
        if type == "weight", f.w == nil { return s.target?.text(u) ?? "" }
        return short(SetRecord(w: f.w ?? 0, reps: f.reps ?? 0, durationSec: f.sec, distanceKm: f.km), type: type, u)
    }
    // Lo que se escribe en un cuadro: dígitos y, si no es entero, una sola coma. Con
    // dos ("62,5,") no sería un número y se perdería el peso.
    public static func typed(_ t: String, integer: Bool) -> String {
        var out = "", comma = integer
        for c in t {
            if c.isASCII, c.isNumber { out.append(c) } else if !comma, c == "," || c == "." { out.append(c); comma = true }
        }
        return String(out.prefix(7))
    }
    public static func clock(_ seconds: Double) -> String {
        let t = Int(max(0, seconds)), h = t / 3600
        return h > 0 ? String(format: "%d:%02d:%02d", h, t % 3600 / 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}

// Ajustes del entreno (mismas claves que la web).
public extension Settings {
    var voiceCues: Bool { raw["voiceCues"].bool != false }                 // encendido por defecto
    var keepAwake: Bool { raw["keepAwake"].bool == true }
    var lockAlarm: Bool { raw["lockAlarmOn"].bool == true }                // sonido con la pantalla bloqueada
    var activeNotice: Bool { raw["activeNotice"].bool != false }
    // Descanso de un ejercicio: el suyo, el general o 90 s.
    func restSeconds(_ exerciseId: Int?) -> Int {
        let own = exerciseId.flatMap { raw["restByExercise"][String($0)].int } ?? 0
        if own > 0 { return own }
        let general = raw["restDefault"].int ?? 0
        return general > 0 ? general : 90
    }
}
