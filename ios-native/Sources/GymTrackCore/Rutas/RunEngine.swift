// Lleva una carrera mientras se graba: en qué paso va, cuánto falta, las vueltas
// y qué hay que avisar. No sabe del GPS ni del reloj: recibe los segundos
// grabados (sin pausas) y los metros que midió el teléfono. Es la versión Swift de
// createRunEngine en js/features/rutas/run.js, con la misma lógica.
//
// En la pista (track) la distancia NO sale del GPS: cada vuelta vale lo que mide la
// pista. Entre vuelta y vuelta se muestra lo que estima el teléfono, y al marcar la
// vuelta se corrige. En un paso por distancia hay que marcarlo (con el botón o al
// pasar por el mismo lugar): el teléfono solo no sabe si son 380 o 410 metros.
import Foundation

public enum RunEvent: Hashable, Sendable {
    case step(RunStep)            // empieza este paso
    case tick                     // 3, 2, 1
    case ten                      // faltan 10 segundos de descanso
    case hundred                  // faltan 100 metros de una rápida
    case lap(Int, Double)         // número y segundos
    case km(Int, Double)
    case done                     // terminó el último paso (la grabación sigue)
}

public struct RunEngine: Codable, Sendable {
    public let workout: RunWorkout?
    public let track: Double?                         // metros de la vuelta; nil = no es en pista
    public private(set) var steps: [RunStep]
    public private(set) var index = 0                 // paso de ahora; steps.count = ya terminó
    public private(set) var laps: [RunLap] = []
    public private(set) var lapCount = 0              // vueltas a la pista marcadas
    public private(set) var lastLap: Double?          // segundos de la última
    public private(set) var lapStart = 0.0            // cuándo empezó la vuelta de ahora
    public private(set) var stepLaps = 0              // vueltas ya hechas de este paso

    private var t0 = 0.0, d0 = 0.0                     // principio del paso o tramo de ahora
    private var t = 0.0, raw = 0.0                     // lo último que se supo
    private var base = 0.0, mark = 0.0                 // pista: metros seguros, y lo que decía el teléfono ahí
    private var kmCount = 0

    public init(workout: RunWorkout? = nil, track: Double? = nil) {
        self.workout = workout; self.track = track.map { min(2000, max(50, $0)) }
        steps = workout?.steps ?? []
    }

    // ---------- Qué mostrar ----------
    public var step: RunStep? { index < steps.count ? steps[index] : nil }
    public var next: RunStep? { index + 1 < steps.count ? steps[index + 1] : nil }
    public var isDone: Bool { workout != nil && index >= steps.count }
    public var distance: Double { track == nil ? raw : base + max(0, raw - mark) }
    public func stepTime(_ elapsed: Double) -> Double { max(0, elapsed - t0) }
    public var stepDistance: Double { max(0, distance - d0) }
    public func lapTime(_ elapsed: Double) -> Double { max(0, elapsed - lapStart) }
    // Lo que falta del paso: segundos o metros.
    public func left(_ elapsed: Double) -> RunGoal? {
        guard let g = step?.goal else { return nil }
        if let s = g.s { return RunGoal(s: max(0, s - stepTime(elapsed))) }
        if let m = g.m { return RunGoal(m: max(0, m - stepDistance)) }
        return nil
    }
    public func progress(_ elapsed: Double) -> Double {
        guard let g = step?.goal else { return isDone ? 1 : 0 }
        if let s = g.s { return min(1, stepTime(elapsed) / s) }
        if let m = g.m { return min(1, stepDistance / m) }
        return 0
    }
    // Vueltas que pide este paso, si es una cantidad entera de vueltas.
    public var stepLapsTotal: Int? {
        guard let track, let m = step?.goal.m else { return nil }
        let n = (m / track).rounded()
        return n >= 1 && abs(m - n * track) < 1 ? Int(n) : nil
    }
    // El botón de la pista: "Vuelta", "Vuelta 1 de 2" o "Listo: 200 m".
    public var lapLabel: String {
        guard let m = step?.goal.m else { return "Vuelta" }
        guard let n = stepLapsTotal else { return "Listo: \(RunText.meters(m))" }
        return n > 1 ? "Vuelta \(stepLaps + 1) de \(n)" : "Vuelta"
    }
    // Metros que vale la próxima marca.
    public var lapLength: Double { guard let track else { return 0 }; return step?.goal.m != nil && stepLapsTotal == nil ? step!.goal.m! : track }
    // Lo que el teléfono cree que se corrió desde la última marca.
    public var sinceMark: Double { max(0, raw - mark) }

    // ---------- Empezar y avanzar ----------
    public mutating func start() -> [RunEvent] { step.map { [.step($0)] } ?? [] }

