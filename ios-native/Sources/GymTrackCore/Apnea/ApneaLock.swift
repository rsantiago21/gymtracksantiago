// Lo que muestra la apnea en la pantalla bloqueada: la fase de ahora, la que
// sigue y cuándo termina la tabla. Son horas, no segundos: el iPhone hace correr
// el reloj solo. Si iOS duerme la app y la fase se acaba, ahí mismo pasa a la
// que sigue, así una apnea terminada nunca queda contando.
import Foundation

public struct ApneaLock: Hashable, Sendable {
    public struct Step: Hashable, Sendable {
        public var kind: ApneaPhase.Kind
        public var round: Int
        public var start: Date
        public var end: Date?                  // nil = aguantar sin límite
        public init(kind: ApneaPhase.Kind, round: Int, start: Date, end: Date?) { self.kind = kind; self.round = round; self.start = start; self.end = end }
        public var title: String { kind == .prep ? "Respira tranquilo" : kind == .breathe ? "Respira" : "Aguanta" }
    }
    public var step: Step
    public var next: Step?                     // nil = es la última
    public var end: Date?                      // fin de la tabla entera; nil en pausa y en el récord
    public var pausedLeft: Double?             // en pausa: lo que falta de la fase
}

extension ApneaRun {
    public func lock(_ now: Date = Date()) -> ApneaLock? {
        guard !isOver, let ph = phase else { return nil }
        func step(_ p: ApneaPhase, _ start: Date) -> ApneaLock.Step {
            .init(kind: p.kind, round: p.round, start: start, end: p.kind == .open ? nil : start.addingTimeInterval(Double(p.sec)))
        }
        let first = step(ph, phaseStart)
        var out = ApneaLock(step: first)
        if let n = nextPhase, let e = first.end { out.next = step(n, e) }
        if isPaused {
            out.pausedLeft = max(0, Double(ph.sec) - elapsed(now))
        } else if table != nil {
            out.end = phaseStart.addingTimeInterval(phases[index...].reduce(0.0) { $0 + Double($1.sec) })
        }
        return out
    }
}
