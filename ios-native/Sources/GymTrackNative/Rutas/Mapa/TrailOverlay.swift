// El mapa de senderos: calles, caminos, ríos y nombres de OpenStreetMap, con
// relieve y curvas de nivel. Se dibuja en el teléfono, así que funciona igual
// con lo bajado para usar sin señal.
import GymTrackCore
import MapKit
import simd
import UIKit

final class TrailOverlay: MKTileOverlay {
    init() {
        super.init(urlTemplate: nil)
        canReplaceMapContent = true
        minimumZ = 0; maximumZ = 19
        tileSize = CGSize(width: 256, height: 256)
    }
    override func loadTile(at p: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let t = TileId(p.z, p.x, p.y), scale = max(2, p.contentScaleFactor), done = Reply(result)
        Task.detached(priority: .userInitiated) { done.send(await TrailMap.tile(t, side: 256, scale: Double(scale))) }
    }
}

// Satélite bajado para usar sin señal. De más cerca que lo bajado, se agranda.
final class SatOverlay: MKTileOverlay {
    init() {
        super.init(urlTemplate: nil)
        canReplaceMapContent = true
        minimumZ = 0; maximumZ = 19
        tileSize = CGSize(width: 256, height: 256)
    }
    override func loadTile(at p: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let t = TileId(p.z, p.x, p.y), done = Reply(result)
        Task.detached(priority: .userInitiated) { done.send(autoreleasepool { Self.tile(t) }) }
    }
    private static let empty: Data? = {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8), format: f).pngData { c in
            UIColor(hexRGB: "#1a2018").setFill(); c.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
    }()
    private static func tile(_ t: TileId) -> Data? {
        var z = min(t.z, MapArea.satZoom)
        while z >= 0 {
            let p = t.parent(z)
            if let d = MapTiles.local(.sat, p) {
                if p == t { return d }
                guard let img = UIImage(data: d)?.cgImage else { return empty }
                let k = CGFloat(1 << (t.z - z)), side = CGFloat(img.width) / k
                let r = CGRect(x: CGFloat(t.x - p.x << (t.z - z)) * side, y: CGFloat(t.y - p.y << (t.z - z)) * side, width: side, height: side)
                let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
                return UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: f).jpegData(withCompressionQuality: 0.85) { c in
                    c.cgContext.interpolationQuality = .high
                    // La imagen entera corrida y agrandada: los bordes empalman con el vecino.
                    UIImage(cgImage: img).draw(in: CGRect(x: -r.minX * 256 / side, y: -r.minY * 256 / side, width: 256 * k, height: 256 * k))
                }
            }
            z -= 1
        }
        return empty
    }
}

// MapKit pide y recibe los pedazos desde cualquier hilo.
private struct Reply: @unchecked Sendable {
    let f: (Data?, Error?) -> Void
    init(_ f: @escaping (Data?, Error?) -> Void) { self.f = f }
    func send(_ d: Data?) { f(d, d == nil ? URLError(.resourceUnavailable) : nil) }
}

enum TrailMap {
    private static let layers: Set<String> = ["landcover", "landuse", "park", "water", "waterway", "transportation", "building", "boundary",
                                              "transportation_name", "water_name", "mountain_peak", "place", "poi"]
    private static let vectors: NSCache<NSString, Box> = { let c = NSCache<NSString, Box>(); c.countLimit = 40; return c }()
    private final class Box: @unchecked Sendable { let v: VectorTile; init(_ v: VectorTile) { self.v = v } }

    private static func vector(_ t: TileId) async -> VectorTile? {
        let key = "\(t.z)/\(t.x)/\(t.y)" as NSString
        if let b = vectors.object(forKey: key) { return b.v }
        guard let d = await MapTiles.data(.vector, t), let v = VectorTile(d, only: layers) else { return nil }
        vectors.setObject(Box(v), forKey: key)
        return v
    }
    // El pedazo de ese lugar o, si no está, uno de más lejos agrandado.
    private static func nearest(_ t: TileId) async -> (TileId, VectorTile)? {
        var z = min(t.z, MapArea.vectorZoom)
        let last = max(0, z - 4)
        while z >= last { let p = t.parent(z); if let v = await vector(p) { return (p, v) }; z -= 1 }
        return nil
    }
    private static func heights(_ t: TileId) async -> HeightGrid? {
        guard t.z >= 7 else { return nil }
        let dz = min(t.z, MapArea.demZoom), s = 256 / Double(1 << (t.z - dz))
        let n = 1 << dz
        func range(_ i: Int) -> ClosedRange<Int> { Int(((Double(i) * s - 5) / 256).rounded(.down))...Int(((Double(i + 1) * s + 5) / 256).rounded(.down)) }
        var got: [TileId: HeightTile] = [:]
        for x in range(t.x) { for y in range(t.y) where y >= 0 && y < n {
            guard let h = await MapTiles.height(TileId(dz, (x + n) % n, y)) else { continue }
            got[TileId(dz, x, y)] = h
        } }
        let own = t.parent(dz)
        guard let main = got[own] else { return nil }
        return HeightGrid(tile: t, demZoom: dz, n: t.z <= 12 ? 128 : 64) { x, y in
            let id = TileId(dz, Int((Double(x) / 256).rounded(.down)), Int((Double(y) / 256).rounded(.down)))
            if let h = got[id] { return h.at(x - id.x * 256, y - id.y * 256) }
            return main.at(x - own.x * 256, y - own.y * 256)               // falta el vecino: se repite el borde
        }
    }

