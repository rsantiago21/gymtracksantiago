// El vuelo de dron: dónde está la cámara en cada momento del video 3D.
// Arranca viendo toda la ruta, baja al inicio, la sigue por detrás y al final
// sube otra vez con los totales. Acá son solo cuentas; el mapa lo pone la pantalla.
import Foundation

public struct DroneShot: Sendable, Equatable {
    public var lat: Double, lon: Double       // hacia dónde mira
    public var distance: Double               // metros de la cámara a ese lugar
    public var pitch: Double, heading: Double // grados; 0 = desde arriba / hacia el norte
    public var progress: Double               // de 0 a 1 en la ruta
    public var headLat: Double, headLon: Double   // dónde va el punto
}

public struct DroneFlight: Sendable {
    public static let intro = 2.0, outro = 2.8
    static let fps = 30.0
    // Ángulo de visión vertical del mapa de Apple.
    static let fov = 30.2
    // El mapa de Apple solo deja inclinar la cámara cuando está cerca (medido
    // en el simulador, con el mapa a 540×960 puntos): más lejos se queda en 34°.
    static let near = 3450.0, widePitch = 33.0, closePitch = 60.0
    // La parte libre del cuadro (entre el nombre y los números) queda más arriba
    // del centro: el punto se pone ahí, a esta fracción de media pantalla.
    static let lift = 0.16

    public let seconds: Double
    public let distance: Double               // distancia siguiendo la ruta
    public let shots: [DroneShot]

    public static func progress(_ t: Double, seconds: Double) -> Double {
        FlatFlight.progress(t, intro: intro, end: seconds - outro)
    }

