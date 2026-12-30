// Pedazos de mapa: primero lo bajado para usar sin señal y, si no está,
// internet. Todos los servicios son gratis y sin cuenta:
//  - OpenFreeMap (datos de OpenStreetMap): calles, senderos, ríos y nombres.
//  - AWS Terrain Tiles: altura del terreno (relieve y curvas de nivel).
//  - EOxCloudless (Sentinel-2): satélite de 10 m, el único que se puede bajar.
import Foundation
import GymTrackCore
import UIKit

enum MapTiles {
    enum Kind: String, CaseIterable, Sendable {
        case vector, dem, sat
        var ext: String { switch self { case .vector: return "pbf"; case .dem: return "png"; case .sat: return "jpg" } }
        var maxZoom: Int { switch self { case .vector: return MapArea.vectorZoom; case .dem: return MapArea.demZoom; case .sat: return MapArea.satZoom } }
    }
    static let satCredit = "Satélite sin señal: EOxCloudless · EOX IT Services GmbH · Copernicus Sentinel 2025"
    static let mapCredit = "OpenFreeMap · © OpenMapTiles · Datos de OpenStreetMap"
    static let demTemplate = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
    static let satTemplate = "https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2025_3857/default/GoogleMapsCompatible/{z}/{y}/{x}.jpg"

    static let root: URL = {
        var d = Disk.folder("mapas")
        var v = URLResourceValues(); v.isExcludedFromBackup = true
        try? d.setResourceValues(v)
        return d
    }()
    static func file(_ k: Kind, _ t: TileId) -> URL { root.appendingPathComponent("\(k.rawValue)/\(t.z)/\(t.x)/\(t.y).\(k.ext)") }
    static func local(_ k: Kind, _ t: TileId) -> Data? {
        let f = file(k, t)
        guard let d = try? Data(contentsOf: f) else { return nil }
        if Tiles.looksValid(d, ext: k.ext) { return d }
        try? FileManager.default.removeItem(at: f)               // dañado: se vuelve a bajar
        return nil
    }

    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        c.httpMaximumConnectionsPerHost = 4
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 200 << 20, directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("mapas"))
        c.httpAdditionalHeaders = ["User-Agent": "GymTrack-Rutas/1.0 (app personal de iPhone)"]
        return URLSession(configuration: c)
    }()

    enum Fetched { case data(Data), none, failed }      // none: ahí no hay nada (mar)
    static func download(_ k: Kind, _ t: TileId) async -> Fetched {
        guard let template = await template(k), let url = Tiles.url(template, t) else { return .failed }
        guard let (d, r) = try? await session.data(from: url), let http = r as? HTTPURLResponse else { return .failed }
        if http.statusCode == 200 {
            if d.isEmpty { return .none }
            if Tiles.looksValid(d, ext: k.ext) { return .data(d) }
            session.configuration.urlCache?.removeCachedResponse(for: URLRequest(url: url))
            return .failed
        }
        return http.statusCode == 404 || http.statusCode == 204 ? .none : .failed
    }
    static func data(_ k: Kind, _ t: TileId) async -> Data? {
        if let d = local(k, t) { return d }
        if case .data(let d) = await download(k, t) { return d }
        return nil
    }

    // OpenFreeMap cambia la dirección con cada versión del mapa: se lee de su
    // índice y se guarda la última.
    static func template(_ k: Kind) async -> String? {
        switch k {
        case .dem: return demTemplate
        case .sat: return satTemplate
        case .vector: return await VectorAddress.shared.get()
        }
    }
    private actor VectorAddress {
        static let shared = VectorAddress()
        private static let key = "rutasMapaDireccion"
        private var fresh: String?, job: Task<String?, Never>?, lastTry = Date.distantPast
        func get() async -> String? {
            if let fresh { return fresh }
            let saved = Local.d.string(forKey: Self.key)
            if let job { return await job.value ?? saved }
            // Sin señal no se insiste en cada pedazo.
            guard Date().timeIntervalSince(lastTry) > 20 else { return saved }
            lastTry = Date()
            let t = Task { await Self.read() }
            job = t
            let got = await t.value
            job = nil
            if let got { fresh = got; Local.d.set(got, forKey: Self.key) }
            return got ?? saved
        }
        private static func read() async -> String? {
            var req = URLRequest(url: URL(string: "https://tiles.openfreemap.org/planet")!, cachePolicy: .reloadIgnoringLocalCacheData)
            req.timeoutInterval = 10
            guard let (d, r) = try? await session.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200,
                  let j = try? JSONDecoder().decode(JSON.self, from: d), let t = j["tiles"][0].string,
                  t.hasPrefix("https://tiles.openfreemap.org/") else { return nil }
            return t
        }
    }

    // ---------- Alturas ----------
    private static let heights: NSCache<NSString, HeightBox> = { let c = NSCache<NSString, HeightBox>(); c.countLimit = 24; return c }()
    private final class HeightBox: @unchecked Sendable { let t: HeightTile; init(_ t: HeightTile) { self.t = t } }
    static func height(_ t: TileId) async -> HeightTile? {
        let key = "\(t.z)/\(t.x)/\(t.y)" as NSString
        if let c = heights.object(forKey: key) { return c.t }
        guard let d = await data(.dem, t), let img = UIImage(data: d)?.cgImage, let h = decode(img) else { return nil }
        heights.setObject(HeightBox(h), forKey: key)
        return h
    }
    private static func decode(_ img: CGImage) -> HeightTile? {
        var px = [UInt8](repeating: 0, count: 256 * 256 * 4)
        // Con el mismo espacio de color de la imagen no se altera ningún valor.
        let space = img.colorSpace?.model == .rgb ? img.colorSpace! : CGColorSpaceCreateDeviceRGB()
        let ok = px.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 1024, space: space,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            c.interpolationQuality = .none
            c.draw(img, in: CGRect(x: 0, y: 0, width: 256, height: 256))
            return true
        }
        return ok ? HeightTile(rgba: px) : nil
    }

    // Al terminar una ruta: corre la altura para que coincida con el terreno.
    // Con poca señal se rinde a los 8 segundos y queda la del iPhone.
    static func fixHeights(_ segments: [[GeoPoint]]) async -> [[GeoPoint]] {
        let z = MapArea.demZoom
        let flat = segments.flatMap { $0 }.filter { $0.ele != nil }
        let step = max(1, flat.count / 40)
        let picks = stride(from: 0, to: flat.count, by: step).map { flat[$0] }
        let ids = Set(picks.map { p -> TileId in let q = Tiles.xy(lat: p.lat, lon: p.lon, zoom: z); return TileId(z, Int(q.x), Int(q.y)) })
        guard !ids.isEmpty, ids.count <= 60 else { return segments }
        let work = Task { () -> [TileId: HeightTile] in
            await withTaskGroup(of: (TileId, HeightTile?).self) { g in
                for id in ids { g.addTask { (id, await height(id)) } }
                var out: [TileId: HeightTile] = [:]
                for await (id, h) in g { out[id] = h }
                return out
            }
        }
        let limit = Task { try? await Task.sleep(nanoseconds: 8_000_000_000); work.cancel() }
        let got = await work.value
        limit.cancel()
        guard let d = Terrain.offset(route: segments, height: { lat, lon in
            let q = Tiles.xy(lat: lat, lon: lon, zoom: z), id = TileId(z, Int(q.x), Int(q.y))
            return got[id].map { Double($0.at(Int((q.x - Double(id.x)) * 256), Int((q.y - Double(id.y)) * 256))) }
        }) else { return segments }
        return RouteTrack.shifted(segments, by: d)
    }
}
