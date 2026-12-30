// La línea de la ruta sobre el mapa 3D. El mapa dice dónde cae en la pantalla
// cada uno de unos cuantos puntos de la ruta (ya sobre el terreno) y acá se
// arma la línea completa entre ellos, con sus colores.
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

public struct RouteTrace: Sendable {
    public struct Mark: Sendable { public var lat: Double, lon: Double, d: Double }
    struct Piece: Sendable { var a: Int; var f0: Double, f1: Double; var color: Int }   // entre la marca a y la a+1

    public let marks: [Mark]
    let pieces: [Piece]

    // Una marca cada `step` metros, más las esquinas.
    public init(_ scene: ShareScene, step: Double, limit: Int = 400) {
        let step = max(step, scene.total / Double(limit) * 1.6)
        var marks: [Mark] = [], pieces: [Piece] = [], seg: [ShareScene.Pt] = []
        func close() {
            defer { seg = [] }
            guard seg.count > 1 else { return }
            let corners = Set(Geo.simplify(seg.map { GeoPoint($0.lat, $0.lon) }, tol: step * 0.12))
            var from = marks.count
            for (i, p) in seg.enumerated() {
                let here = Mark(lat: p.lat, lon: p.lon, d: p.d)
                if i == 0 { marks.append(here); from = marks.count - 1; continue }
                let q = seg[i - 1], last = marks[marks.count - 1].d
                // Tramos largos entre dos puntos: marcas intermedias.
                let n = Int((p.d - last) / step)
                if n > 1, q.d > last { marks.append(Mark(lat: q.lat, lon: q.lon, d: q.d)) }
                let base = marks[marks.count - 1], more = Int((p.d - base.d) / step)
                if more > 1, base.d == q.d {
                    for k in 1..<more {
                        let f = Double(k) / Double(more)
                        marks.append(Mark(lat: q.lat + (p.lat - q.lat) * f, lon: q.lon + (p.lon - q.lon) * f, d: q.d + (p.d - q.d) * f))
                    }
                }
                let now = marks[marks.count - 1].d
                if i == seg.count - 1 || p.d - now >= step || (corners.contains(GeoPoint(p.lat, p.lon)) && p.d - now > step * 0.2) { marks.append(here) }
            }
            // Los colores, a la distancia exacta donde cambian.
            var a = from
            for i in 1..<seg.count {
                var d0 = seg[i - 1].d
                let d1 = seg[i].d, color = seg[i].color
                while d0 < d1, a + 1 < marks.count {
                    let m0 = marks[a].d, m1 = marks[a + 1].d
                    if m1 <= d0 { a += 1; continue }
                    let e = min(d1, m1), f0 = (d0 - m0) / (m1 - m0), f1 = (e - m0) / (m1 - m0)
                    if let l = pieces.last, l.a == a, l.color == color, abs(l.f1 - f0) < 1e-9 { pieces[pieces.count - 1].f1 = f1 }
                    else { pieces.append(Piece(a: a, f0: f0, f1: f1, color: color)) }
                    d0 = e
                }
            }
        }
        for p in scene.path { if p.gap { close() }; seg.append(p) }
        close()
        self.marks = marks; self.pieces = pieces
    }

    public struct Stroke: Sendable { public var color: Int; public var points: [CGPoint] }

    // at[i]: dónde está la marca i, o nil si queda detrás de la cámara.
    // Lo recorrido va por colores; lo que falta, aparte.
    public func strokes(_ at: [CGPoint?], done d: Double) -> (done: [Stroke], rest: [[CGPoint]]) {
        var done: [Stroke] = [], rest: [[CGPoint]] = []
        var doneEnd: (a: Int, f: Double)?, restEnd: (a: Int, f: Double)?
        func joins(_ e: (a: Int, f: Double)?, _ p: Piece, _ f: Double) -> Bool {
            guard let e else { return false }
            return (e.a == p.a && abs(e.f - f) < 1e-9) || (e.a == p.a - 1 && e.f > 1 - 1e-9 && f < 1e-9)
        }
        for p in pieces {
            guard p.a + 1 < at.count, let a = at[p.a], let b = at[p.a + 1] else { continue }
            func mix(_ f: Double) -> CGPoint { CGPoint(x: Double(a.x) + (Double(b.x) - Double(a.x)) * f, y: Double(a.y) + (Double(b.y) - Double(a.y)) * f) }
            let m0 = marks[p.a].d, m1 = marks[p.a + 1].d
            let cut = max(p.f0, min(p.f1, m1 > m0 ? (d - m0) / (m1 - m0) : 1))
            if cut > p.f0 {
                let joined = joins(doneEnd, p, p.f0)
                if joined, done[done.count - 1].color == p.color { done[done.count - 1].points.append(mix(cut)) }
                else { done.append(Stroke(color: p.color, points: [mix(p.f0), mix(cut)])) }
                doneEnd = (p.a, cut)
            }
            if cut < p.f1 {
                if joins(restEnd, p, cut) { rest[rest.count - 1].append(mix(p.f1)) } else { rest.append([mix(cut), mix(p.f1)]) }
                restEnd = (p.a, p.f1)
            }
        }
        return (done, rest)
    }
}