    public init(_ scene: ShareScene, seconds: Double) {
        self.seconds = seconds
        typealias V = (x: Double, y: Double)
        let end = seconds - Self.outro, total = scene.total
        let cx = (scene.x0 + scene.x1) / 2, cy = (scene.y0 + scene.y1) / 2
        // Metros hacia el este y hacia el norte desde el centro de la ruta.
        func meters(_ x: Double, _ y: Double) -> V { ((x - cx) * scene.worldM, (cy - y) * scene.worldM) }

        // La línea a pasos iguales. Donde hay un corte (una pausa), el punto pasa
        // volando de un tramo al otro en vez de saltar.
        var us = [0.0]
        for (a, b) in zip(scene.path, scene.path.dropFirst()) {
            let jump = b.gap ? min(hypot(b.x - a.x, b.y - a.y) * scene.worldM, total * 0.1) : 0
            us.append(us[us.count - 1] + max(0, b.d - a.d) + jump)
        }
        let M = 1400, length = us[us.count - 1], ds = length / Double(M)
        var line: [V] = [], eles: [Double] = [], done: [Double] = [], k = 0
        for i in 0...M {
            let u = Double(i) * ds
            while k < us.count - 2 && us[k + 1] < u { k += 1 }
            let a = scene.path[k], b = scene.path[k + 1], f = us[k + 1] > us[k] ? max(0, min(1, (u - us[k]) / (us[k + 1] - us[k]))) : 1
            let d = a.d + (b.d - a.d) * f
            line.append(meters(a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f))
            eles.append(scene.elevation(at: d) ?? 0)
            done.append(d / total)
        }
        func doneAt(_ d: Double) -> Double {
            let f = max(0, min(Double(M), d / ds)), i = min(M - 1, Int(f))
            return done[i] + (done[i + 1] - done[i]) * (f - Double(i))
        }
        func smooth(_ sigma: Double) -> [V] {
            let s = max(sigma / ds, 0.5), r = min(M, Int(s * 2.5) + 1)
            let w = (-r...r).map { exp(-0.5 * pow(Double($0) / s, 2)) }
            return (0...M).map { i -> V in
                var x = 0.0, y = 0.0, n = 0.0
                for j in -r...r { let q = line[max(0, min(M, i + j))], k = w[j + r]; x += q.x * k; y += q.y * k; n += k }
                return (x / n, y / n)
            }
        }
        func sample(_ a: [V], _ d: Double) -> V {
            let f = max(0, min(Double(M), d / ds)), i = min(M - 1, Int(f)), g = f - Double(i)
            return (a[i].x + (a[i + 1].x - a[i].x) * g, a[i].y + (a[i + 1].y - a[i].y) * g)
        }
        func ele(_ d: Double) -> Double { eles[max(0, min(M, Int((d / ds).rounded())))] }

        // ---------- Qué tan lejos ----------
        // Según lo rápido que pasa el terreno: que cada lugar se vea un par de
        // segundos. En rutas muy largas para el tiempo que hay, vuela alto.
        let wide = Self.overview(line, heading: 0).distance
        let speed = length / (end - Self.intro)
        let close = Self.near - 50
        let D = max(420, min(speed * 1.9 <= close ? speed * 1.9 : speed <= close * 1.3 ? close : speed * 1.3, max(420, wide * 0.6), 60000))
        distance = D

        // ---------- Rumbo ----------
        let count = Int((seconds * Self.fps).rounded()) + 1
        let ts = (0..<count).map { Double($0) / Self.fps }
        let ps = ts.map { Self.progress($0, seconds: seconds) }
        let soft = smooth(D * 0.4), track = smooth(D * 0.16)
        var heads: [Double] = []
        for p in ps {
            let d = p * length, a = sample(soft, max(0, min(d, length - D * 0.5) - D * 0.35)), b = sample(soft, max(d, D * 0.4) + D * 0.5)
            let dx = b.x - a.x, dy = b.y - a.y
            var h = heads.last ?? 0
            if hypot(dx, dy) > D * 0.06 || heads.isEmpty { h = atan2(dx, dy) * 180 / .pi }
            // Sin saltos al pasar por el norte.
            if let q = heads.last { h = q + Self.turn(from: q, to: h) }
            heads.append(h)
        }
        heads = Self.gauss(heads, sigma: 0.55 * Self.fps)
        let maxTurn = 42 / Self.fps                              // grados por cuadro: sin mareos
        for i in heads.indices.dropFirst() { heads[i] = heads[i - 1] + max(-maxTurn, min(maxTurn, heads[i] - heads[i - 1])) }
        heads = Self.gauss(heads, sigma: 0.3 * Self.fps)

        // ---------- Inclinación ----------
        // Si atrás el terreno es más alto (bajando), se mira más desde arriba
        // para que el cerro no tape.
        var pitches: [Double] = ps.map { p in
            let d = p * length, back = D * 0.88
            let a = sample(soft, d - back), b = sample(soft, d), away = hypot(a.x - b.x, a.y - b.y)
            guard away > back * 0.3 else { return Self.closePitch }
            let slope = atan((ele(max(0, d - back)) - ele(d)) / away) * 180 / .pi
            return Self.closePitch - max(0, min(18, slope * 0.9))
        }
        pitches = Self.gauss(pitches, sigma: 0.6 * Self.fps)

        // ---------- Vista de toda la ruta ----------
        let axis = Self.axis(line)
        func whole(_ near: Double) -> (heading: Double, c: V, distance: Double) {
            var h = near
            if let a = axis { let b = near + Self.turn(from: near, to: a); h = abs(b - near) <= 90 ? b : near + Self.turn(from: near, to: a + 180) }
            let o = Self.overview(line, heading: h)
            return (h, (o.x, o.y), o.distance)
        }
        let first = whole(heads[0]), final = whole(heads[count - 1])

        // ---------- Acercarse y alejarse ----------
        let nears = ts.map { t in t < seconds / 2 ? shareEase((t - 0.35) / (Self.intro + 0.9)) : 1 - shareEase((t - end + 0.2) / 1.9) }
        // De lejos a cerca en proporción: se siente parejo.
        let dists = (0..<count).map { i -> Double in
            let far = (ts[i] < seconds / 2 ? first : final).distance
            return exp(log(far) + (log(D) - log(far)) * nears[i])
        }
        // Cuadros que faltan para (o que pasaron desde) estar lejos: ahí se va inclinando.
        var gap = dists.map { $0 > Self.near ? 0 : count }
        for i in gap.indices.dropFirst() { gap[i] = min(gap[i], gap[i - 1] + 1) }
        for i in gap.indices.dropLast().reversed() { gap[i] = min(gap[i], gap[i + 1] + 1) }

        var out: [DroneShot] = []
        for i in 0..<count {
            let t = ts[i], half = t < seconds / 2, near = nears[i], dist = dists[i], o = half ? first : final
            // El lugar al que mira se corre con la distancia: baja derecho hacia el punto.
            let w = o.distance - D > 1 ? (o.distance - dist) / (o.distance - D) : near
            let tilt = min(near, shareEase(Double(gap[i]) / Self.fps / 1.1))
            let pitch = Self.widePitch + (pitches[i] - Self.widePitch) * tilt
            let spin = half ? 0 : max(0, t - end) * 3                 // sigue girando apenas mientras se leen los totales
            let heading = o.heading + Self.turn(from: o.heading, to: heads[i]) * near + spin
            let c = sample(track, ps[i] * length)
            let back = Self.shift(pitch: pitch) * dist, r = heading * .pi / 180
            let x = o.c.x + (c.x - o.c.x) * w - sin(r) * back, y = o.c.y + (c.y - o.c.y) * w - cos(r) * back
            func place(_ x: Double, _ y: Double) -> (lat: Double, lon: Double) {
                (atan(sinh(.pi * (1 - 2 * (cy - y / scene.worldM)))) * 180 / .pi, (cx + x / scene.worldM) * 360 - 180)
            }
            let look = place(x, y), dot = sample(line, ps[i] * length), head = place(dot.x, dot.y)
            var deg = heading.truncatingRemainder(dividingBy: 360)
            if deg < 0 { deg += 360 }
            out.append(DroneShot(lat: look.lat, lon: look.lon, distance: dist, pitch: pitch, heading: deg,
                                 progress: ps[i] >= 1 ? 1 : doneAt(ps[i] * length), headLat: head.lat, headLon: head.lon))
        }
        shots = out
    }

