// La grabación de una ruta, sin nada del iPhone: recibe lecturas del GPS y
// del barómetro y lleva la línea y los números. Se prueba en Linux.
//
// - La línea la decide TrackFilter (quieto no suma nada).
// - Donde el GPS no alcanza (adentro de la casa, vueltas cortas) la distancia
//   sale de los pasos del iPhone: ver step(). Nunca se suma dos veces.
// - Subida y bajada: con barómetro, umbral de 2 m y solo en movimiento; sin
//   barómetro, la altura del GPS con el umbral de siempre.
// - El tiempo corre desde Empezar, sin contar las pausas.
import Foundation

// Lo que se guarda en el teléfono cada pocos segundos mientras se graba.
public struct RouteDraft: Codable, Sendable {
    public var id: String
    public var sport: Sport
    public var autoPause: Bool
    public var startedAt: Double                 // ms
    public var activeSeconds: Double
    public var stoppedMs: Double
    public var segments: [[GeoPoint]]
    public var waypoints: [Waypoint]
    public var gain: Double, loss: Double
    public var usesBaro: Bool
    public var savedAt: Double
    public var guide: RouteGuide?
    public var walked: Double?                   // m contados por pasos
    public var run: RunEngine?                   // la carrera (vueltas y series), si es Correr
}

// Ruta que se va siguiendo mientras se graba.
public struct RouteGuide: Codable, Hashable, Sendable {
    public var routeId: String, name: String
    public var segments: [[GeoPoint]]
    public var meters: Double, seconds: Double   // avisar a más de X m durante Y s
    public init(routeId: String, name: String, segments: [[GeoPoint]], meters: Double, seconds: Double) {
        self.routeId = routeId; self.name = name; self.segments = segments
        self.meters = min(200, max(10, meters)); self.seconds = min(120, max(3, seconds))
    }
}

public final class RouteTrack {
    public enum State: Sendable { case idle, recording, paused }
    public static let maxAccuracy = 25.0         // m: peor que esto no entra en la línea

    public private(set) var state: State = .idle
    public private(set) var id = UUID().uuidString.lowercased()
    public private(set) var sport: Sport = .senderismo
    public var autoPause = false
    public private(set) var startedAt: Double?
    public private(set) var waypoints: [Waypoint] = []
    public private(set) var last: GpsReading?     // última lectura, aunque sea mala
    public private(set) var usesBaro = false
    // Cuenta los puntos agregados o corridos: la pantalla redibuja solo si cambió.
    public private(set) var revision = 0

    private var closed: [[GeoPoint]] = []         // tramos terminados (cada pausa empieza otro)
    private let filter = TrackFilter()
    private var activeSeconds = 0.0, activeSince: Double?
    private var closedDistance = 0.0, tailDistance = 0.0, tailCounted = 0
    private var gain = 0.0, loss = 0.0, climbRef: Double?, stillSince: Double?
    private var anchor: Double?, offsets: [Double] = [], lastEle: Double?
    // Pasos: ya sumados, y los que se dieron desde que el GPS dejó de avanzar.
    private var walkedDistance = 0.0, waiting = 0.0, tailThen = 0.0
    private var stepTotal = 0.0, lastStepAt: Double?, lastGoodAt = 0.0

    public init() {}

    public var segments: [[GeoPoint]] { state == .recording ? closed + [filter.segment] : closed }
    public var pointCount: Int { closed.reduce(0) { $0 + $1.count } + (state == .recording ? filter.segment.count : 0) }
    public func elapsed(now: Double) -> Double { activeSeconds + (activeSince.map { max(0, now - $0) / 1000 } ?? 0) }
    // Desde cuándo correría el reloj si nunca se hubiera pausado (para la pantalla bloqueada).
    public func clockStart(now: Double) -> Double? { state == .recording ? now - elapsed(now: now) * 1000 : nil }
    public func isAutoPaused(now: Double) -> Bool {
        autoPause && state == .recording && filter.mode == .still && now - max(filter.lastMoveAt, (lastStepAt ?? 0) + 5_000) > 10_000
    }
    // La distancia de ahora la están dando los pasos, no el GPS.
    public func isBySteps(now: Double) -> Bool { state == .recording && waiting > 0 && now - (lastStepAt ?? 0) < 20_000 }
    public var ele: Double? { lastEle ?? last?.ele }

