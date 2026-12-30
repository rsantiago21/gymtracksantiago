// Datos de la pantalla de una ruta guardada. Versión Swift de route-stats.js y
// de los colores por pendiente de map.js. Regla: lo que el archivo no trae se
// deja en nil y la pantalla no lo muestra; nunca se inventa un número.
import Foundation

public enum Difficulty: String, Codable, CaseIterable, Identifiable, Sendable {
    case facil, moderada, dificil, muy_dificil
    public var id: String { rawValue }
    public var label: String {
        switch self { case .facil: return "Fácil"; case .moderada: return "Moderada"; case .dificil: return "Difícil"; case .muy_dificil: return "Muy difícil" }
    }
    public var hex: String {
        switch self { case .facil: return "#4ade80"; case .moderada: return "#ffd166"; case .dificil: return "#ff9f4a"; case .muy_dificil: return "#ff6b6b" }
    }
    var upTo: Double { switch self { case .facil: return 8; case .moderada: return 16; case .dificil: return 36; case .muy_dificil: return .infinity } }
}

public struct SlopeClass: Sendable {
    public let max: Double, hex: String, label: String, range: String
    public static let all = [
        SlopeClass(max: 5, hex: "#4ade80", label: "Suave", range: "Menos de 5 %"),
        SlopeClass(max: 10, hex: "#ffd166", label: "Media", range: "5 a 10 %"),
        SlopeClass(max: 15, hex: "#ff9f4a", label: "Fuerte", range: "10 a 15 %"),
        SlopeClass(max: .infinity, hex: "#ff5a5f", label: "Muy empinada", range: "Más de 15 %"),
    ]
}
public struct SlopeRun: Sendable { public var cls: Int; public var length: Double; public var points: [GeoPoint] }

public struct RouteTiming: Sendable { public var start: Double?, end: Double?; public var moving: Double, total: Double }
public struct DifficultyEstimate: Sendable {
    public var level: Difficulty
    public var reasons: [(symbol: String, text: String)]
}
public struct ElevationProfile: Sendable {
    public struct P: Sendable { public var d: Double, ele: Double, lat: Double, lon: Double }
    public var total: Double, min: Double, max: Double, points: [P]

    public func at(_ d: Double) -> P {
        var lo = 0, hi = points.count - 1
        while hi - lo > 1 { let m = (lo + hi) / 2; if points[m].d <= d { lo = m } else { hi = m } }
        let a = points[lo], b = points[hi]
        let f = b.d > a.d ? Swift.max(0, Swift.min(1, (d - a.d) / (b.d - a.d))) : 0
        return P(d: a.d + (b.d - a.d) * f, ele: a.ele + (b.ele - a.ele) * f,
                 lat: a.lat + (b.lat - a.lat) * f, lon: a.lon + (b.lon - a.lon) * f)
    }
    // Menos puntos para dibujar, sin perder los picos.
    public func thinned(_ n: Int = 180) -> [P] {
        guard points.count > n * 2 else { return points }
        var out = [points[0]], i = 0
        for k in 1...n {
            let end = total * Double(k) / Double(n)
            var lo: P?, hi: P?
            while i < points.count && points[i].d <= end {
                if lo == nil || points[i].ele < lo!.ele { lo = points[i] }
                if hi == nil || points[i].ele > hi!.ele { hi = points[i] }
                i += 1
            }
            if let l = lo, let h = hi {
                if l.d == h.d { out.append(l) } else { out += l.d < h.d ? [l, h] : [h, l] }
            }
        }
        out.append(points[points.count - 1])
        return out
    }
}

public enum RouteAnalysis {
    // ---------- Tiempos ----------
    public static func timesOk(_ segments: [[GeoPoint]], sport: Sport, now: Double = Date().timeIntervalSince1970 * 1000) -> Bool {
        let flat = segments.flatMap { $0 }
        guard flat.count >= 2 else { return false }
        let pts = flat.filter { $0.time?.isFinite == true }
        guard pts.count >= 2, Double(pts.count) >= Double(flat.count) * 0.9 else { return false }
        let first = pts[0].time!, last = pts[pts.count - 1].time!
        if first < 631152000000 || last > now + 86400000 || last - first < 10000 { return false }
        var back = 0, same = 0, dist = 0.0
        let dt0 = pts[1].time! - pts[0].time!
        for i in 1..<pts.count {
            let dt = pts[i].time! - pts[i - 1].time!
            if dt < 0 { back += 1 }
            if dt == dt0 { same += 1 }
            dist += Geo.dist(pts[i - 1], pts[i])
        }
        if Double(back) > Double(pts.count) * 0.02 { return false }
        let avg = dist / ((last - first) / 1000)
        if avg > 14 { return false }
        if Double(same) >= Double(pts.count - 1) * 0.98 && avg > sport.maxSpeed { return false }
        return true
    }

