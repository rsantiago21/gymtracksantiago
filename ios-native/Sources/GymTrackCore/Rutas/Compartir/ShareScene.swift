// La ruta lista para dibujar en lo que se comparte (sticker, imagen y video).
// Son las cuentas de share-draw.js; acá no se dibuja nada.
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

public struct ShareCell: Hashable, Sendable {
    public var label: String, value: String
    public init(_ label: String, _ value: String) { self.label = label; self.value = value }
}

// Dónde cae cada punto del mundo (Web Mercator, de 0 a 1) en el lienzo.
public struct ShareView: Sendable {
    public var k: Double, cx: Double, cy: Double, ox: Double, oy: Double
    public func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: (x - cx) * k + ox, y: (y - cy) * k + oy) }
    public func point(_ p: ShareScene.Pt) -> CGPoint { point(p.x, p.y) }
    // El mundo que se ve en un lienzo de w × h: izquierda, arriba y ancho.
    public func world(_ w: Double, _ h: Double) -> (left: Double, top: Double, width: Double, height: Double) {
        (cx - ox / k, cy - oy / k, w / k, h / k)
    }
}

public struct ShareScene: Sendable {
    public static let width = 1080.0, height = 1920.0
    public static let plain = "#ff9f4a"        // rutas sin alturas: un solo color

    public struct Pt: Sendable {
        public var x: Double, y: Double         // Web Mercator, el mundo de 0 a 1
        public var d: Double, t: Double, up: Double   // metros, segundos en movimiento y subida hasta acá
        public var ele: Double?
        public var color: Int                   // color del tramo que LLEGA a este punto (-1: sin alturas)
        public var gap: Bool                    // acá empieza otro tramo
        public var lat: Double { atan(sinh(.pi * (1 - 2 * y))) * 180 / .pi }
        public var lon: Double { x * 360 - 180 }
    }
    public struct Head: Sendable { public var x: Double, y: Double, d: Double, t: Double, up: Double, color: Int, index: Int }

    public let path: [Pt]
    public let x0: Double, x1: Double, y0: Double, y1: Double
    public let total: Double                    // metros de la línea
    public let worldM: Double                   // metros del ancho del mundo a esta latitud
    public let stats: RouteStats
    public let movingTotal: Double
    public let profile: ElevationProfile?
    public let name: String, sport: String, date: String
    public let dist: ShareCell
    public let up: ShareCell?, time: ShareCell?, pace: ShareCell?, top: ShareCell?
    let usesPace: Bool
    let highest: [Double?]                      // lo más alto hasta cada punto de la línea

    public static func mercX(_ lon: Double) -> Double { (lon + 180) / 360 }
    public static func mercY(_ lat: Double) -> Double {
        let s = sin(lat * .pi / 180)
        return 0.5 - log((1 + s) / (1 - s)) / (4 * .pi)
    }
    public static func hex(_ color: Int) -> String { color < 0 ? plain : SlopeClass.all[min(color, 3)].hex }

