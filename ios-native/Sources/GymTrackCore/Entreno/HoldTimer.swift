// Series por tiempo (plancha, cuerda, estiramientos): cuenta 3, 2, 1, corre los
// segundos y al llegar a cero la serie queda hecha. Solo las cuentas, iguales a
// js/core/hold.js. Usa horas fijas, así sigue bien con la pantalla bloqueada.
import Foundation

public struct HoldTimer: Hashable, Sendable {
    public static let lead = 3, standard = 30, most = 3600
    public var seconds: Int
    public var startAt: Date, endAt: Date
    public init(seconds: Int?, now: Date = Date()) {
        let s = min(Self.most, max(1, seconds.flatMap { $0 > 0 ? $0 : nil } ?? Self.standard))
        self.seconds = s
        startAt = now.addingTimeInterval(Double(Self.lead)); endAt = startAt.addingTimeInterval(Double(s))
    }

    public enum Phase: Hashable, Sendable { case lead, hold, done }
    // left: segundos que faltan. part: 0...1 de lo que queda.
    public func at(_ now: Date = Date()) -> (phase: Phase, left: Int, part: Double) {
        if now >= endAt { return (.done, 0, 0) }
        if now < startAt { return (.lead, Int(startAt.timeIntervalSince(now).rounded(.up)), 1) }
        let l = endAt.timeIntervalSince(now)
        return (.hold, Int(l.rounded(.up)), l / Double(seconds))
    }
    // Segundos aguantados si se para ahora. Antes de empezar, cero.
    public func held(_ now: Date = Date()) -> Int { min(seconds, max(0, Int(now.timeIntervalSince(startAt).rounded(.down)))) }

    // Pitidos: tres antes de empezar y uno al arrancar; tres antes de terminar (los que caben).
    public struct Tone: Hashable, Sendable { public var after: Double, frequency: Double, length: Double }
    public static let startTones: [Tone] = (0..<lead).map { Tone(after: Double($0), frequency: 660, length: 0.12) } + [Tone(after: Double(lead), frequency: 1100, length: 0.35)]
    public var endTones: [Tone] { (0..<endCount).map { Tone(after: Double($0), frequency: 660, length: 0.12) } }
    // Cuándo empiezan los del final.
    public var endTonesAt: Date { endAt.addingTimeInterval(-Double(endCount)) }
    private var endCount: Int { min(3, max(0, seconds - 1)) }
}