    public func stats(now: Double) -> RouteStats {
        var s = RouteStats()
        let line = tail()
        s.distance = closedDistance + line + walkedDistance + max(0, waiting - (line - tailThen))
        s.totalTime = elapsed(now: now)
        s.movingTime = max(0, s.totalTime - filter.stoppedMs(now: now) / 1000)
        if usesBaro { s.gain = gain; s.loss = loss } else {
            let c = Geo.climb(segments.flatMap { $0 }, threshold: filter.climbThreshold)
            s.gain = c.gain; s.loss = c.loss
        }
        return s
    }
    // Distancia del tramo abierto. Solo el último punto puede moverse, así que
    // lo anterior se suma una sola vez.
    private func tail() -> Double {
        guard state == .recording else { return 0 }
        let seg = filter.segment
        while tailCounted + 2 < seg.count { tailDistance += Geo.dist(seg[tailCounted], seg[tailCounted + 1]); tailCounted += 1 }
        var d = tailDistance, i = tailCounted
        while i + 1 < seg.count { d += Geo.dist(seg[i], seg[i + 1]); i += 1 }
        return d
    }

    // ---------- Botones ----------
    public func start(sport: Sport, autoPause: Bool, now: Double) {
        guard state == .idle else { return }
        let seen = last
        reset(); last = seen
        self.sport = sport; self.autoPause = autoPause
        startedAt = now; activeSince = now; state = .recording; lastGoodAt = now
        filter.begin(now: now)
    }
    public func pause(now: Double) {
        guard state == .recording else { return }
        closeSegment(now: now)
        activeSeconds = elapsed(now: now); activeSince = nil
        state = .paused; revision += 1
    }
    public func resume(now: Double) {
        guard state == .paused else { return }
        state = .recording; activeSince = now
        climbRef = nil; stillSince = nil; tailDistance = 0; tailCounted = 0; stepTotal = 0; lastGoodAt = now
        filter.begin(now: now); revision += 1
    }
    private func closeSegment(now: Double) {
        settleSteps()
        closedDistance += tail(); tailDistance = 0; tailCounted = 0
        filter.end(now: now)
        if filter.segment.count > 0 { closed.append(filter.segment) }
    }

    // ---------- Lecturas ----------
    // baro: metros relativos del barómetro, si hay.
    public func feed(_ fix: GpsReading, baro: Double?) {
        last = fix
        if let baro, state == .recording {
            usesBaro = true
            if anchor == nil, let e = lastEle ?? fix.ele { anchor = e - baro }
            if let e = fix.ele, let a = fix.altAcc, a > 0, a <= 10 {
                offsets.append(e - baro); if offsets.count > 900 { offsets.removeFirst(300) }
            }
        }
        guard state == .recording, fix.acc >= 0, fix.acc <= Self.maxAccuracy else { return }
        var r = fix
        if let baro, let anchor { r.ele = anchor + baro; r.altAcc = 1 } else if usesBaro { r.ele = lastEle; r.altAcc = nil }
        if let prev = filter.segment.last, let t = prev.time {
            let d = Geo.dist(prev.lat, prev.lon, r.lat, r.lon), dt = max(0.001, (r.time - t) / 1000)
            if d / dt > sport.maxSpeed * 1.5 && d > 15 && filter.mode == .moving { return }     // salto imposible
        }
        if filter.push(r) { revision += 1 }
        lastGoodAt = r.time
        if waiting > 0, filter.mode == .moving { settleSteps() }
        if usesBaro, let baro { climb(baro, at: r.time) }
        lastEle = r.ele ?? lastEle
    }

    // Lo que contó el podómetro del iPhone desde Empezar o Seguir (metros, en
    // total). Solo cuenta mientras el GPS no avanza: quieto para él, o sin una
    // lectura buena hace rato. Cuando vuelve a avanzar, lo que ya sumó la línea
    // en ese tramo se descuenta.
    public func step(total: Double, baro: Double?, now: Double) {
        guard state == .recording, total > stepTotal else { return }
        let new = total - stepTotal
        stepTotal = total
        guard filter.mode == .still || now - lastGoodAt > 15_000 else { lastStepAt = now; return }
        if waiting == 0 { tailThen = tail() }
        waiting += new
        filter.walked(from: max(lastStepAt ?? 0, now - new * 1500), to: now)
        lastStepAt = now
        if let baro { usesBaro = true; climb(baro, at: now) }
        revision += 1
    }
    private func settleSteps() {
        walkedDistance += max(0, waiting - (tail() - tailThen))
        waiting = 0; tailThen = 0
    }

