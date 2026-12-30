// Cuentas de rutas: distancia, tiempos, subida y bajada, formato.
// Es la versión Swift de js/features/rutas/geo.js (misma lógica, mismos números).
import Foundation

public struct GeoPoint: Hashable, Codable, Sendable {
    public var lat: Double, lon: Double
    public var ele: Double?
    public var time: Double?          // milisegundos, como en la web

    public init(_ lat: Double, _ lon: Double, _ ele: Double? = nil, _ time: Double? = nil) {
        self.lat = lat; self.lon = lon; self.ele = ele; self.time = time
    }
    // Se guarda como [lat, lon, altura, hora]: ocupa mucho menos en rutas largas.
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        lat = try c.decode(Double.self); lon = try c.decode(Double.self)
        ele = c.isAtEnd ? nil : try c.decodeIfPresent(Double.self)
        time = c.isAtEnd ? nil : try c.decodeIfPresent(Double.self)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(lat); try c.encode(lon)
        if let ele { try c.encode(ele) } else { try c.encodeNil() }
        if let time { try c.encode(time) } else { try c.encodeNil() }
    }
}

public enum Sport: String, Codable, CaseIterable, Identifiable, Sendable {
    case caminata, senderismo, correr, bici
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .caminata: return "Caminata"
        case .senderismo: return "Senderismo"
        case .correr: return "Correr"
        case .bici: return "Bici"
        }
    }
    public var maxSpeed: Double { switch self { case .caminata, .senderismo: return 4; case .correr: return 9; case .bici: return 25 } }
    public var pace: Bool { self != .bici }
    public var onFoot: Bool { self != .bici }          // se pueden contar los pasos
    public var autoPause: Bool { self == .correr || self == .bici }
    public var symbol: String {
        switch self {
        case .caminata: return "figure.walk"
        case .senderismo: return "figure.hiking"
        case .correr: return "figure.run"
        case .bici: return "figure.outdoor.cycle"
        }
    }
    public static func of(_ key: String?) -> Sport { key.flatMap(Sport.init(rawValue:)) ?? .senderismo }
}

public struct RouteStats: Hashable, Codable, Sendable {
    public var distance = 0.0, movingTime = 0.0, totalTime = 0.0, gain = 0.0, loss = 0.0
    public var maxEle: Double?, minEle: Double?
    public init(distance: Double = 0, movingTime: Double = 0, totalTime: Double = 0, gain: Double = 0,
                loss: Double = 0, maxEle: Double? = nil, minEle: Double? = nil) {
        self.distance = distance; self.movingTime = movingTime; self.totalTime = totalTime
        self.gain = gain; self.loss = loss; self.maxEle = maxEle; self.minEle = minEle
    }
}

public struct GeoBox: Hashable, Codable, Sendable {
    public var west: Double, south: Double, east: Double, north: Double
    public init(west: Double, south: Double, east: Double, north: Double) {
        self.west = west; self.south = south; self.east = east; self.north = north
    }
    public func union(_ o: GeoBox) -> GeoBox {
        GeoBox(west: min(west, o.west), south: min(south, o.south), east: max(east, o.east), north: max(north, o.north))
    }
    public func expanded(km: Double) -> GeoBox {
        let dLat = km / 110.54
        let dLon = km / (111.32 * cos((south + north) / 2 * .pi / 180))
        return GeoBox(west: west - dLon, south: south - dLat, east: east + dLon, north: north + dLat)
    }
}

public enum Geo {
    public static let earth = 6371008.8

    public static func dist(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = Double.pi / 180
        let a = sin((lat2 - lat1) * r / 2), b = sin((lon2 - lon1) * r / 2)
        let h = a * a + cos(lat1 * r) * cos(lat2 * r) * b * b
        return 2 * earth * asin(min(1, sqrt(h)))
    }
    public static func dist(_ a: GeoPoint, _ b: GeoPoint) -> Double { dist(a.lat, a.lon, b.lat, b.lon) }

    // Subida y bajada con un umbral para no sumar el ruido de la altura.
    public static func climb(_ points: [GeoPoint], threshold: Double = 3) -> (gain: Double, loss: Double) {
        var gain = 0.0, loss = 0.0, ref: Double?
        for p in points {
            guard let e = p.ele, e.isFinite else { continue }
            guard let r = ref else { ref = e; continue }
            let d = e - r
            if d >= threshold { gain += d; ref = e } else if d <= -threshold { loss -= d; ref = e }
        }
        return (gain, loss)
    }

    public static func stats(_ segments: [[GeoPoint]]) -> RouteStats {
        var s = RouteStats()
        var first: Double?, last: Double?
        for seg in segments {
            for (i, p) in seg.enumerated() {
                if let t = p.time { if first == nil { first = t }; last = t }
                if let e = p.ele, e.isFinite {
                    s.maxEle = max(s.maxEle ?? e, e); s.minEle = min(s.minEle ?? e, e)
                }
                guard i > 0 else { continue }
                let q = seg[i - 1], d = dist(q, p)
                s.distance += d
                if let a = q.time, let b = p.time {
                    let dt = (b - a) / 1000
                    if dt > 0 && dt <= 120 && d / dt > 0.3 { s.movingTime += dt }
                }
            }
        }
        let c = climb(segments.flatMap { $0 })
        s.gain = c.gain; s.loss = c.loss
        if let f = first, let l = last { s.totalTime = (l - f) / 1000 }
        return s
    }