    // usesPace: ritmo o velocidad, según lo que él eligió para ese deporte.
    public init?(_ route: Route, info: RouteInfo, usesPace: Bool) {
        let runs: [(Int, [GeoPoint])] = info.runs.isEmpty
            ? route.segments.filter { $0.count > 1 }.map { (-1, $0) } : info.runs.map { ($0.cls, $0.points) }
        var pts: [Pt] = [], last: GeoPoint?, d = 0.0, moving = 0.0, up = 0.0, ref: Double?
        for (cls, run) in runs {
            for (i, p) in run.enumerated() {
                if i == 0, p == last { continue }      // el tramo de color sigue donde terminó el anterior
                let gap = i == 0
                if !gap, let q = last {
                    let m = Geo.dist(q, p)
                    d += m
                    if let a = q.time, let b = p.time {
                        let dt = (b - a) / 1000
                        if dt > 0 && dt <= 120 && m / dt > 0.3 { moving += dt }
                    }
                }
                if let e = p.ele {
                    if let r = ref { if e - r >= 3 { up += e - r; ref = e } else if r - e >= 3 { ref = e } } else { ref = e }
                }
                pts.append(Pt(x: Self.mercX(p.lon), y: Self.mercY(p.lat), d: d, t: moving, up: up, ele: p.ele, color: cls, gap: gap))
                last = p
            }
        }
        guard pts.count > 1, let first = route.segments.first(where: { !$0.isEmpty })?.first else { return nil }
        let xs = pts.map(\.x), ys = pts.map(\.y)
        x0 = xs.min()!; x1 = xs.max()!; y0 = ys.min()!; y1 = ys.max()!
        // Menos puntos: en 1080 px no se nota y el video dibuja la línea en cada cuadro.
        let eps = max(x1 - x0, y1 - y0) / 1100
        var thin: [Pt] = []
        for (i, p) in pts.enumerated() {
            guard let k = thin.last, i + 1 < pts.count else { thin.append(p); continue }
            let q = pts[i + 1]
            if p.gap || q.gap || q.color != p.color || hypot(p.x - k.x, p.y - k.y) >= eps { thin.append(p) }
        }
        path = thin
        self.usesPace = usesPace
        var most: Double?
        highest = thin.map { q in if let e = q.ele { most = max(most ?? e, e) }; return most }
        total = d > 0 ? d : 1
        worldM = 40075016.7 * cos(first.lat * .pi / 180)
        stats = route.stats
        movingTotal = info.time?.moving ?? 0
        profile = info.profile
        name = route.name.isEmpty ? "Ruta" : route.name
        sport = route.sport.label
        // La fecha de la ruta de prueba no es de verdad: no se pone.
        date = route.demo ? "" : info.time?.start.map { Self.day.string(from: Date(timeIntervalSince1970: $0 / 1000)).replacingOccurrences(of: ".", with: "") } ?? ""
        let st = route.stats
        dist = ShareCell("Distancia", RouteFormat.km(st.distance))
        self.up = info.hasEle ? ShareCell("Subida", RouteFormat.meters(st.gain)) : nil
        time = movingTotal > 0 ? ShareCell("Tiempo", RouteFormat.duration(movingTotal)) : nil
        pace = info.avg == nil ? nil : ShareCell(usesPace ? "Ritmo" : "Velocidad", RouteFormat.paceOrSpeed(distance: st.distance, seconds: movingTotal, pace: usesPace))
        top = info.hasEle && st.maxEle != nil ? ShareCell("Altura máx.", RouteFormat.meters(st.maxEle)) : nil
    }
    private static let day: DateFormatter = { let f = DateFormatter(); f.locale = Dates.locale; f.dateFormat = "d MMM yyyy"; return f }()

    public var stickerCells: [ShareCell] { Array([dist, up, time, top].compactMap { $0 }.prefix(3)) }
    public var cardCells: [ShareCell] { [dist, up, time, pace ?? top].compactMap { $0 } }

    // ---------- Vistas ----------
    public func view(in r: CGRect, minMpp: Double = 0) -> ShareView {
        var k = min(r.width / max(x1 - x0, 1e-9), r.height / max(y1 - y0, 1e-9))
        if minMpp > 0 { k = min(k, worldM / minMpp) }
        return ShareView(k: k, cx: (x0 + x1) / 2, cy: (y0 + y1) / 2, ox: r.midX, oy: r.midY)
    }
    public var stickerHeight: Double {
        let lineW = Self.width - 48 * 2 - 40
        return max(150, min(760, lineW * (y1 - y0) / max(x1 - x0, 1e-9))).rounded()
    }

    // ---------- La línea ----------
    // Un punto intermedio a `d` metros del inicio.
    public func at(_ d: Double) -> Head {
        var lo = 0, hi = path.count - 1
        while hi - lo > 1 { let m = (lo + hi) / 2; if path[m].d <= d { lo = m } else { hi = m } }
        let a = path[lo], b = path[hi]
        let f = b.d > a.d ? max(0, min(1, (d - a.d) / (b.d - a.d))) : 0
        func mix(_ p: Double, _ q: Double) -> Double { p + (q - p) * f }
        return Head(x: mix(a.x, b.x), y: mix(a.y, b.y), d: d, t: mix(a.t, b.t), up: mix(a.up, b.up), color: b.color, index: lo)
    }
    // Los trazos por color, hasta `end` o hasta el final.
    public func strokes(_ v: ShareView, to end: Head? = nil) -> [(color: Int, points: [CGPoint])] {
        var out: [(color: Int, points: [CGPoint])] = [], prev: CGPoint?, open = false
        func push(_ q: CGPoint, _ color: Int, _ gap: Bool) {
            guard !gap, let p = prev else { open = false; prev = q; return }
            if !open || out[out.count - 1].color != color { out.append((color, [p])); open = true }
            out[out.count - 1].points.append(q)
            prev = q
        }
        for i in 0..<(end.map { $0.index + 1 } ?? path.count) { push(v.point(path[i]), path[i].color, path[i].gap) }
        if let e = end { push(v.point(e.x, e.y), e.color, false) }
        return out
    }

