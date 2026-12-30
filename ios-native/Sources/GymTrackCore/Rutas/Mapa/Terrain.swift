// Relieve y curvas de nivel, calculados en el teléfono desde la altura del
// terreno (AWS Terrain Tiles, formato terrarium).
import Foundation

// Alturas de un pedazo de 256×256.
public struct HeightTile: Sendable {
    public let h: [Float]
    public init(h: [Float]) { self.h = h }
    // rgba: 256×256×4
    public init(rgba: [UInt8]) {
        var out = [Float](repeating: 0, count: 65536)
        for i in 0..<65536 { let k = i * 4; out[i] = Float(rgba[k]) * 256 + Float(rgba[k + 1]) + Float(rgba[k + 2]) / 256 - 32768 }
        h = out
    }
    public func at(_ x: Int, _ y: Int) -> Float { h[min(255, max(0, y)) * 256 + min(255, max(0, x))] }
}

// Alturas suavizadas de un pedazo del mapa, con borde para que un pedazo
// empalme con el de al lado. n puntos por lado, más uno de margen a cada lado.
public struct HeightGrid: Sendable {
    public let n: Int                       // celdas por lado
    public let side: Int                    // n + 3 (margen incluido)
    public private(set) var v: [Float]
    public let cell: Double                 // metros por celda

    // get(x, y): altura del píxel global de la grilla de alturas en ese zoom.
    public init(tile t: TileId, demZoom: Int, n: Int, get: (Int, Int) -> Float) {
        self.n = n; side = n + 3
        v = [Float](repeating: 0, count: side * side)
        let scale = 256 / Double(1 << (t.z - demZoom)), step = scale / Double(n)
        let ox = Double(t.x) * scale, oy = Double(t.y) * scale
        let lat = (t.box.north + t.box.south) / 2
        cell = 40_075_017 * cos(lat * .pi / 180) / pow(2, Double(t.z)) / Double(n)
        // Interpolación B-spline cúbica: curvas suaves, sin escalones.
        func w(_ f: Double) -> (Float, Float, Float, Float) {
            let g = 1 - f
            return (Float(g * g * g / 6), Float((3 * f * f * f - 6 * f * f + 4) / 6), Float((3 * g * g * g - 6 * g * g + 4) / 6), Float(f * f * f / 6))
        }
        // Primero se copian las alturas que hacen falta, después se mezcla.
        let x0 = Int((ox - step - 0.5).rounded(.down)) - 1, y0 = Int((oy - step - 0.5).rounded(.down)) - 1
        let m = Int((scale + 2 * step).rounded(.up)) + 5
        var src = [Float](repeating: 0, count: m * m)
        for j in 0..<m { for i in 0..<m { src[j * m + i] = get(x0 + i, y0 + j) } }
        for j in 0..<side {
            let fy = oy + Double(j - 1) * step - 0.5, iy = Int(fy.rounded(.down)), wy = w(fy - Double(iy))
            for i in 0..<side {
                let fx = ox + Double(i - 1) * step - 0.5, ix = Int(fx.rounded(.down)), wx = w(fx - Double(ix))
                let a = ix - 1 - x0, b = iy - 1 - y0
                func row(_ k: Int) -> Float { let o = (b + k) * m + a; return src[o] * wx.0 + src[o + 1] * wx.1 + src[o + 2] * wx.2 + src[o + 3] * wx.3 }
                v[j * side + i] = row(0) * wy.0 + row(1) * wy.1 + row(2) * wy.2 + row(3) * wy.3
            }
        }
    }
    public func at(_ i: Int, _ j: Int) -> Float { v[(j + 1) * side + i + 1] }     // 0...n

    // Sombra del relieve, luz desde el noroeste: -1 (sombra) ... 1 (luz). (n+1)² valores.
    public func shade(exaggeration k: Double = 1.6) -> [Float] {
        let lx = -0.5, ly = -0.5, lz = 0.7071
        var out = [Float](repeating: 0, count: (n + 1) * (n + 1))
        for j in 0...n { for i in 0...n {
            let dx = Double(at(i + 1, j) - at(i - 1, j)) / (2 * cell) * k, dy = Double(at(i, j + 1) - at(i, j - 1)) / (2 * cell) * k
            let len = (dx * dx + dy * dy + 1).squareRoot()
            out[j * (n + 1) + i] = Float(max(-1, min(1, ((-dx * lx - dy * ly + lz) / len - lz) * 1.6)))
        } }
        return out
    }