    public static func timing(_ r: Route) -> RouteTiming? {
        if !r.light && r.source == .imported && !timesOk(r.segments, sport: r.sport) { return nil }
        guard r.stats.movingTime > 0 || r.stats.totalTime > 0 else { return nil }
        let ts = r.light ? [] : r.segments.flatMap { $0 }.compactMap(\.time)
        let start = r.startedAt ?? ts.first
        let span = ts.count > 1 ? (ts[ts.count - 1] - Swift.min(start ?? .infinity, ts[0])) / 1000 : 0
        let total = Swift.max(span, r.stats.totalTime, r.stats.movingTime)
        return RouteTiming(start: start, end: start.map { $0 + total * 1000 }, moving: r.stats.movingTime, total: total)
    }

    // ---------- Velocidad máxima (la mejor sostenida) ----------
    public static func maxSpeed(_ segments: [[GeoPoint]], sport: Sport, movingTime: Double = 0) -> Double? {
        let lim = sport.maxSpeed
        let win = sport == .bici ? 20.0 : sport == .correr ? 30.0 : 60.0
        var best = 0.0, covered = 0.0
        func med(_ v: [Double]) -> Double { v.sorted()[2] }
        for seg in segments {
            let raw = seg.filter { $0.time?.isFinite == true }
            guard raw.count >= 6 else { continue }
            var pts = raw
            for i in 2..<(raw.count - 2) {
                pts[i].lat = med((i - 2...i + 2).map { raw[$0].lat })
                pts[i].lon = med((i - 2...i + 2).map { raw[$0].lon })
            }
            var bad = [0]
            for i in 1..<raw.count {
                let dt = (raw[i].time! - raw[i - 1].time!) / 1000, d = Geo.dist(raw[i - 1], raw[i])
                bad.append(bad[i - 1] + (dt <= 0 || (d > 15 && d / dt > lim * 1.5) ? 1 : 0))
            }
            var j = 0, lastEnd = -Double.infinity
            guard pts.count > 4 else { continue }
            for i in 2..<(pts.count - 2) {
                if j < i { j = i }
                while j < pts.count - 3 && (pts[j].time! - pts[i].time! < win * 1000 || j - i < 3) { j += 1 }
                let dt = (pts[j].time! - pts[i].time!) / 1000
                if dt < win || dt > 90 || j - i < 3 { continue }
                if bad[Swift.min(raw.count - 1, j + 2)] - bad[i - 2] != 0 { continue }
                best = Swift.max(best, Geo.dist(pts[i], pts[j]) / dt)
                let from = Swift.max(lastEnd, pts[i].time!)
                if pts[j].time! > from { covered += (pts[j].time! - from) / 1000 }
                lastEnd = Swift.max(lastEnd, pts[j].time!)
            }
        }
        if best == 0 || best > lim { return nil }
        if movingTime > 0 && covered < movingTime * 0.5 { return nil }
        return best
    }

    // ---------- Tipo de ruta ----------
    public static func routeType(_ segments: [[GeoPoint]]) -> String? {
        let flat = segments.flatMap { $0 }
        guard flat.count >= 4 else { return nil }
        var cum = [0.0]
        for i in 1..<flat.count { cum.append(cum[i - 1] + Geo.dist(flat[i - 1], flat[i])) }
        let total = cum[cum.count - 1]
        guard total >= 300 else { return nil }
        let gap = Geo.dist(flat[0], flat[flat.count - 1])
        if gap > Swift.min(400, Swift.max(100, total * 0.08)) { return "Solo ida" }
        let N = 200
        var S: [(Double, Double)] = [], i = 0
        for k in 0...N {
            let d = total * Double(k) / Double(N)
            while i < flat.count - 2 && cum[i + 1] < d { i += 1 }
            let f = cum[i + 1] > cum[i] ? Swift.min(1, (d - cum[i]) / (cum[i + 1] - cum[i])) : 0
            S.append((flat[i].lat + (flat[i + 1].lat - flat[i].lat) * f, flat[i].lon + (flat[i + 1].lon - flat[i].lon) * f))
        }
        let half = N / 2, step = total / Double(N), tol = 35 + step / 2
        var near = 0, back = 0, moves = 0, prev: Int?
        for k in half...N {
            var best = Double.infinity, at = 0
            for m in 0...half { let d = Geo.dist(S[k].0, S[k].1, S[m].0, S[m].1); if d < best { best = d; at = m } }
            if best > tol { prev = nil; continue }
            near += 1
            if let p = prev, at != p { moves += 1; if at < p { back += 1 } }
            prev = at
        }
        return Double(near) >= Double(half + 1) * 0.75 && Double(back) >= Double(moves) * 0.7 ? "Ida y vuelta" : "Circular"
    }

    // ---------- Pendiente ----------
    public static func hasElevation(_ segments: [[GeoPoint]]) -> Bool {
        let flat = segments.flatMap { $0 }
        let n = flat.filter { $0.ele?.isFinite == true }.count
        return flat.count > 1 && Double(n) >= Double(flat.count) * 0.6 && flat.contains { ($0.ele ?? 0) != 0 }
    }