    // v: metros del barómetro (relativos: solo importan los cambios).
    private func climb(_ v: Double, at time: Double) {
        guard let ref = climbRef else { climbRef = v; return }
        if filter.mode == .still, time - (lastStepAt ?? 0) > 8_000 {
            // Quieto un rato: lo que cambia es la presión del tiempo, no la altura.
            if stillSince == nil { stillSince = time }
            if time - stillSince! > 60_000 { climbRef = v }
            return
        }
        stillSince = nil
        let d = v - ref
        if d >= 2 { gain += d; climbRef = v } else if d <= -2 { loss -= d; climbRef = v }
    }

    @discardableResult
    public func addWaypoint(type: WaypointType, name: String, desc: String, photo: Bool, now: Double, id: String = UUID().uuidString.lowercased()) -> Waypoint? {
        guard state != .idle, let at = last else { return nil }
        let w = Waypoint(id: id, lat: at.lat, lon: at.lon, ele: ele, time: now, name: String(name.prefix(60)), desc: String(desc.prefix(300)), type: type, photo: photo)
        waypoints.append(w); revision += 1
        return w
    }

    // ---------- Terminar ----------
    // Deja la grabación en cero. nil si no quedó nada para guardar.
    public func finish(name: String, now: Double, run: RunRecord? = nil) -> Route? {
        guard state != .idle else { return nil }
        if state == .recording { pause(now: now) }
        if let run, run.lapM != nil { return finishTrack(name: name, now: now, run: run) }
        var st = stats(now: now)
        var segs = closed.filter { $0.count > 1 }
        // Solo adentro de la casa no hay línea, pero lo caminado se guarda en ese lugar.
        if segs.isEmpty, walkedDistance >= 5, let p = closed.last?.last {
            var q = p; q.time = now
            segs = [[p, q]]
        }
        guard !segs.isEmpty || !waypoints.isEmpty else { reset(); return nil }
        // El barómetro da la forma; la altura sobre el mar, la mediana del GPS.
        if usesBaro, let anchor, offsets.count >= 5 {
            let shift = offsets.sorted()[offsets.count / 2] - anchor
            segs = Self.shifted(segs, by: shift)
        }
        let r = Geo.stats(segs)
        st.maxEle = r.maxEle; st.minEle = r.minEle; st.distance = r.distance + walkedDistance
        st.movingTime = min(st.movingTime, st.totalTime)
        var route = Route(id: id, name: name, sport: sport, source: .recorded, startedAt: startedAt, createdAt: now,
                          segments: segs, waypoints: waypoints, stats: st)
        if let run, !run.laps.isEmpty { route.run = run }
        reset()
        return route
    }
    // En pista valen las vueltas, no la línea del GPS: queda solo el lugar (si se
    // supo) y los números salen de lo marcado.
    private func finishTrack(name: String, now: Double, run: RunRecord) -> Route? {
        let total = elapsed(now: now), moving = min(total, run.movingTime)
        let at = closed.first?.first ?? last.map { GeoPoint($0.lat, $0.lon) }
        guard run.distance >= 20 || total >= 60 || !waypoints.isEmpty else { reset(); return nil }
        let place = at.map { [[GeoPoint($0.lat, $0.lon, nil, startedAt), GeoPoint($0.lat, $0.lon, nil, now)]] } ?? []
        var route = Route(id: id, name: name, sport: sport, source: .recorded, startedAt: startedAt, createdAt: now, segments: place, waypoints: waypoints,
                          stats: RouteStats(distance: run.distance, movingTime: moving > 0 ? moving : total, totalTime: total))
        route.run = run
        reset()
        return route
    }
    public static func shifted(_ segs: [[GeoPoint]], by d: Double) -> [[GeoPoint]] {
        segs.map { $0.map { p in var q = p; q.ele = p.ele.map { (($0 + d) * 10).rounded() / 10 }; return q } }
    }
    public func reset() {
        state = .idle; id = UUID().uuidString.lowercased(); startedAt = nil; waypoints = []; closed = []
        activeSeconds = 0; activeSince = nil; closedDistance = 0; tailDistance = 0; tailCounted = 0
        gain = 0; loss = 0; climbRef = nil; stillSince = nil; anchor = nil; offsets = []; lastEle = nil; usesBaro = false; last = nil
        walkedDistance = 0; waiting = 0; tailThen = 0; stepTotal = 0; lastStepAt = nil; lastGoodAt = 0
        filter.restore(stoppedMs: 0); revision += 1
    }