    // Llamar seguido (varias veces por segundo mientras haya un paso por tiempo).
    // Si pasó un rato sin llamarla, cada paso igual termina en su momento.
    public mutating func update(elapsed: Double, raw meters: Double) -> [RunEvent] {
        guard elapsed.isFinite, meters.isFinite else { return [] }
        let now = max(t, elapsed), far = max(raw, meters)
        let ta = t, ra = raw
        var out: [RunEvent] = []
        // Metros o segundos en un momento del medio, en línea recta.
        func rawAt(_ x: Double) -> Double { now > ta ? ra + (far - ra) * min(1, max(0, (x - ta) / (now - ta))) : far }
        func timeAt(_ m: Double) -> Double { far > ra ? ta + (now - ta) * min(1, max(0, (m - ra) / (far - ra))) : now }
        while let s = step {
            if let sec = s.goal.s {
                let end = t0 + sec
                guard now >= end else { warn(from: max(t, t0), to: now, end: end, s, &out); break }
                t = end; raw = max(raw, rawAt(end)); close(at: end); out += advance()
            } else if let m = s.goal.m, track == nil {
                let end = d0 + m
                if m >= 300, s.kind == .work, max(raw, d0) < end - 100, far >= end - 100, far < end { out.append(.hundred) }
                guard far >= end else { break }
                t = max(t, timeAt(end)); raw = max(raw, end); close(at: t); out += advance()
            } else { break }
        }
        t = now; raw = far
        // Kilómetros: en una carrera libre o con una sola meta, con GPS.
        if track == nil, workout == nil || workout?.isIntervals == false {
            while raw >= Double(kmCount + 1) * 1000 {
                kmCount += 1
                let at = timeAt(Double(kmCount) * 1000), s = at - lapStart
                lapStart = at; lastLap = s
                if workout == nil { laps.append(RunLap(kind: .km, n: kmCount, s: s, m: 1000)); t0 = at; d0 = Double(kmCount) * 1000 }
                out.append(.km(kmCount, s))
            }
        }
        return out
    }
    private func warn(from a: Double, to b: Double, end: Double, _ s: RunStep, _ out: inout [RunEvent]) {
        func crossed(_ x: Double) -> Bool { a < end - x && b >= end - x }
        guard b - a < 2 else { return }                       // venía dormida: esos avisos ya no sirven
        if let sec = s.goal.s, sec >= 10 { for x in [3.0, 2, 1] where crossed(x) { out.append(.tick) } }
        if s.kind == .rest || s.kind == .warm, let sec = s.goal.s, sec >= 20, crossed(10) { out.append(.ten) }
    }

    // Una marca en la pista: con el botón, o al pasar por el mismo lugar (at: el
    // momento justo, que puede ser de hace un par de segundos).
    public mutating func lap(at when: Double) -> [RunEvent] {
        guard let track else { return [] }
        let at = max(lapStart, when)
        guard at - lapStart >= 5 else { return [] }            // un toque doble no son dos vueltas
        var count = 1, finished = false
        let guess = max(1, Int((sinceMark / track).rounded()))  // si se olvidó de marcar alguna
        if step?.goal.m != nil {
            if let n = stepLapsTotal { count = min(guess, n - stepLaps); stepLaps += count; finished = stepLaps >= n } else { finished = true }
            base += Double(count) * lapLength
        } else { count = guess; base += Double(count) * track }
        mark = raw
        let s = (at - lapStart) / Double(count)
        lapCount += count; lastLap = s; lapStart = at
        if finished { let was = t; t = at; close(at: at); let e = advance(); t = max(was, at); return e }
        if workout == nil {
            for i in 0..<count { laps.append(RunLap(kind: .lap, n: lapCount - count + 1 + i, s: s, m: track)) }
            t0 = at; d0 = distance
        }
        return [.lap(lapCount, s)]
    }
    // Pasar al paso que sigue sin terminar este.
    public mutating func skip(at when: Double) -> [RunEvent] {
        guard step != nil else { return [] }
        t = max(t, when); close(at: t)
        return advance()
    }

    // Cierra lo que esté abierto y devuelve lo que se guarda con la ruta.
    public mutating func finish(at when: Double) -> RunRecord {
        let end = max(t, when)
        if end - t0 >= 5 || stepDistance >= 20 { close(at: end) }
        return RunRecord(workout: workout?.id, name: workout?.name, lapM: track, laps: laps)
    }

    private mutating func close(at end: Double) {
        let d = distance, kind = step?.kind ?? (workout != nil ? .extra : track == nil ? .km : .lap)
        let n = kind == .work && step!.reps > 1 ? step!.rep : 0
        laps.append(RunLap(kind: kind, n: n, s: max(0, end - t0), m: max(0, d - d0)))
        t0 = end; d0 = d
    }
    private mutating func advance() -> [RunEvent] {
        index += 1; stepLaps = 0
        // Un paso por distancia en la pista se cuenta desde donde empieza.
        if track != nil, step?.goal.m != nil { base = distance; mark = raw; lapStart = t0; d0 = base }
        if let s = step { return [.step(s)] }
        return [.done]
    }
}

// ---------- Vueltas solas ----------
// El GPS no sirve para medir una vuelta de 400 m, pero sí para saber que volviste a
// pasar por el mismo lugar. Guarda dónde se marcó la última vez y avisa el momento
// en que pasaste más cerca, después de correr buena parte de la vuelta.
public struct LapWatch: Sendable {
    private var spot: (lat: Double, lon: Double)?
    private var away = false, best: (d: Double, at: Double)?
    public init() {}
    // El lugar de referencia: donde está ahora, o la próxima lectura buena.
    public mutating func reset(at r: GpsReading? = nil) { spot = r.flatMap { $0.acc >= 0 && $0.acc <= 15 ? ($0.lat, $0.lon) : nil }; away = false; best = nil }
    // Devuelve la hora (ms) en que se completó la vuelta.
    public mutating func feed(_ r: GpsReading, run: Double, lap: Double) -> Double? {
        guard r.acc >= 0, r.acc <= 15 else { return nil }
        guard let spot else { self.spot = (r.lat, r.lon); return nil }
        let d = Geo.dist(spot.lat, spot.lon, r.lat, r.lon)
        if d > max(35, lap * 0.12) { away = true }
        guard away, run >= lap * 0.6 else { best = nil; return nil }
        if d <= 20, d <= (best?.d ?? .infinity) { best = (d, r.time); return nil }
        guard let b = best, d > b.d + 3 || r.time - b.at > 4000 else { return nil }
        away = false; best = nil
        return b.at
    }
}
