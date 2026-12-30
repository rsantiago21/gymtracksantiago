// Satélite de fondo para la imagen y el video plano.
import GymTrackCore
import MapKit
import UIKit

struct SatImage: @unchecked Sendable {
    enum Source { case apple, eox }
    let image: CGImage
    let source: Source
    // El mapa de Apple ya trae su marca en la imagen.
    // Completo, para la descripción de quien no lo quiere dentro del video.
    static let caption = "Satélite: Sentinel-2 cloudless 2025 by EOX IT Services GmbH (contains modified Copernicus Sentinel data 2025), CC BY-NC-SA 4.0, https://cloudless.eox.at"
    var credit: String? { source == .eox ? "Sentinel-2 cloudless 2025 by EOX" : nil }

    // Foto del satélite de Apple con el mismo encuadre que el dibujo.
    @MainActor
    static func apple(_ v: ShareView) async -> SatImage? {
        let W = ShareScene.width, H = ShareScene.height, w = v.world(W, H), n = MKMapSize.world.width
        let o = MKMapSnapshotter.Options()
        o.mapRect = MKMapRect(x: w.left * n, y: w.top * n, width: w.width * n, height: w.height * n)
        o.size = CGSize(width: W / 2, height: H / 2)
        o.traitCollection = UITraitCollection(displayScale: 2)
        o.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        o.showsBuildings = false
        let job = MKMapSnapshotter(options: o)
        let limit = Task { try? await Task.sleep(nanoseconds: 15_000_000_000); if !Task.isCancelled { job.cancel() } }
        defer { limit.cancel() }
        guard let snap = try? await job.start(), let c = Lienzo.make(W, H, opaque: true), let img = snap.image.cgImage else { return nil }
        // A veces el mapa ajusta un poco el encuadre: se corrige con dos puntos.
        func coord(_ x: Double, _ y: Double) -> CLLocationCoordinate2D { MKMapPoint(x: x * n, y: y * n).coordinate }
        let x0 = w.left + w.width * 0.2, x1 = w.left + w.width * 0.8, y0 = w.top + w.height * 0.2, y1 = w.top + w.height * 0.8
        let a = snap.point(for: coord(x0, y0)), b = snap.point(for: coord(x1, y1)), p = v.point(x0, y0), q = v.point(x1, y1)
        let kx = (q.x - p.x) / (b.x - a.x), ky = (q.y - p.y) / (b.y - a.y)
        guard kx.isFinite, ky.isFinite, abs(kx - 2) < 0.6, abs(ky - 2) < 0.6 else { return nil }
        c.interpolationQuality = .high
        Lienzo.image(c, img, CGRect(x: p.x - a.x * kx, y: p.y - a.y * ky, width: W / 2 * kx, height: H / 2 * ky))
        return c.makeImage().map { SatImage(image: $0, source: .apple) }
    }

    // Los mismos pedazos que el mapa de Rutas (bajados o de internet). Si falta
    // alguno no se usa ninguno: mejor un fondo liso que uno con huecos.
    static func eox(_ v: ShareView, scale: Double = 1.5) async -> SatImage? {
        let W = ShareScene.width, H = ShareScene.height, w = v.world(W, H), k = v.k * scale
        func range(_ z: Int) -> (x: ClosedRange<Int>, y: ClosedRange<Int>, count: Int) {
            let n = Double(1 << z)
            let x = Int(floor(w.left * n))...Int(floor((w.left + w.width) * n))
            let top = max(0, Int(floor(w.top * n))), y = top...max(top, min((1 << z) - 1, Int(floor((w.top + w.height) * n))))
            return (x, y, x.count * y.count)
        }
        var z = max(0, min(14, Int(ceil(log2(k / 256) - 0.35))))
        while z > 0 && range(z).count > 60 { z -= 1 }
        let r = range(z), n = 1 << z, zoom = z, local = RutaFuentes.satTile
        var list: [(x: Int, y: Int)] = []
        for y in r.y { for x in r.x { list.append((x, y)) } }
        let session = Self.session
        let tiles: [(Int, Int, CGImage)]? = await withTaskGroup(of: (Int, Int, CGImage)?.self) { group in
            var next = 0, out: [(Int, Int, CGImage)] = []
            func add() {
                guard next < list.count else { return }
                let t = list[next]; next += 1
                group.addTask {
                    guard let img = await tile(zoom, ((t.x % n) + n) % n, t.y, local, session) else { return nil }
                    return (t.x, t.y, img)
                }
            }
            for _ in 0..<6 { add() }
            while let got = await group.next() {
                guard let g = got else { group.cancelAll(); return nil }
                out.append(g); add()
            }
            return out
        }
        guard let tiles, tiles.count == list.count, !Task.isCancelled, let c = Lienzo.make(W * scale, H * scale, opaque: true) else { return nil }
        c.interpolationQuality = .high
        for (x, y, img) in tiles {
            func px(_ t: Int) -> Double { ((Double(t) / Double(n) - w.left) * k).rounded() }
            func py(_ t: Int) -> Double { ((Double(t) / Double(n) - w.top) * k).rounded() }
            Lienzo.image(c, img, CGRect(x: px(x), y: py(y), width: px(x + 1) - px(x), height: py(y + 1) - py(y)))
        }
        return c.makeImage().map { SatImage(image: $0, source: .eox) }
    }
    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 12; c.timeoutIntervalForResource = 20
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 80 << 20)
        return URLSession(configuration: c)
    }()
    private static func tile(_ z: Int, _ x: Int, _ y: Int, _ local: (@Sendable (Int, Int, Int) -> Data?)?, _ session: URLSession) async -> CGImage? {
        if let d = local?(z, x, y), let i = UIImage(data: d)?.cgImage { return i }
        guard let url = URL(string: "https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2025_3857/default/GoogleMapsCompatible/\(z)/\(y)/\(x).jpg") else { return nil }
        for _ in 0..<2 {                                    // un segundo intento
            if Task.isCancelled { return nil }
            if let (d, r) = try? await session.data(from: url), (r as? HTTPURLResponse)?.statusCode == 200, let i = UIImage(data: d)?.cgImage { return i }
        }
        return nil
    }
}