    static func tile(_ t: TileId, side: Double, scale: Double) async -> Data? {
        async let v = nearest(t)
        async let h = heights(t)
        let (vec, grid) = await (v, h)
        if vec == nil && grid == nil { return nil }
        let f = UIGraphicsImageRendererFormat(); f.scale = scale; f.opaque = true; f.preferredRange = .standard
        return autoreleasepool {
            UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: f).pngData { r in
                Painter(c: r.cgContext, t: t, side: side, parent: vec?.0 ?? t, v: vec?.1, grid: grid).draw()
            }
        }
    }

    // ---------- Dibujo ----------
    private struct Painter {
        let c: CGContext, t: TileId, side: Double, parent: TileId, v: VectorTile?, grid: HeightGrid?
        var z: Double { Double(t.z) }

        private func color(_ h: String, _ a: Double = 1) -> CGColor { UIColor(hexRGB: h, alpha: a).cgColor }
        private func point(_ p: SIMD2<Float>, _ extent: Float) -> CGPoint {
            let k = Double(1 << (t.z - parent.z))
            return CGPoint(x: (Double(p.x / extent) * k - Double(t.x - parent.x * Int(k))) * side, y: (Double(p.y / extent) * k - Double(t.y - parent.y * Int(k))) * side)
        }
        private func path(_ f: VectorTile.Feature, _ extent: Float) -> CGPath {
            let p = CGMutablePath()
            for part in f.parts where part.count > 1 { p.addLines(between: part.map { point($0, extent) }) }
            return p
        }
        private func each(_ layer: String, _ f: (VectorTile.Feature, Float) -> Void) {
            guard let l = v?.layers[layer] else { return }
            for x in l.features { f(x, l.extent) }
        }
        private func fill(_ f: VectorTile.Feature, _ e: Float, _ h: String, _ a: Double = 1) {
            guard f.kind == .polygon else { return }
            c.addPath(path(f, e)); c.setFillColor(color(h, a)); c.fillPath(using: .evenOdd)
        }

        func draw() {
            c.setFillColor(color("#f4f0e8")); c.fill(CGRect(x: 0, y: 0, width: side, height: side))
            c.setLineJoin(.round); c.setLineCap(.round)
            each("landcover") { f, e in
                switch f["class"] {
                case "wood": fill(f, e, "#b9d3a4")
                case "grass": fill(f, e, "#d5e3bb")
                case "wetland": fill(f, e, "#c2dacb")
                case "sand": fill(f, e, "#f0e4bd")
                case "ice": fill(f, e, "#eef6fa")
                case "rock": fill(f, e, "#dcd6cc")
                case "farmland": fill(f, e, "#ece8cf")
                default: break
                }
            }
            each("landuse") { f, e in
                switch f["class"] {
                case "residential", "suburb", "neighbourhood": fill(f, e, "#e6dfd6", 0.8)
                case "industrial", "commercial", "retail": fill(f, e, "#e3dce2", 0.8)
                case "cemetery", "pitch", "stadium": fill(f, e, "#cfe0c0", 0.9)
                case "school", "university", "hospital": fill(f, e, "#efe6cf", 0.8)
                default: break
                }
            }
            relief()
            each("water") { f, e in fill(f, e, "#9cc9e6") }
            each("waterway") { f, e in
                guard f.kind == .line else { return }
                let big = f["class"] == "river"
                stroke(f, e, "#6faed4", (big ? 1.8 : 0.9) * grow(1.3), f["intermittent"] == "1" || f.number("intermittent") == 1 ? [4, 3] : [])
            }
            let labels = contours()
            each("park") { f, e in
                guard f.kind == .polygon, z >= 9 else { return }
                c.addPath(path(f, e)); c.setStrokeColor(color("#4f8a45", 0.55)); c.setLineWidth(1.4); c.setLineDash(phase: 0, lengths: [6, 3]); c.strokePath()
            }
            c.setLineDash(phase: 0, lengths: [])
            if t.z >= 14 { each("building") { f, e in fill(f, e, "#d3c7ba") } }
            roads()
            each("boundary") { f, e in
                guard f.kind == .line, let l = f.number("admin_level"), l <= 4, f.number("maritime") != 1 else { return }
                stroke(f, e, "#8d7aa3", l <= 2 ? 1.6 : 0.8, [5, 3, 1, 3])
            }
            var used: [CGRect] = []
            names(&used)
            for l in labels { text(l.text, at: l.at, size: 8.5, color: "#7a4b1c", angle: l.angle, used: &used, inside: true) }
        }
        private func grow(_ k: Double) -> Double { max(0.4, min(3.2, pow(k, z - 14))) }
        private func stroke(_ f: VectorTile.Feature, _ e: Float, _ h: String, _ w: Double, _ dash: [CGFloat] = [], cap: CGLineCap = .round) {
            c.addPath(path(f, e)); c.setStrokeColor(color(h)); c.setLineWidth(w); c.setLineCap(cap); c.setLineDash(phase: 0, lengths: dash); c.strokePath()
        }

        // Sombra del relieve: oscuro en las laderas de espaldas a la luz.
        private func relief() {
            guard let g = grid else { return }
            let s = g.shade(), n = g.n + 1
            var px = [UInt8](repeating: 0, count: n * n * 4)
            for i in 0..<(n * n) {
                let v = s[i], a: Float, col: (Float, Float, Float)
                if v < 0 { a = min(0.62, -v * 0.75); col = (62, 50, 40) } else { a = min(0.35, v * 0.45); col = (255, 255, 250) }
                px[i * 4] = UInt8(col.0 * a); px[i * 4 + 1] = UInt8(col.1 * a); px[i * 4 + 2] = UInt8(col.2 * a); px[i * 4 + 3] = UInt8(255 * a)
            }
            let img = px.withUnsafeMutableBytes { b in
                CGContext(data: b.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
            }
            guard let img else { return }
            let h = side / Double(g.n)                 // cada valor va en su esquina: se corre media celda
            c.saveGState(); c.interpolationQuality = .high
            UIImage(cgImage: img).draw(in: CGRect(x: -h / 2, y: -h / 2, width: side + h, height: side + h))
            c.restoreGState()
        }

        private struct Tag { var text: String, at: CGPoint, angle: Double }
        private func contours() -> [Tag] {
            guard let g = grid, let step = HeightGrid.step(zoom: t.z) else { return [] }
            let k = side / Double(g.n)
            var tags: [Tag] = []
            for l in g.contours(step: step) {
                let lines = l.joined()
                let p = CGMutablePath()
                for q in lines { p.addLines(between: q.map { CGPoint(x: Double($0.x) * k, y: Double($0.y) * k) }) }
                c.addPath(p); c.setStrokeColor(color("#965f28", l.index ? 0.75 : 0.42)); c.setLineWidth(l.index ? 1.1 : 0.55)
                c.setLineDash(phase: 0, lengths: []); c.strokePath()
                guard l.index, let q = lines.max(by: { $0.count < $1.count }), q.count > 24 else { continue }
                let m = q.count / 2, a = q[m - 5], b = q[m + 5], w = Double(simd_distance(a, b)) * k
                guard w > 12 else { continue }
                let ang = Self.upright(Double(b.x - a.x), Double(b.y - a.y))
                tags.append(Tag(text: "\(l.ele) m", at: CGPoint(x: Double(q[m].x) * k, y: Double(q[m].y) * k), angle: ang))
            }
            return tags
        }

        private func roads() {
            guard let l = v?.layers["transportation"] else { return }
            struct Look { var w: Double, fill: String, edge: String }
            func look(_ k: String) -> Look? {
                switch k {
                case "motorway", "trunk": return Look(w: 5, fill: "#f2a65f", edge: "#b8722f")
                case "primary": return Look(w: 4.4, fill: "#f9cb7d", edge: "#bd8f45")
                case "secondary": return Look(w: 3.8, fill: "#fce7a4", edge: "#bfa462")
                case "tertiary": return Look(w: 3.2, fill: "#ffffff", edge: "#ab9f8d")
                case "minor", "busway", "raceway": return Look(w: 2.4, fill: "#ffffff", edge: "#b5aa99")
                case "service": return Look(w: 1.5, fill: "#ffffff", edge: "#bfb5a5")
                default: return nil
                }
            }
            let order = ["service", "minor", "busway", "raceway", "tertiary", "secondary", "primary", "trunk", "motorway"]
            let lines = l.features.filter { $0.kind == .line }
            let by = Dictionary(grouping: lines) { $0["class"] }
            let g = grow(1.42)
            if t.z >= 12 {
                for k in order { if let s = look(k) { for f in by[k] ?? [] { stroke(f, l.extent, s.edge, s.w * g + 1.3) } } }
            }
            for k in order { if let s = look(k) { for f in by[k] ?? [] { stroke(f, l.extent, s.fill, max(0.7, s.w * g)) } } }
            for f in by["rail"] ?? [] { stroke(f, l.extent, "#8a8a8a", 1.1, [5, 2], cap: .butt) }
            // Caminos de tierra y senderos: lo que más importa acá, bien visibles.
            for f in by["track"] ?? [] {
                stroke(f, l.extent, "#fffaf0", 2.6 * max(0.7, min(1.6, g)))
                stroke(f, l.extent, "#8b5e2b", 1.5 * max(0.7, min(1.6, g)), [7, 3], cap: .butt)
            }
            for k in ["path", "pedestrian"] { for f in by[k] ?? [] {
                stroke(f, l.extent, "#fffaf0", 2.8 * max(0.7, min(1.5, g)))
                stroke(f, l.extent, "#c2331d", 1.6 * max(0.7, min(1.5, g)), [4, 2.5], cap: .butt)
            } }
            c.setLineDash(phase: 0, lengths: [])
        }

        // ---------- Nombres ----------
        private func name(_ f: VectorTile.Feature) -> String { let a = f["name:latin"]; return a.isEmpty ? f["name"] : a }
        private func names(_ used: inout [CGRect]) {
            struct Item { var text: String, at: CGPoint, size: Double, color: String, bold: Bool, order: Double, dot: String? }
            var list: [Item] = []
            each("place") { f, e in
                guard let p = f.parts.first?.first else { return }
                let rank = f.number("rank") ?? 20
                let s: (Double, String, Double)?
                switch f["class"] {
                case "country": s = t.z <= 7 ? (13, "#5a5148", 0) : nil
                case "state", "province": s = t.z <= 8 ? (11, "#7d7268", 50) : nil
                case "city": s = t.z <= 14 ? (14, "#2d2a26", 5) : nil
                case "town": s = t.z >= 8 && t.z <= 15 ? (12.5, "#35312c", 20) : nil
                case "village": s = t.z >= 10 ? (11.5, "#3f3a34", 30) : nil
                case "hamlet", "suburb", "neighbourhood", "quarter", "isolated_dwelling", "island": s = t.z >= 13 ? (10, "#5a5249", 40) : nil
                default: s = nil
                }
                if let s { list.append(Item(text: name(f), at: point(p, e), size: s.0, color: s.1, bold: s.0 > 12, order: s.2 + rank, dot: nil)) }
            }
            if t.z >= 11 {
                each("mountain_peak") { f, e in
                    guard let p = f.parts.first?.first else { return }
                    let n = name(f), h = f.number("ele").map { "\(Int($0.rounded())) m" } ?? ""
                    let label = [n, h].filter { !$0.isEmpty }.joined(separator: "\n")
                    if !label.isEmpty { list.append(Item(text: label, at: point(p, e), size: 10, color: "#5f3a17", bold: true, order: 25 + (f.number("rank") ?? 9), dot: "▲")) }
                }
            }
            each("water_name") { f, e in
                guard f.kind == .point, let p = f.parts.first?.first else { return }
                list.append(Item(text: name(f), at: point(p, e), size: 10.5, color: "#2f6d96", bold: false, order: 45, dot: nil))
            }
            if t.z >= 15 {
                let useful: Set<String> = ["campsite", "information", "park", "waterfall", "viewpoint", "attraction", "lodging", "drinking_water", "cave_entrance", "picnic_site", "shelter", "hospital", "school", "bridge", "natural"]
                each("poi") { f, e in
                    guard let p = f.parts.first?.first, useful.contains(f["class"]) || useful.contains(f["subclass"]) else { return }
                    list.append(Item(text: name(f), at: point(p, e), size: 9, color: "#4b5b3a", bold: false, order: 70 + (f.number("rank") ?? 20), dot: "•"))
                }
            }
            for i in list.sorted(by: { ($0.order, $0.text) < ($1.order, $1.text) }) where !i.text.isEmpty {
                var at = i.at
                if let d = i.dot { text(d, at: at, size: i.size, color: i.color, bold: true, used: &used, free: true); at.y += i.size * (i.text.contains("\n") ? 1.6 : 1.05) }
                text(i.text, at: at, size: i.size, color: i.color, bold: i.bold, used: &used)
            }
            along("waterway", "#2f6d96", 9, from: 13, &used)
            along("transportation_name", "#4a4238", 9, from: 14, &used)
        }
        // Nombres de ríos y calles, a lo largo de la línea, enteros dentro del pedazo.
        private func along(_ layer: String, _ col: String, _ size: Double, from: Int, _ used: inout [CGRect]) {
            guard t.z >= from, let l = v?.layers[layer] else { return }
            var done: Set<String> = []
            for f in l.features where f.kind == .line {
                var n = name(f)
                if n.isEmpty { n = f["ref"] }
                guard !n.isEmpty, !done.contains(n) else { continue }
                let need = Double(n.count) * size * 0.56 + 12
                for part in f.parts {
                    let inner = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: 8, dy: 8)
                    let p: [CGPoint] = part.map { point($0, l.extent) }.filter { inner.contains($0) }
                    guard p.count >= 2, let a = p.first, let b = p.last, Self.gap(a, b) > need else { continue }
                    // El tramo del medio donde entra el texto casi recto.
                    let k = p.count / 2, mid = p[k], half = need / 2
                    var q0 = a, q1 = b
                    if let i = (0...k).reversed().first(where: { Self.gap(p[$0], mid) > half }) { q0 = p[i] }
                    if let i = (k..<p.count).first(where: { Self.gap(p[$0], mid) > half }) { q1 = p[i] }
                    let ang = Self.upright(Double(q1.x - q0.x), Double(q1.y - q0.y))
                    if text(n, at: mid, size: size, color: col, angle: ang, used: &used, inside: true) { done.insert(n); break }
                }
            }
        }

        private static func gap(_ a: CGPoint, _ b: CGPoint) -> Double {
            let dx = Double(a.x - b.x), dy = Double(a.y - b.y)
            return (dx * dx + dy * dy).squareRoot()
        }
        // Ángulo de una línea para que el texto nunca quede de cabeza.
        private static func upright(_ dx: Double, _ dy: Double) -> Double {
            let a: Double = Foundation.atan2(dy, dx)
            if a > Double.pi / 2 { return a - Double.pi }
            if a < -Double.pi / 2 { return a + Double.pi }
            return a
        }

        // Texto con borde claro. inside: solo si entra completo en el pedazo.
        @discardableResult
        private func text(_ s: String, at p: CGPoint, size: Double, color h: String, bold: Bool = false, angle: Double = 0,
                          used: inout [CGRect], inside: Bool = false, free: Bool = false) -> Bool {
            let para = NSMutableParagraphStyle(); para.alignment = .center; para.lineBreakMode = .byWordWrapping
            var at: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .medium), .paragraphStyle: para]
            let box = (s as NSString).boundingRect(with: CGSize(width: angle == 0 ? 96 : 400, height: 100), options: [.usesLineFragmentOrigin], attributes: at, context: nil).size
            let w = Double(box.width).rounded(.up), hh = Double(box.height).rounded(.up)
            let cs: Double = abs(Foundation.cos(angle)), sn: Double = abs(Foundation.sin(angle))
            let rw: Double = w * cs + hh * sn, rh: Double = w * sn + hh * cs
            let r = CGRect(x: Double(p.x) - rw / 2, y: Double(p.y) - rh / 2, width: rw, height: rh).insetBy(dx: -3, dy: -2)
            if inside, !CGRect(x: 0, y: 0, width: side, height: side).contains(r) { return false }
            if !free { if used.contains(where: { $0.intersects(r) }) { return false }; used.append(r) }
            guard r.intersects(CGRect(x: 0, y: 0, width: side, height: side)) else { return true }
            c.saveGState(); c.translateBy(x: p.x, y: p.y); c.rotate(by: angle)
            let into = CGRect(x: -w / 2, y: -hh / 2, width: w, height: hh)
            at[.strokeColor] = UIColor(white: 1, alpha: 0.9); at[.strokeWidth] = 26
            (s as NSString).draw(with: into, options: [.usesLineFragmentOrigin], attributes: at, context: nil)
            at[.strokeColor] = nil; at[.strokeWidth] = nil; at[.foregroundColor] = UIColor(hexRGB: h)
            (s as NSString).draw(with: into, options: [.usesLineFragmentOrigin], attributes: at, context: nil)
            c.restoreGState()
            return true
        }
    }
}
