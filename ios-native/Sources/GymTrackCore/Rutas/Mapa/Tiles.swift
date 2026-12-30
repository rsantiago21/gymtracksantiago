// Cuentas de pedazos de mapa (z/x/y, grilla web estándar) y zonas para bajar.
import Foundation

public struct TileId: Hashable, Codable, Sendable {
    public var z: Int, x: Int, y: Int
    public init(_ z: Int, _ x: Int, _ y: Int) { self.z = z; self.x = x; self.y = y }
    public func parent(_ zoom: Int) -> TileId { zoom >= z ? self : TileId(zoom, x >> (z - zoom), y >> (z - zoom)) }
    public var box: GeoBox {
        let n = pow(2.0, Double(z))
        func lat(_ y: Double) -> Double { atan(sinh(.pi * (1 - 2 * y / n))) * 180 / .pi }
        return GeoBox(west: Double(x) / n * 360 - 180, south: lat(Double(y + 1)), east: Double(x + 1) / n * 360 - 180, north: lat(Double(y)))
    }
}

public enum Tiles {
    // Posición en la grilla, con decimales.
    public static func xy(lat: Double, lon: Double, zoom: Int) -> (x: Double, y: Double) {
        let n = pow(2.0, Double(zoom)), r = max(-85.0511, min(85.0511, lat)) * .pi / 180
        return ((lon + 180) / 360 * n, (1 - log(tan(r) + 1 / cos(r)) / .pi) / 2 * n)
    }
    public static func list(_ b: GeoBox, zooms: ClosedRange<Int>) -> [TileId] {
        zooms.flatMap { z -> [TileId] in
            let r = range(b, z)
            guard r.x.lowerBound <= r.x.upperBound, r.y.lowerBound <= r.y.upperBound else { return [] }
            return r.x.flatMap { x in r.y.map { TileId(z, x, $0) } }
        }
    }
    public static func count(_ b: GeoBox, zooms: ClosedRange<Int>) -> Int {
        zooms.reduce(0) { let r = range(b, $1); return $0 + r.x.count * r.y.count }
    }
    private static func range(_ b: GeoBox, _ z: Int) -> (x: ClosedRange<Int>, y: ClosedRange<Int>) {
        let n = 1 << z
        let a = xy(lat: b.north, lon: b.west, zoom: z), c = xy(lat: b.south, lon: b.east, zoom: z)
        func clamp(_ v: Double) -> Int { max(0, min(n - 1, Int(v.rounded(.down)))) }
        return (clamp(a.x)...max(clamp(a.x), clamp(c.x)), clamp(a.y)...max(clamp(a.y), clamp(c.y)))
    }
    // Un pedazo sano empieza con la marca de su formato. Una página de error, no.
    public static func looksValid(_ d: Data, ext: String) -> Bool {
        let b = [UInt8](d.prefix(4))
        switch ext {
        case "png": return b == [0x89, 0x50, 0x4E, 0x47]
        case "jpg": return b.starts(with: [0xFF, 0xD8])
        default: return !b.isEmpty && b[0] != 0x3C && b[0] != 0x7B && b[0] != 0x1F
        }
    }
    public static func url(_ template: String, _ t: TileId) -> URL? {
        URL(string: template.replacingOccurrences(of: "{z}", with: "\(t.z)").replacingOccurrences(of: "{x}", with: "\(t.x)").replacingOccurrences(of: "{y}", with: "\(t.y)"))
    }
}

// Una zona bajada para usar sin señal.
public struct MapArea: Codable, Hashable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable { case downloading, ready, paused, partial, limit, error }
    public static let maxTiles = 3000, maxBytes = 50 * 1024 * 1024       // reglas de OpenFreeMap por descarga
    public static let vectorZoom = 14, demZoom = 12, satZoom = 14
    public var id: String, name: String, box: GeoBox
    public var satellite: Bool
    public var status: Status = .downloading
    public var done = 0, total = 0, failed = 0, bytes = 0
    public var error: String?
    public var createdAt = Date().timeIntervalSince1970 * 1000
    public init(id: String = UUID().uuidString.lowercased(), name: String, box: GeoBox, satellite: Bool) {
        self.id = id; self.name = String(name.prefix(80)); self.box = box; self.satellite = satellite
        total = MapEstimate(box, satellite: satellite).tiles
    }
    public var vector: [TileId] { Tiles.list(box, zooms: 0...Self.vectorZoom) }
    public var dem: [TileId] { Tiles.list(box, zooms: 0...Self.demZoom) }
    public var sat: [TileId] { satellite ? Tiles.list(box, zooms: 0...Self.satZoom) : [] }
}

// Cuánto ocuparía una zona, sin bajar nada (promedios de una zona rural de Costa Rica).
public struct MapEstimate: Sendable {
    public let vector: Int, dem: Int, sat: Int
    public init(_ b: GeoBox, satellite: Bool) {
        vector = Tiles.count(b, zooms: 0...MapArea.vectorZoom); dem = Tiles.count(b, zooms: 0...MapArea.demZoom)
        sat = satellite ? Tiles.count(b, zooms: 0...MapArea.satZoom) : 0
    }
    public var tiles: Int { vector + dem + sat }
    private var mapBytes: Int { vector * 25_000 + dem * 90_000 }
    public var bytes: Int { mapBytes + sat * 35_000 }
    public var fits: Bool { vector <= MapArea.maxTiles && sat <= MapArea.maxTiles && mapBytes <= MapArea.maxBytes }
    public static func mb(_ b: Int) -> String { "\(Num.text(Double(b) / 1_048_576, max: b < 10_485_760 ? 1 : 0)) MB" }
    public var text: String {
        let s = "Unos \(Self.mb(bytes)) (\(tiles) pedazos\(sat > 0 ? ", \(sat) de satélite" : ""))."
        return fits ? s : s + " Es más de lo que cabe en una descarga (máximo \(MapArea.maxTiles) pedazos o 50 MB): achicá la zona o el margen."
    }
}