    // ---------- Perfil de altura ----------
    public func profileLine(in r: CGRect) -> [(p: CGPoint, d: Double)] {
        guard let q = profile else { return [] }
        let span = max(20, q.max - q.min)
        return q.thinned(260).map { (CGPoint(x: r.minX + $0.d / q.total * r.width, y: r.maxY - ($0.ele - q.min) / span * r.height), $0.d) }
    }
    // Color de la línea a cierta distancia, para pintar el perfil.
    public func color(at d: Double) -> Int { path[path.firstIndex { $0.d >= d && $0.d > 0 } ?? path.count - 1].color }

    // ---------- Números que suben ----------
    // Terminan justo en los de la ruta. p de 0 a 1.
    public func counters(_ p: Double, _ head: Head) -> [ShareCell] {
        let last = path[path.count - 1]
        func part(_ now: Double, _ all: Double, _ end: Double) -> Double { p >= 1 ? end : all > 0 ? end * now / all : end * p }
        let m = stats.distance * p
        let km = stats.distance < 1000 ? RouteFormat.km(m) : "\(RouteFormat.comma(m / 1000, stats.distance < 10000 ? 2 : 1)) km"
        return [
            ShareCell(dist.label, km),
            up.map { ShareCell($0.label, RouteFormat.meters(part(head.up, last.up, stats.gain))) },
            time.map { ShareCell($0.label, RouteFormat.duration(part(head.t, last.t, movingTotal))) },
        ].compactMap { $0 }
    }
    // Velocidad en ese momento (promedio de unos cientos de metros).
    public func speed(at d: Double) -> Double? {
        guard movingTotal > 0, let end = path.last, end.t > 0 else { return nil }
        let w = max(120, min(800, total * 0.03))
        let a = at(max(0, d - w)), b = at(min(total, d + w))
        return b.t - a.t > 1 ? (b.d - a.d) / (b.t - a.t) : nil
    }
    public func elevation(at d: Double) -> Double? { profile.map { $0.at(d / total * $0.total).ele } }
}

// ---------- Tiempos del video plano ----------
public func shareEase(_ t: Double) -> Double { let x = max(0, min(1, t)); return x * x * (3 - 2 * x) }

// La cámara arranca viendo toda la ruta, se acerca al inicio, sigue el punto
// mientras los números suben y al final se aleja con los totales.
public struct FlatFlight: Sendable {
    public static let intro = 0.8, outro = 2.4
    public struct Frame: Sendable { public var p: Double, near: Double, zoom: Double, view: ShareView, ox: Double, oy: Double, head: ShareScene.Head }
    public let base: ShareView, zoom: Double, mapTop: Double
    private let cam: [(x: Double, y: Double)]
    private let scene: ShareScene
    static let mapBottom = 1130.0

    public static func rect(mapTop: Double) -> CGRect { CGRect(x: 110, y: mapTop, width: ShareScene.width - 220, height: mapBottom - mapTop) }

