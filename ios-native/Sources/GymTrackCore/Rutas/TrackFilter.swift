// Filtro de la línea que se graba: quieto, el GPS "baila" unos metros y eso
// sumaba distancia, ritmo y subida falsos. Es la versión Swift de
// js/features/rutas/track-filter.js, con la misma lógica (ver allá el porqué).
import Foundation

public struct GpsReading: Sendable {
    public var lat: Double, lon: Double
    public var ele: Double?
    public var acc: Double
    public var altAcc: Double?
    public var speed: Double?
    public var time: Double           // ms
    public init(lat: Double, lon: Double, ele: Double?, acc: Double, altAcc: Double?, speed: Double?, time: Double) {
        self.lat = lat; self.lon = lon; self.ele = ele; self.acc = acc
        self.altAcc = altAcc; self.speed = speed; self.time = time
    }
}

public final class TrackFilter {
    public enum Mode { case still, moving }
    public private(set) var mode: Mode = .still
    public private(set) var lastMoveAt = 0.0
    public private(set) var segment: [GeoPoint] = []
    private var open = false

    private struct Mean { var lat, lon: Double; var ele: Double?; var acc: Double }
    private var cluster: [GpsReading] = [], recent: [GpsReading] = [], hist: [GpsReading] = []
    private var out = 0, stillSince = 0.0, anchor0: Mean?, drifting = false, stillT: Double?
    private var stopped = 0.0, curStop: Double?, anchorIdx = -1
    private var eleS: Double?, eleT = 0.0
    private var altAccs: [Double] = []

    public init() {}

    private func mean(_ list: [GpsReading]) -> Mean {
        var sw = 0.0, la = 0.0, lo = 0.0, ew = 0.0, el = 0.0, acc = 0.0
        for r in list {
            let a = r.acc == 0 ? 10 : r.acc
            let w = 1 / pow(max(3, a), 2)
            sw += w; la += r.lat * w; lo += r.lon * w; acc += a
            if let e = r.ele, e.isFinite {
                let va = (r.altAcc ?? 0) > 0 ? r.altAcc! : a * 1.5
                let we = 1 / pow(max(3, va), 2)
                ew += we; el += e * we
            }
        }
        return Mean(lat: la / sw, lon: lo / sw, ele: ew > 0 ? el / ew : nil, acc: acc / Double(max(1, list.count)))
    }
    private func d(_ a: Mean, _ b: Mean) -> Double { Geo.dist(a.lat, a.lon, b.lat, b.lon) }
    private func pt(_ m: Mean, _ t: Double) -> GeoPoint { GeoPoint(m.lat, m.lon, m.ele, t) }

    // Umbral de la subida: la mitad del error típico de la altura (mínimo 3 m).
    public var climbThreshold: Double {
        guard !altAccs.isEmpty else { return 3 }
        let a = altAccs.sorted()[altAccs.count / 2]
        return max(3, min(25, a * 0.75))
    }
    private func smoothEle(_ r: GpsReading) -> Double? {
        guard let e = r.ele, e.isFinite else { return eleS }
        guard let s = eleS else { eleS = e; eleT = r.time; return e }
        let k = 1 - exp(-max(0, r.time - eleT) / 30000)
        eleS = s + (e - s) * k; eleT = r.time
        return eleS
    }

    // Tiempo parado (paradas de más de 20 s), para el tiempo en movimiento.
    public func stoppedMs(now: Double) -> Double {
        if let c = curStop, now - c > 20000 { return stopped + now - c }
        return stopped
    }
    // Quieto para el GPS pero dando pasos (adentro de la casa): eso no es estar parado.
    public func walked(from: Double, to: Double) {
        guard open, mode == .still, let c = curStop else { return }
        if from - c > 20000 { stopped += from - c }
        curStop = max(c, to)
    }
    public func end(now: Double) { stopped = stoppedMs(now: now); curStop = nil; open = false }
    public func restore(stoppedMs: Double) { stopped = stoppedMs }

    public func begin(now: Double) {
        segment = []; open = true; mode = .still
        cluster = []; recent = []; hist = []; out = 0; stillSince = now
        anchor0 = nil; drifting = false; stillT = nil; curStop = now
        lastMoveAt = now; anchorIdx = -1
    }