    public func shot(_ t: Double) -> DroneShot {
        let f = max(0, min(Double(shots.count - 1), t * Self.fps)), i = min(shots.count - 2, Int(f)), g = f - Double(i)
        let a = shots[i], b = shots[i + 1]
        func mix(_ p: Double, _ q: Double) -> Double { p + (q - p) * g }
        var h = (a.heading + Self.turn(from: a.heading, to: b.heading) * g).truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        return DroneShot(lat: mix(a.lat, b.lat), lon: mix(a.lon, b.lon), distance: mix(a.distance, b.distance),
                         pitch: mix(a.pitch, b.pitch), heading: h, progress: mix(a.progress, b.progress),
                         headLat: mix(a.headLat, b.headLat), headLon: mix(a.headLon, b.headLon))
    }

    // Qué tan adelante de la cámara queda un lugar, en proporción a la distancia
    // (1 = donde mira; 0 o menos = detrás).
    public static func depth(_ s: DroneShot, lat: Double, lon: Double) -> Double {
        let n = (lat - s.lat) * 110574, e = (lon - s.lon) * 111320 * cos(s.lat * .pi / 180), h = s.heading * .pi / 180
        return 1 + (e * sin(h) + n * cos(h)) / s.distance * sin(s.pitch * .pi / 180)
    }

    // Segundo del video en que el punto lleva esa parte de la ruta.
    public func time(of progress: Double) -> Double {
        Double(shots.firstIndex { $0.progress >= progress } ?? shots.count - 1) / Self.fps
    }

    // ---------- Ayudas ----------
    static func turn(from a: Double, to b: Double) -> Double {
        var d = (b - a).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 } else if d < -180 { d += 360 }
        return d
    }
    // Cuánto más atrás hay que mirar para que el punto quede `lift` arriba del
    // centro, en proporción a la distancia.
    static func shift(pitch: Double) -> Double {
        let r = Double.pi / 180, down = (90 - pitch) * r, a = atan(lift * tan(fov / 2 * r))
        return cos(pitch * r) * (1 / tan(max(0.05, down - a)) - 1 / tan(down))
    }
    static func gauss(_ v: [Double], sigma: Double) -> [Double] {
        let r = Int(sigma * 2.5) + 1, w = (-r...r).map { exp(-0.5 * pow(Double($0) / sigma, 2)) }
        return v.indices.map { i in
            var s = 0.0, n = 0.0
            for j in -r...r { let k = w[j + r]; s += v[max(0, min(v.count - 1, i + j))] * k; n += k }
            return s / n
        }
    }
    // Dirección a lo largo de la ruta (grados), o nil si no es alargada.
    static func axis(_ p: [(x: Double, y: Double)]) -> Double? {
        let n = Double(p.count), mx = p.reduce(0) { $0 + $1.x } / n, my = p.reduce(0) { $0 + $1.y } / n
        var xx = 0.0, yy = 0.0, xy = 0.0
        for q in p { let a = q.x - mx, b = q.y - my; xx += a * a; yy += b * b; xy += a * b }
        let mid = (xx + yy) / 2, dif = sqrt(pow((xx - yy) / 2, 2) + xy * xy)
        guard mid + dif > (mid - dif) * 1.7 else { return nil }
        return atan2(2 * xy, yy - xx) / 2 * 180 / .pi
    }
    // Centro y distancia para que quepa toda con ese rumbo.
    static func overview(_ p: [(x: Double, y: Double)], heading: Double) -> (x: Double, y: Double, distance: Double) {
        let r = heading * .pi / 180, s = sin(r), c = cos(r)
        var a0 = Double.infinity, a1 = -Double.infinity, b0 = Double.infinity, b1 = -Double.infinity
        for q in p {
            let a = q.x * c - q.y * s, b = q.x * s + q.y * c        // a la derecha y hacia adelante
            a0 = min(a0, a); a1 = max(a1, a); b0 = min(b0, b); b1 = max(b1, b)
        }
        let v = tan(fov / 2 * .pi / 180), h = v * 9 / 16
        let wide = (a1 - a0) / 2 / (h * 0.74), tall = (b1 - b0) / 2 * cos(widePitch * .pi / 180) / (v * 0.36)
        let a = (a0 + a1) / 2, b = (b0 + b1) / 2
        return (a * c + b * s, b * c - a * s, max(900, wide, tall))
    }
}