    public static func slopeRuns(_ segments: [[GeoPoint]]) -> [SlopeRun] {
        struct R { var c, s, e: Int; var len: Double }
        let window = 60.0, minRun = 40.0
        var out: [SlopeRun] = []
        for seg in segments {
            let pts = seg.filter { $0.ele?.isFinite == true }
            guard pts.count >= 2 else { continue }
            var cum = [0.0]
            for i in 1..<pts.count { cum.append(cum[i - 1] + Geo.dist(pts[i - 1], pts[i])) }
            var runs: [R] = [], lo = 0, hi = 0
            for i in 1..<pts.count {
                let mid = (cum[i - 1] + cum[i]) / 2
                while lo < i - 1 && cum[lo + 1] <= mid - window { lo += 1 }
                if hi < i { hi = i }
                while hi < pts.count - 1 && cum[hi] < mid + window { hi += 1 }
                let d = cum[hi] - cum[lo]
                let g = d > 0 ? abs(pts[hi].ele! - pts[lo].ele!) / d * 100 : 0
                let c = SlopeClass.all.firstIndex { g < $0.max } ?? 3
                let len = cum[i] - cum[i - 1]
                if let l = runs.last, l.c == c { runs[runs.count - 1].e = i; runs[runs.count - 1].len += len }
                else { runs.append(R(c: c, s: i, e: i, len: len)) }
            }
            var m: [R] = []
            for r in runs {
                if let l = m.last, r.len < minRun || l.c == r.c { m[m.count - 1].e = r.e; m[m.count - 1].len += r.len }
                else { m.append(r) }
            }
            if m.count > 1 && m[0].len < minRun { m[1].s = m[0].s; m[1].len += m[0].len; m.removeFirst() }
            var k = m.count - 2
            while k >= 0 {
                if m[k].c == m[k + 1].c { m[k].e = m[k + 1].e; m[k].len += m[k + 1].len; m.remove(at: k + 1) }
                k -= 1
            }
            for r in m { out.append(SlopeRun(cls: r.c, length: r.len, points: Array(pts[(r.s - 1)...r.e]))) }
        }
        return out
    }

    public static func estimate(distance: Double, gain: Double, steepM: Double, sport: Sport, hasEle: Bool) -> DifficultyEstimate? {
        guard hasEle, distance > 0 else { return nil }
        let k = sport == .bici ? 4.0 : 1.0
        let km = distance / 1000 / k, steep = steepM / 1000 / k
        let effort = km + gain / 100 + steep * 0.5
        let level = Difficulty.allCases.first { effort < $0.upTo } ?? .muy_dificil
        var reasons = [
            (symbol: "point.topleft.down.to.point.bottomright.curvepath", text: km < 6 ? "Distancia corta" : km < 12 ? "Distancia media" : "Distancia larga"),
            (symbol: "chart.line.uptrend.xyaxis", text: gain < 250 ? "Poca subida" : gain < 600 ? "Subida media" : "Mucha subida"),
        ]
        if steepM >= 300 && steepM >= distance * 0.15 { reasons.append((symbol: "triangle", text: "Partes muy empinadas")) }
        return DifficultyEstimate(level: level, reasons: reasons)
    }

    public static func profile(_ segments: [[GeoPoint]]) -> ElevationProfile? {
        var pts: [ElevationProfile.P] = [], d = 0.0
        for seg in segments {
            var prev: GeoPoint?
            for p in seg where p.ele?.isFinite == true {
                if let q = prev { d += Geo.dist(q, p) }
                pts.append(.init(d: d, ele: p.ele!, lat: p.lat, lon: p.lon))
                prev = p
            }
        }
        guard pts.count >= 2, d > 0 else { return nil }
        return ElevationProfile(total: d, min: pts.map(\.ele).min()!, max: pts.map(\.ele).max()!, points: pts)
    }
}

// Todo lo que se calcula de una ruta, una sola vez al abrirla.
public struct RouteInfo: Sendable {
    public var hasEle: Bool
    public var slopeMeters: [Double]?
    public var runs: [SlopeRun]
    public var time: RouteTiming?
    public var avg: Double?, vmax: Double?
    public var type: String?
    public var estimate: DifficultyEstimate?
    public var profile: ElevationProfile?

    public init(_ r: Route) {
        let ele = RouteAnalysis.hasElevation(r.segments)
        hasEle = ele || (r.light && (r.stats.gain > 0 || r.stats.loss > 0))
        runs = ele ? RouteAnalysis.slopeRuns(r.segments) : []
        if ele {
            var m = [0.0, 0, 0, 0]
            runs.forEach { m[$0.cls] += $0.length }
            slopeMeters = m
        }
        time = RouteAnalysis.timing(r)
        if let t = time, t.moving > 0, r.stats.distance >= 50 { avg = r.stats.distance / t.moving }
        if let t = time, !r.light { vmax = RouteAnalysis.maxSpeed(r.segments, sport: r.sport, movingTime: t.moving) }
        type = RouteAnalysis.routeType(r.segments)
        estimate = RouteAnalysis.estimate(distance: r.stats.distance, gain: r.stats.gain, steepM: slopeMeters?.last ?? 0, sport: r.sport, hasEle: hasEle)
        profile = ele ? RouteAnalysis.profile(r.segments) : nil
    }
    public func difficulty(of r: Route) -> (level: Difficulty?, own: Bool) {
        if let d = r.difficulty { return (d, true) }
        return (estimate?.level, false)
    }
}