    public struct Contour: Sendable { public var ele: Int; public var index: Bool; public var lines: [(SIMD2<Float>, SIMD2<Float>)]
        // Los pedacitos unidos de punta a punta, para dibujar curvas seguidas.
        public func joined() -> [[SIMD2<Float>]] {
            func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x * 256).rounded()), Int32((p.y * 256).rounded())) }
            var ends: [SIMD2<Int32>: [Int]] = [:]
            for (i, l) in lines.enumerated() { ends[key(l.0), default: []].append(i); ends[key(l.1), default: []].append(i) }
            var used = [Bool](repeating: false, count: lines.count), out: [[SIMD2<Float>]] = []
            func walk(_ start: SIMD2<Float>) -> [SIMD2<Float>] {
                var path: [SIMD2<Float>] = [], at = key(start)
                while let i = ends[at]?.first(where: { !used[$0] }) {
                    used[i] = true
                    let next = key(lines[i].0) == at ? lines[i].1 : lines[i].0
                    path.append(next); at = key(next)
                }
                return path
            }
            for i in lines.indices where !used[i] {
                used[i] = true
                out.append(walk(lines[i].0).reversed() + [lines[i].0, lines[i].1] + walk(lines[i].1))
            }
            return out
        }
    }
    // Curvas cada `step` metros (cada 5ª es maestra), en celdas: 0...n.
    public func contours(step: Int) -> [Contour] {
        var lo = Float.infinity, hi = -Float.infinity
        for j in 0...n { for i in 0...n { let e = at(i, j); lo = min(lo, e); hi = max(hi, e) } }
        guard lo.isFinite, hi > lo, step > 0 else { return [] }
        let first = Int((lo / Float(step)).rounded(.down)) + 1, last = Int((hi / Float(step)).rounded(.down))
        guard first <= last, last - first < 400 else { return [] }
        var out = (first...last).map { Contour(ele: $0 * step, index: $0 % 5 == 0, lines: []) }
        for j in 0..<n { for i in 0..<n {
            let a = at(i, j), b = at(i + 1, j), c = at(i + 1, j + 1), d = at(i, j + 1)
            let mn = min(a, b, c, d), mx = max(a, b, c, d)
            var l = max(first, Int((mn / Float(step)).rounded(.down)) + 1)
            while l <= last, Float(l * step) <= mx {
                let e = Float(l * step), x = Float(i), y = Float(j)
                func t(_ p: Float, _ q: Float) -> Float { (e - p) / (q - p) }
                var pts: [SIMD2<Float>] = []
                if (a < e) != (b < e) { pts.append(SIMD2(x + t(a, b), y)) }
                if (b < e) != (c < e) { pts.append(SIMD2(x + 1, y + t(b, c))) }
                if (d < e) != (c < e) { pts.append(SIMD2(x + t(d, c), y + 1)) }
                if (a < e) != (d < e) { pts.append(SIMD2(x, y + t(a, d))) }
                if pts.count == 2 { out[l - first].lines.append((pts[0], pts[1])) }
                else if pts.count == 4 {
                    // Punto de silla: decide el valor del centro.
                    let high = (a + b + c + d) / 4 >= e
                    if high == (a >= e) { out[l - first].lines += [(pts[0], pts[1]), (pts[2], pts[3])] }
                    else { out[l - first].lines += [(pts[0], pts[3]), (pts[1], pts[2])] }
                }
                l += 1
            }
        } }
        return out.filter { !$0.lines.isEmpty }
    }
    // Cada cuántos metros va una curva según el zoom del mapa. nil: de muy lejos no se dibujan.
    public static func step(zoom: Int) -> Int? {
        switch zoom { case ..<12: return nil; case 12: return 100; case 13: return 50; case 14: return 20; default: return 10 }
    }
}

public enum Terrain {
    // Diferencia típica entre el terreno del mapa y la ruta: corre toda la línea,
    // la forma de la subida no cambia. nil si no alcanza para decidir.
    public static func offset(route: [[GeoPoint]], height: (Double, Double) -> Double?) -> Double? {
        let flat = route.flatMap { $0 }.filter { $0.ele != nil }
        guard flat.count >= 3 else { return nil }
        let diffs = stride(from: 0, to: flat.count, by: max(1, flat.count / 40)).compactMap { i -> Double? in
            guard let h = height(flat[i].lat, flat[i].lon), h > -500, h < 9000 else { return nil }
            return h - flat[i].ele!
        }
        guard diffs.count >= 3 else { return nil }
        let m = diffs.sorted()[diffs.count / 2]
        return abs(m) < 500 ? m : nil
    }
}