    public static func bounds(_ segments: [[GeoPoint]], waypoints: [Waypoint] = []) -> GeoBox? {
        var b: GeoBox?
        func add(_ la: Double, _ lo: Double) {
            guard la.isFinite, lo.isFinite else { return }
            let p = GeoBox(west: lo, south: la, east: lo, north: la)
            b = b?.union(p) ?? p
        }
        segments.forEach { $0.forEach { add($0.lat, $0.lon) } }
        waypoints.forEach { add($0.lat, $0.lon) }
        return b
    }

    // Copia liviana de la línea para dibujar (Douglas-Peucker, en metros).
    public static func simplify(_ pts: [GeoPoint], tol: Double = 4) -> [GeoPoint] {
        guard pts.count > 2 else { return pts }
        var keep = [Bool](repeating: false, count: pts.count)
        keep[0] = true; keep[pts.count - 1] = true
        let cosLat = cos(pts[0].lat * .pi / 180)
        let xy = pts.map { ($0.lon * 111320 * cosLat, $0.lat * 110540) }
        var stack = [(0, pts.count - 1)]
        while let (a, b) = stack.popLast() {
            guard b > a + 1 else { continue }
            let dx = xy[b].0 - xy[a].0, dy = xy[b].1 - xy[a].1
            let len2 = dx * dx + dy * dy == 0 ? 1e-9 : dx * dx + dy * dy
            var maxD = 0.0, idx = -1
            for i in (a + 1)..<b {
                var t = ((xy[i].0 - xy[a].0) * dx + (xy[i].1 - xy[a].1) * dy) / len2
                t = max(0, min(1, t))
                let ex = xy[a].0 + t * dx - xy[i].0, ey = xy[a].1 + t * dy - xy[i].1
                let d = sqrt(ex * ex + ey * ey)
                if d > maxD { maxD = d; idx = i }
            }
            if maxD > tol && idx > 0 { keep[idx] = true; stack.append((a, idx)); stack.append((idx, b)) }
        }
        return zip(pts, keep).filter { $0.1 }.map { $0.0 }
    }

    // Punto de la línea más cercano: metros hasta la línea y desde el inicio.
    public static func nearest(_ segments: [[GeoPoint]], lat: Double, lon: Double) -> (d: Double, at: Double)? {
        var best: (d: Double, at: Double)?, cum = 0.0
        for seg in segments {
            for i in seg.indices {
                if i > 0 { cum += dist(seg[i - 1], seg[i]) }
                let d = dist(seg[i].lat, seg[i].lon, lat, lon)
                if best == nil || d < best!.d { best = (d, cum) }
            }
        }
        return best
    }

    // Línea en una caja de 0 a 1 para la pantalla bloqueada (x, y, x, y...).
    public static func thumbnail(_ segments: [[GeoPoint]], max n: Int = 60) -> [Float] {
        let flat = segments.flatMap { $0 }
        guard let b = bounds(segments), let last = flat.last else { return [] }
        var pts = simplify(flat, tol: 3)
        if pts.count > n {
            let step = Double(pts.count - 1) / Double(n - 1)
            pts = (0..<n).map { pts[Int((Double($0) * step).rounded())] }
        }
        if pts.last != last { pts.append(last) }
        let k = cos((b.south + b.north) / 2 * .pi / 180)
        let w = (b.east - b.west) * k, h = b.north - b.south
        let side = Swift.max(w, h, 0.0004)
        let ox = (side - w) / 2, oy = (side - h) / 2
        return pts.flatMap { p -> [Float] in
            let x = ((p.lon - b.west) * k + ox) / side, y = ((b.north - p.lat) + oy) / side
            return [Float((x * 1000).rounded() / 1000), Float((y * 1000).rounded() / 1000)]
        }
    }
}

// ---------- Formato ----------
public enum RouteFormat {
    static func comma(_ v: Double, _ decimals: Int) -> String {
        String(format: "%.\(decimals)f", v).replacingOccurrences(of: ".", with: ",")
    }
    public static func km(_ m: Double) -> String {
        guard m.isFinite else { return "0 m" }
        return m < 1000 ? "\(Int(m.rounded())) m" : "\(comma(m / 1000, m < 10000 ? 2 : 1)) km"
    }
    public static func duration(_ s: Double) -> String {
        let t = max(0, Int((s.isFinite ? s : 0).rounded()))
        let h = t / 3600, m = t % 3600 / 60, sec = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
    public static func paceOrSpeed(distance: Double, seconds: Double, pace: Bool) -> String {
        if distance < 50 || seconds <= 0 { return pace ? "–:– /km" : "0 km/h" }
        if pace {
            let s = seconds / (distance / 1000)
            guard s.isFinite, s <= 5999 else { return "–:– /km" }
            let t = Int(s.rounded())
            return String(format: "%d:%02d /km", t / 60, t % 60)
        }
        return "\(comma(distance / 1000 / (seconds / 3600), 1)) km/h"
    }
    public static func meters(_ m: Double?) -> String { m.map { "\(Int($0.rounded())) m" } ?? "–" }
    public static func kmh(_ ms: Double) -> String { "\(comma(ms * 3.6, 1)) km/h" }
}