    @discardableResult
    public func push(_ r: GpsReading) -> Bool {
        guard open else { return false }
        recent.append(r)
        while recent.count > 5 || (recent.count > 1 && r.time - recent[0].time > 8000) { recent.removeFirst() }
        hist.append(r)
        while hist.count > 1 && r.time - hist[0].time > 20000 { hist.removeFirst() }
        let S = mean(recent)
        let sEle = smoothEle(r)
        if r.ele != nil {
            altAccs.append((r.altAcc ?? 0) > 0 ? r.altAcc! : (r.acc == 0 ? 10 : r.acc) * 1.5)
            if altAccs.count > 600 { altAccs.removeFirst() }
        }
        return mode == .still ? pushStill(r, S, sEle) : pushMoving(r, S, sEle)
    }

    private func pushStill(_ r: GpsReading, _ S: Mean, _ sEle: Double?) -> Bool {
        cluster.append(r); if cluster.count > 400 { cluster.removeFirst() }
        let settled = cluster.filter { r.time - $0.time > 5000 }
        let A = mean(settled.count >= 2 ? settled : cluster)
        let startT = stillT ?? cluster[0].time
        let tol = max(6, A.acc)
        if !drifting {
            if anchor0 == nil || r.time - cluster[0].time < 20000 { anchor0 = A }
            else if let a0 = anchor0, d(a0, A) > tol, d(a0, mean(hist)) > 2.5 * tol {
                drifting = true; curStop = nil
                if anchorIdx == segment.count - 1, !segment.isEmpty { segment[segment.count - 1] = pt(a0, startT) }
                else { segment.append(pt(a0, startT)) }
                anchorIdx = -1
            }
        }
        let live = drifting ? mean(hist) : A
        let tA = drifting ? r.time : startT
        if segment.isEmpty || anchorIdx != segment.count - 1 { segment.append(pt(live, tA)); anchorIdx = segment.count - 1 }
        else { segment[segment.count - 1] = pt(live, tA) }
        let dS = d(A, S)
        let T = max(8, 2 * S.acc)
        let bySpeed = (r.speed ?? -1) >= 0.7 && S.acc <= 15 && dS > max(4, S.acc)
        out = (dS > T || bySpeed) ? out + 1 : 0
        if out >= 4 {
            let lastStill = cluster.last { Geo.dist(A.lat, A.lon, $0.lat, $0.lon) <= T }
            if let c = curStop, let l = lastStill, l.time - c > 20000 { stopped += l.time - c }
            curStop = nil
            if !drifting, let l = lastStill, r.time - stillSince > 30000 { segment.append(pt(A, l.time)) }
            eleS = A.ele ?? eleS
            segment.append(GeoPoint(S.lat, S.lon, sEle, r.time))
            mode = .moving; cluster = []; out = 0; anchorIdx = -1; lastMoveAt = r.time
            anchor0 = nil; drifting = false; stillT = nil
        }
        return true
    }

    private func pushMoving(_ r: GpsReading, _ S: Mean, _ sEle: Double?) -> Bool {
        guard let last = segment.last else { return false }
        var changed = false
        if Geo.dist(last.lat, last.lon, S.lat, S.lon) >= max(5, S.acc) {
            segment.append(GeoPoint(S.lat, S.lon, sEle, r.time)); lastMoveAt = r.time; changed = true
        }
        if hist.count >= 5 && r.time - hist[0].time >= 18000 {
            let C = mean(hist)
            let rad = max(5, 0.8 * C.acc)
            let half = hist.count / 2
            let drift = d(mean(Array(hist[..<half])), mean(Array(hist[half...])))
            if drift < max(4, 0.5 * C.acc) && hist.allSatisfy({ Geo.dist(C.lat, C.lon, $0.lat, $0.lon) <= rad }) {
                mode = .still; cluster = hist; out = 0; stillSince = r.time; anchor0 = nil; drifting = false
                let t = max((last.time ?? 0) + 1000, cluster[0].time + (r.time - cluster[0].time) / 2)
                stillT = t
                segment.append(pt(mean(cluster), t)); anchorIdx = segment.count - 1; curStop = t
                changed = true
            }
        }
        return changed
    }
}
