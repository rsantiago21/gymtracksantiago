// Una ruta guardada y sus puntos, igual que en la web.
import Foundation

public enum WaypointType: String, Codable, CaseIterable, Identifiable, Sendable {
    case arbol, agua, mirador, cruce, peligro, cascada, campamento, otro
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .arbol: return "Árbol"
        case .agua: return "Agua"
        case .mirador: return "Mirador"
        case .cruce: return "Cruce"
        case .peligro: return "Peligro"
        case .cascada: return "Cascada"
        case .campamento: return "Campamento"
        case .otro: return "Otro"
        }
    }
    public var hex: String {
        switch self {
        case .arbol: return "#4ade80"
        case .agua: return "#7cc4ff"
        case .mirador: return "#ffd166"
        case .cruce: return "#c084fc"
        case .peligro: return "#ff6464"
        case .cascada: return "#38bdf8"
        case .campamento: return "#ff9f4a"
        case .otro: return "#e5e7eb"
        }
    }
    public var symbol: String {
        switch self {
        case .arbol: return "tree.fill"
        case .agua: return "drop.fill"
        case .mirador: return "binoculars.fill"
        case .cruce: return "arrow.triangle.branch"
        case .peligro: return "exclamationmark.triangle.fill"
        case .cascada: return "water.waves"
        case .campamento: return "tent.fill"
        case .otro: return "mappin"
        }
    }
    public static func of(_ s: String?) -> WaypointType { s.flatMap(WaypointType.init(rawValue:)) ?? .otro }
    // Adivina el tipo por el nombre (archivos de otras apps).
    public static func guess(_ text: String) -> WaypointType {
        let t = text.lowercased()
        func has(_ words: String...) -> Bool { words.contains { t.contains($0) } }
        if has("árbol", "arbol", "tree") { return .arbol }
        if has("cascada", "catarata", "waterfall") { return .cascada }
        if has("agua", "río", "rio", "fuente", "water", "river", "spring") { return .agua }
        if has("mirador", "vista", "viewpoint", "summit", "cima", "cumbre") { return .mirador }
        if has("cruce", "intersecci", "junction", "fork") { return .cruce }
        if has("peligro", "danger", "caution", "cuidado") { return .peligro }
        if has("camp") { return .campamento }
        return .otro
    }
}

public struct Waypoint: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var lat: Double, lon: Double
    public var ele: Double?, time: Double?
    public var name: String, desc: String
    public var type: WaypointType
    public var photo: Bool
    public var photoSynced: Bool
    public var sample: Int?          // solo en las rutas de prueba

    public init(id: String = UUID().uuidString.lowercased(), lat: Double, lon: Double, ele: Double? = nil, time: Double? = nil,
                name: String = "", desc: String = "", type: WaypointType = .otro, photo: Bool = false,
                photoSynced: Bool = false, sample: Int? = nil) {
        self.id = id; self.lat = lat; self.lon = lon; self.ele = ele; self.time = time
        self.name = name; self.desc = desc; self.type = type; self.photo = photo
        self.photoSynced = photoSynced; self.sample = sample
    }
    enum K: String, CodingKey { case id, lat, lon, ele, time, name, desc, type, photo, photoSynced, sample }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        lat = try c.decode(Double.self, forKey: .lat); lon = try c.decode(Double.self, forKey: .lon)
        ele = try c.decodeIfPresent(Double.self, forKey: .ele); time = try c.decodeIfPresent(Double.self, forKey: .time)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        desc = try c.decodeIfPresent(String.self, forKey: .desc) ?? ""
        type = WaypointType.of(try c.decodeIfPresent(String.self, forKey: .type))
        photo = try c.decodeIfPresent(Bool.self, forKey: .photo) ?? false
        photoSynced = try c.decodeIfPresent(Bool.self, forKey: .photoSynced) ?? false
        sample = try c.decodeIfPresent(Int.self, forKey: .sample)
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        try c.encode(id, forKey: .id); try c.encode(lat, forKey: .lat); try c.encode(lon, forKey: .lon)
        try c.encode(ele, forKey: .ele); try c.encode(time, forKey: .time)
        try c.encode(name, forKey: .name); try c.encode(desc, forKey: .desc)
        try c.encode(type.rawValue, forKey: .type); try c.encode(photo, forKey: .photo)
        if photoSynced { try c.encode(true, forKey: .photoSynced) }
        try c.encodeIfPresent(sample, forKey: .sample)
    }
}

// Foto agregada desde la galería (con lugar solo si la foto lo traía y está cerca).
public struct RoutePhoto: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var lat: Double?, lon: Double?, time: Double?
    public var photoSynced: Bool
    public init(id: String = UUID().uuidString.lowercased(), lat: Double? = nil, lon: Double? = nil, time: Double? = nil, photoSynced: Bool = false) {
        self.id = id; self.lat = lat; self.lon = lon; self.time = time; self.photoSynced = photoSynced
    }
}

public struct Route: Codable, Hashable, Identifiable, Sendable {
    public enum Source: String, Codable, Sendable { case recorded, imported, demo }
    public var id: String
    public var name: String
    public var sport: Sport
    public var source: Source
    public var startedAt: Double?          // ms
    public var createdAt: Double           // ms
    public var segments: [[GeoPoint]]
    public var waypoints: [Waypoint] = []
    public var photos: [RoutePhoto] = []
    public var notes = ""
    public var difficulty: Difficulty?
    public var stats: RouteStats
    public var run: RunRecord?             // vueltas, series y si fue en pista (solo Correr)
    public var light = false               // solo la línea simplificada (bajada de la cuenta)
    public var synced = false
    public var demo: Bool { source == .demo }
    // Una carrera en pista (o adentro) guarda como mucho el lugar: no hay nada que dibujar.
    public var hasLine: Bool { segments.contains { s in s.contains { $0.lat != s[0].lat || $0.lon != s[0].lon } } }

    public init(id: String = UUID().uuidString.lowercased(), name: String, sport: Sport, source: Source,
                startedAt: Double?, createdAt: Double = Date().timeIntervalSince1970 * 1000,
                segments: [[GeoPoint]], waypoints: [Waypoint] = [], stats: RouteStats? = nil) {
        self.id = id; self.name = name; self.sport = sport; self.source = source
        self.startedAt = startedAt; self.createdAt = createdAt
        self.segments = segments; self.waypoints = waypoints
        self.stats = stats ?? Geo.stats(segments)
    }
}
