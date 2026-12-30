// Corrige la altura de una ruta con datos de elevación del mapa.
//
// El barómetro mide muy bien cuánto subís y bajás, pero no la altura exacta
// sobre el mar (depende del clima). Al terminar, se compara la ruta con el
// modelo de terreno gratuito "AWS Terrain Tiles" (formato terrarium) y se
// corre toda la línea la diferencia típica. La forma de la subida no cambia.
//
// Usa primero los pedazos de elevación bajados para usar sin señal
// (OfflineMaps) y, si no están, los pide a internet con un tiempo límite.
import Foundation
import UIKit

enum Elevation {
    static let demURL = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
    static let zoom = 12          // ~30 m por pixel en Costa Rica: suficiente para el ajuste

    // segments: [[ [lat, lon, ele|NSNull, t] ]]
    static func correct(segments: [[[Any]]], timeout: Double,
                        done: @escaping ([[[Any]]]?, Double?) -> Void) {
        var samples: [(lat: Double, lon: Double, ele: Double)] = []
        let flat = segments.flatMap { $0 }
        let step = max(1, flat.count / 40)
        for (i, p) in flat.enumerated() where i % step == 0 {
            guard p.count >= 3,
                  let lat = (p[0] as? NSNumber)?.doubleValue,
                  let lon = (p[1] as? NSNumber)?.doubleValue,
                  let ele = (p[2] as? NSNumber)?.doubleValue else { continue }
            samples.append((lat: lat, lon: lon, ele: ele))
        }
        guard samples.count >= 3 else { done(nil, nil); return }

        var finished = false
        let finish: ([[[Any]]]?, Double?) -> Void = { s, o in
            DispatchQueue.main.async {
                if finished { return }
                finished = true
                done(s, o)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { finish(nil, nil) }

        DispatchQueue.global(qos: .userInitiated).async {
            var cache: [String: [UInt8]] = [:]
            var diffs: [Double] = []
            for s in samples {
                let (tx, ty, px, py) = Tile.pixel(lat: s.lat, lon: s.lon, zoom: zoom)
                let key = "\(tx)/\(ty)"
                if cache[key] == nil {
                    guard let data = tileData(x: tx, y: ty, timeout: timeout),
                          let rgba = decode(data) else { continue }
                    cache[key] = rgba
                }
                guard let rgba = cache[key] else { continue }
                let i = (py * 256 + px) * 4
                let dem = Double(rgba[i]) * 256 + Double(rgba[i + 1]) + Double(rgba[i + 2]) / 256 - 32768
                if dem > -500 && dem < 9000 { diffs.append(dem - s.ele) }
            }
            guard diffs.count >= 3 else { finish(nil, nil); return }
            let offset = diffs.sorted()[diffs.count / 2]
            guard abs(offset) < 500 else { finish(nil, nil); return }
            let corrected: [[[Any]]] = segments.map { seg in
                seg.map { p in
                    guard p.count >= 3, let e = (p[2] as? NSNumber)?.doubleValue else { return p }
                    var q = p
                    q[2] = ((e + offset) * 10).rounded() / 10
                    return q
                }
            }
            finish(corrected, (offset * 10).rounded() / 10)
        }
    }

    // Altura del terreno en un punto (para usar desde la web, por ejemplo
    // al importar una ruta sin alturas).
    static func elevationAt(lat: Double, lon: Double, timeout: Double = 6) -> Double? {
        let (tx, ty, px, py) = Tile.pixel(lat: lat, lon: lon, zoom: zoom)
        guard let data = tileData(x: tx, y: ty, timeout: timeout), let rgba = decode(data) else { return nil }
        let i = (py * 256 + px) * 4
        return Double(rgba[i]) * 256 + Double(rgba[i + 1]) + Double(rgba[i + 2]) / 256 - 32768
    }

    private static func tileData(x: Int, y: Int, timeout: Double) -> Data? {
        if let local = OfflineMaps.shared.localTile(kind: .dem, z: zoom, x: x, y: y) { return local }
        let urlString = demURL.replacingOccurrences(of: "{z}", with: "\(zoom)")
            .replacingOccurrences(of: "{x}", with: "\(x)")
            .replacingOccurrences(of: "{y}", with: "\(y)")
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue(OfflineMaps.userAgent, forHTTPHeaderField: "User-Agent")
        let sem = DispatchSemaphore(value: 0)
        var out: Data?
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            if let http = resp as? HTTPURLResponse, http.statusCode == 200 { out = data }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + timeout)
        return out
    }

    // PNG 256x256 → bytes RGBA
    private static func decode(_ data: Data) -> [UInt8]? {
        guard let image = UIImage(data: data)?.cgImage else { return nil }
        let w = 256, h = 256
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = bytes.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(
                data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? bytes : nil
    }
}

// Cuentas de pedazos de mapa (tiles) en la grilla web estándar (z/x/y).
enum Tile {
    static func xy(lat: Double, lon: Double, zoom: Int) -> (Double, Double) {
        let n = pow(2.0, Double(zoom))
        let clampedLat = max(-85.0511, min(85.0511, lat))
        let x = (lon + 180) / 360 * n
        let rad = clampedLat * Double.pi / 180
        let y = (1 - log(tan(rad) + 1 / cos(rad)) / Double.pi) / 2 * n
        return (x, y)
    }

    // Pedazo y pixel (0..255) donde cae un punto.
    static func pixel(lat: Double, lon: Double, zoom: Int) -> (Int, Int, Int, Int) {
        let (x, y) = xy(lat: lat, lon: lon, zoom: zoom)
        let n = Int(pow(2.0, Double(zoom)))
        let tx = min(n - 1, max(0, Int(x.rounded(.down))))
        let ty = min(n - 1, max(0, Int(y.rounded(.down))))
        let px = min(255, max(0, Int((x - Double(tx)) * 256)))
        let py = min(255, max(0, Int((y - Double(ty)) * 256)))
        return (tx, ty, px, py)
    }

    // Todos los pedazos de una caja [oeste, sur, este, norte] entre dos zooms.
    static func list(west: Double, south: Double, east: Double, north: Double,
                     minZoom: Int, maxZoom: Int) -> [(z: Int, x: Int, y: Int)] {
        var out: [(z: Int, x: Int, y: Int)] = []
        guard minZoom <= maxZoom else { return [] }
        for z in minZoom...maxZoom {
            let n = Int(pow(2.0, Double(z)))
            let (x0, y0) = xy(lat: north, lon: west, zoom: z)
            let (x1, y1) = xy(lat: south, lon: east, zoom: z)
            let minX = max(0, Int(x0.rounded(.down))), maxX = min(n - 1, Int(x1.rounded(.down)))
            let minY = max(0, Int(y0.rounded(.down))), maxY = min(n - 1, Int(y1.rounded(.down)))
            guard minX <= maxX, minY <= maxY else { continue }
            for x in minX...maxX { for y in minY...maxY { out.append((z: z, x: x, y: y)) } }
        }
        return out
    }
}