    public init(_ scene: ShareScene, mapTop: Double) {
        self.scene = scene; self.mapTop = mapTop
        base = scene.view(in: Self.rect(mapTop: mapTop), minMpp: 1.2)
        zoom = max(1, min(1.9, scene.worldM / base.k / 1.6))    // en rutas cortas el satélite ya no da más
        // Camino de la cámara: el punto, suavizado para que no tiemble en las curvas.
        let n = 240, r = 14
        let raw = (0...n).map { scene.at(scene.total * Double($0) / Double(n)) }
        cam = raw.indices.map { i in
            var x = 0.0, y = 0.0
            for j in (i - r)...(i + r) { let q = raw[max(0, min(n, j))]; x += q.x; y += q.y }
            let k = Double(2 * r + 1)
            return (x / k, y / k)
        }
    }
    public static func progress(_ t: Double, intro: Double, end: Double) -> Double {
        let run = max(0, min(1, (t - intro) / (end - intro)))
        return run * 0.85 + shareEase(run) * 0.15              // arranca y termina suave
    }
    public func frame(_ t: Double, seconds: Double) -> Frame {
        let W = ShareScene.width, H = ShareScene.height, t1 = seconds - Self.outro
        let p = Self.progress(t, intro: Self.intro, end: t1)
        let near = shareEase((t - 0.3) / 1.5) * (1 - shareEase((t - t1 + 0.2) / 1.4))
        let z = 1 + (zoom - 1) * near
        let f = p * Double(cam.count - 1), i = min(cam.count - 2, Int(f)), g = f - Double(i)
        let c = base.point(cam[i].x + (cam[i + 1].x - cam[i].x) * g, cam[i].y + (cam[i + 1].y - cam[i].y) * g)
        func lim(_ v: Double, _ a: Double) -> Double { max(a, min(0, v)) }
        let ox = lim(W / 2 - c.x * z, W - W * z), oy = lim((mapTop + Self.mapBottom) / 2 - c.y * z, H - H * z)
        let v = ShareView(k: base.k * z, cx: base.cx, cy: base.cy, ox: base.ox * z + ox, oy: base.oy * z + oy)
        return Frame(p: p, near: near, zoom: z, view: v, ox: ox, oy: oy, head: scene.at(scene.total * p))
    }
}

// ---------- Puntos y fotos que pasan en el video ----------
public struct ShareMoment: Sendable, Identifiable {
    public var id: String, label: String, type: WaypointType
    public var photo: Bool
    public var at: Double                 // metros desde el inicio
    public var start = 0.0, end = 0.0     // segundos del video
    // Entra y sale suave.
    public func alpha(_ t: Double) -> Double { max(0, min(1, min((t - start) / 0.25, (end - t) / 0.25))) }

    // Uno a la vez y sin atraso: primero las fotos; los nombres solos, donde quepan.
    public static func plan(_ route: Route, total: Double, intro: Double, end: Double, time known: ((Double) -> Double)? = nil) -> [ShareMoment] {
        var all: [ShareMoment] = route.waypoints.compactMap { w in
            guard let n = Geo.nearest(route.segments, lat: w.lat, lon: w.lon), n.d < 400 else { return nil }
            return ShareMoment(id: w.id, label: w.name.isEmpty ? w.type.label : w.name, type: w.type, photo: w.photo || w.sample != nil, at: n.at)
        }
        all += route.photos.compactMap { p in
            guard let la = p.lat, let lo = p.lon, let n = Geo.nearest(route.segments, lat: la, lon: lo), n.d < 400 else { return nil }
            return ShareMoment(id: p.id, label: "A \(RouteFormat.km(n.at)) del inicio", type: .otro, photo: true, at: n.at)
        }
        all.sort { $0.at < $1.at }
        guard end > intro, total > 0 else { return [] }
        let long = max(1.3, min(2.4, (end - intro) / 8))
        func time(_ d: Double) -> Double {
            if let known { return known(d / total) }
            var lo = intro, hi = end
            for _ in 0..<30 { let m = (lo + hi) / 2; if FlatFlight.progress(m, intro: intro, end: end) * total < d { lo = m } else { hi = m } }
            return hi
        }
        var out: [ShareMoment] = []
        for photos in [true, false] {
            for var m in all where m.photo == photos {
                let t = time(m.at), len = photos ? long : 1.3
                m.start = max(0.2, t - 0.35)
                for o in out.sorted(by: { $0.start < $1.start }) where m.start < o.end && m.start + len > o.start { m.start = o.end }
                m.end = m.start + len
                // Si ya quedó lejos del punto, mejor no ponerlo.
                if m.start - t > (photos ? 1.2 : 0.4) || out.contains(where: { m.start < $0.end - 1e-9 && m.end > $0.start + 1e-9 }) { continue }
                out.append(m)
            }
        }
        return out.sorted { $0.start < $1.start }
    }
}
