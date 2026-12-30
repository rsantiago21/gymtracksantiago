// Una sesión en marcha (tabla o prueba de récord). Todo sale de la hora real,
// no de contar segundos: si la app durmió, al volver cae en la fase que toca.
// Se puede guardar en el teléfono y seguir aunque iOS cierre la app.
import Foundation

public struct ApneaRun: Codable, Hashable, Sendable {
    public var id: String                  // el del registro que se guarda al terminar
    public var table: ApneaType?           // nil = prueba de récord
    public var record: Double              // con cuál récord se armó la tabla
    public var rounds: [ApneaRound]
    public var phases: [ApneaPhase]
    public var results: [ApneaResult]
    public private(set) var index = 0
    public private(set) var phaseStart: Date
    public private(set) var pausedAt: Date?
    public private(set) var contraction: Double?
    public private(set) var recordSec: Double?
    public private(set) var endedAt: Date?
    public private(set) var stopped = false

    public init(table: ApneaType, record: Double, rounds: [ApneaRound], now: Date = Date()) {
        id = ApneaData.newId(); self.table = table; self.record = record; self.rounds = rounds
        phases = Apnea.phases(rounds)
        results = rounds.map { ApneaResult(breathe: $0.breathe, hold: $0.hold) }
        phaseStart = now
    }
    public init(prepSec: Int, now: Date = Date()) {
        id = ApneaData.newId(); record = 0; rounds = []; results = []
        phases = [ApneaPhase(.prep, prepSec), ApneaPhase(.open, 0)]
        phaseStart = now
    }

    public var title: String { table?.label ?? "Prueba de récord" }
    public var isPaused: Bool { pausedAt != nil }
    public var isOver: Bool { endedAt != nil }
    public var phase: ApneaPhase? { phases[safe: index] }
    public var nextPhase: ApneaPhase? { phases[safe: index + 1] }
    public func elapsed(_ now: Date = Date()) -> Double { (pausedAt ?? now).timeIntervalSince(phaseStart) }

    // Pasa todas las fases que ya terminaron. Devuelve true si cambió de fase o terminó.
    @discardableResult
    public mutating func advance(_ now: Date = Date()) -> Bool {
        guard !isOver, !isPaused else { return false }
        var moved = false
        while let ph = phase, ph.kind != .open, elapsed(now) >= Double(ph.sec) {
            complete(ph, held: Double(ph.sec))
            phaseStart = phaseStart.addingTimeInterval(Double(ph.sec))
            index += 1
            moved = true
        }
        if phase == nil { endedAt = phaseStart }
        return moved
    }

    private mutating func complete(_ ph: ApneaPhase, held: Double) {
        guard table != nil, ph.kind == .hold, results.indices.contains(ph.round) else { return }
        results[ph.round].held = Int(jsRound(held))
        results[ph.round].full = held >= Double(ph.sec) - 0.5
    }

    // "Respiré", "Tuve que respirar" y "Saltar": corta la fase de ahora.
    @discardableResult
    public mutating func breathed(_ now: Date = Date()) -> Bool {
        // La preparación (o la apnea) justo se acabó sola: ese toque era para ella,
        // no para cortar la fase que sigue.
        let was = phase?.kind
        if advance(now), was == .prep || was == .hold { return true }
        guard !isOver, !isPaused, let ph = phase, ph.kind != .breathe else { return false }
        let held = elapsed(now)
        if ph.kind == .open { recordSec = held; endedAt = now; return true }
        complete(ph, held: held)
        index += 1
        phaseStart = now
        if phase == nil { endedAt = now }
        return true
    }
    public mutating func togglePause(_ now: Date = Date()) {
        guard table != nil else { return }
        if let p = pausedAt {
            phaseStart = phaseStart.addingTimeInterval(now.timeIntervalSince(p))
            pausedAt = nil
        } else {
            advance(now)
            if !isOver { pausedAt = now }
        }
    }
    public mutating func markContraction(_ now: Date = Date()) {
        guard phase?.kind == .open, !isOver, contraction == nil else { return }
        contraction = elapsed(now)
    }
    // Terminar antes: se guarda lo que se lleva de la tabla.
    public mutating func stop(_ now: Date = Date()) {
        advance(now)
        guard !isOver else { return }
        if let ph = phase, ph.kind == .hold { complete(ph, held: elapsed(now)) }
        stopped = true
        endedAt = now
    }

    // Lo que se guarda al terminar (nil si no hay nada que guardar).
    public var session: ApneaSession? {
        guard let table, let endedAt, results.contains(where: { $0.held > 0 }) else { return nil }
        return ApneaSession(type: table, record: record, rounds: results, stopped: stopped, date: endedAt, id: id)
    }
    public var newRecord: ApneaRecord? {
        guard table == nil, !stopped, let endedAt, let s = recordSec, s >= 5 else { return nil }
        return ApneaRecord(sec: s, contraction: contraction, date: endedAt, id: id)
    }

    // Avisos que faltan, con su hora. La web no pita al empezar la apnea del
    // récord; acá sí, porque con la pantalla bloqueada no habría otra señal.
    public func cues(_ now: Date = Date()) -> [(at: Date, kind: ApneaCue.Kind)] {
        guard !isOver, !isPaused, phase != nil else { return [] }
        let left = Array(phases[index...]), offset = elapsed(now)
        var out = Apnea.cues(left, offset: offset).map { (at: now.addingTimeInterval($0.at), kind: $0.kind) }
        if left.count > 1, left[1].kind == .open { out.append((at: phaseStart.addingTimeInterval(Double(left[0].sec)), kind: .hold)) }
        return out.sorted { $0.at < $1.at }
    }
    // Frase al empezar la fase de ahora.
    public var phrase: String {
        guard let ph = phase else { return "" }
        switch ph.kind {
        case .hold, .open: return "Aguanta"
        case .prep: return "Respira tranquilo"
        case .breathe: return ph.round == rounds.count - 1 ? "Respira. Última ronda" : "Respira"
        }
    }
}