    // ---------- Borrador ----------
    public func draft(now: Double, guide: RouteGuide?, run: RunEngine? = nil) -> RouteDraft? {
        guard state != .idle, let startedAt else { return nil }
        let s = stats(now: now)
        return RouteDraft(id: id, sport: sport, autoPause: autoPause, startedAt: startedAt, activeSeconds: elapsed(now: now),
                          stoppedMs: filter.stoppedMs(now: now), segments: segments, waypoints: waypoints,
                          gain: s.gain, loss: s.loss, usesBaro: usesBaro, savedAt: now, guide: guide,
                          walked: walkedDistance + max(0, waiting - (tail() - tailThen)), run: run)
    }
    // Si la app se cerró grabando, vuelve en pausa con todo lo grabado.
    public func restore(_ d: RouteDraft) {
        reset()
        id = d.id; sport = d.sport; autoPause = d.autoPause; startedAt = d.startedAt
        activeSeconds = d.activeSeconds; closed = d.segments.filter { !$0.isEmpty }; waypoints = d.waypoints
        gain = d.gain; loss = d.loss; usesBaro = d.usesBaro
        filter.restore(stoppedMs: d.stoppedMs)
        closedDistance = closed.reduce(0) { $0 + Geo.stats([$1]).distance }
        walkedDistance = d.walked ?? 0
        lastEle = closed.last?.last?.ele
        state = .paused
    }
}

// Qué tan lejos vas de la ruta que seguís. Avisa si pasás de los metros
// elegidos durante los segundos elegidos, y cuando volvés.
public final class RouteFollow {
    public enum Event: Equatable, Sendable { case off(Double), back }
    public let guide: RouteGuide
    public private(set) var offRoute = false
    public private(set) var distance: Double?          // m hasta la línea
    public private(set) var progress = 0.0             // m desde el inicio
    public let total: Double
    public var remaining: Double { max(0, total - progress) }
    private let pts: [(x: Double, y: Double, at: Double, joint: Bool)]
    private let k: Double
    private var offSince: Double?

    public init(_ g: RouteGuide) {
        guide = g
        let lat0 = g.segments.first?.first?.lat ?? 0
        k = cos(lat0 * .pi / 180)
        var out: [(x: Double, y: Double, at: Double, joint: Bool)] = [], cum = 0.0
        for seg in g.segments.map({ Geo.simplify($0, tol: 3) }) {
            for (i, p) in seg.enumerated() {
                if i > 0 { cum += Geo.dist(seg[i - 1], p) }
                out.append((p.lon * 111_320 * k, p.lat * 110_540, cum, i > 0))
            }
        }
        pts = out; total = cum
    }

    public func handle(_ fix: GpsReading) -> Event? {
        guard pts.count > 1, fix.acc >= 0, fix.acc <= RouteTrack.maxAccuracy else { return nil }
        let px = fix.lon * 111_320 * k, py = fix.lat * 110_540
        var near: [(d: Double, at: Double)] = [], best = Double.infinity
        for i in 1..<pts.count where pts[i].joint {
            let a = pts[i - 1], b = pts[i], dx = b.x - a.x, dy = b.y - a.y
            let t = min(1, max(0, ((px - a.x) * dx + (py - a.y) * dy) / max(dx * dx + dy * dy, 1e-9)))
            let ex = a.x + t * dx - px, ey = a.y + t * dy - py, d = (ex * ex + ey * ey).squareRoot()
            if d < best + 12 { near.append((d, a.at + t * (b.at - a.at))); best = min(best, d) }
        }
        // Si la ruta pasa dos veces por el mismo lugar, cuenta la parte que sigue
        // a la de antes (en una ida y vuelta, al volver gana la vuelta).
        func cost(_ at: Double) -> Double { at >= progress ? at - progress : progress - at + 15 }
        let at = near.filter { $0.d <= best + 12 }.min { cost($0.at) < cost($1.at) }?.at ?? progress
        distance = best; progress = at
        // Se descuenta el error del GPS para no avisar por una lectura mala.
        if best - min(fix.acc, 15) > guide.meters {
            if offSince == nil { offSince = fix.time }
            if !offRoute, fix.time - offSince! >= guide.seconds * 1000 { offRoute = true; return .off(best) }
        } else {
            offSince = nil
            if offRoute { offRoute = false; return .back }
        }
        return nil
    }
}
