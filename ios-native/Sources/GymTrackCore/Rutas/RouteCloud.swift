// Cómo se guarda una ruta en la cuenta (tabla routes + GPX en Storage), igual
// que js/features/rutas/sync.js. Acá solo las conversiones: se prueban en Linux.
import Foundation

// Lo que muestra la lista: la ruta con la línea simplificada y la hora ya
// calculada con el archivo completo.
public struct RouteItem: Codable, Hashable, Identifiable, Sendable {
    public var route: Route
    public var start: Double?               // cuándo se hizo; nil si el archivo no lo dice
    public var moving: Double?              // tiempo en movimiento, si se sabe
    public var remoteAt: Double?            // updated_at de la cuenta la última vez que se vio
    public var id: String { route.id }

    public init(_ r: Route, remoteAt: Double? = nil) {
        let t = RouteAnalysis.timing(r)
        start = t?.start; moving = (t?.moving ?? 0) > 0 ? t?.moving : nil
        self.remoteAt = remoteAt
        route = r
        route.segments = r.segments.map { Geo.simplify($0, tol: 8) }
    }
    // "3 ene 2027", o cuándo se importó si el archivo no trae fecha.
    public var dateText: String {
        func d(_ ms: Double) -> String { Dates.long(Date(timeIntervalSince1970: ms / 1000)) }
        if let s = start { return d(s) + (route.source == .imported ? " · importada" : "") }
        if route.source == .imported { return "Importada el \(d(route.createdAt))" }
        return d(route.startedAt ?? route.createdAt)
    }
    // Más nuevas primero.
    public var sortKey: Double { start ?? route.startedAt ?? route.createdAt }
}

public enum RouteCloud {
    public static func gpxPath(_ uid: String, _ id: String) -> String { "\(uid)/\(id).gpx" }
    public static func photoPath(_ uid: String, _ route: String, _ photo: String) -> String { "\(uid)/\(route)/\(photo).jpg" }
    private static func r1(_ v: Double) -> Double { (v * 10).rounded() / 10 }
    // La tabla no acepta negativos ni números que no caben (archivos con horas en desorden).
    private static func cap(_ v: Double, _ top: Double) -> Double { v.isFinite ? min(top, max(0, v)) : 0 }
    // El límite de la tabla cuenta códigos, no letras: un emoji puede ser varios.
    private static func short(_ s: String, _ n: Int) -> String { var u = String.UnicodeScalarView(); u.append(contentsOf: s.unicodeScalars.prefix(n)); return String(u) }
    private static func r6(_ v: Double) -> Double { (v * 1e6).rounded() / 1e6 }

    public static func row(_ r: Route, uid: String, now: Double) -> JSON {
        let s = r.stats, box = Geo.bounds(r.segments, waypoints: r.waypoints)
        let line = Geo.simplify(r.segments.flatMap { $0 }, tol: 8)
        return [
            "id": .string(r.id), "user_id": .string(uid),
            "name": .string(short(r.name.isEmpty ? "Ruta" : r.name, 120)),
            "sport": .string(r.sport.rawValue),
            "source": .string(r.source == .imported ? "imported" : "recorded"),
            "started_at": r.startedAt.map { .string(Dates.isoString(Date(timeIntervalSince1970: $0 / 1000))) } ?? .null,
            "distance_m": .number(r1(cap(s.distance, 9e8))), "moving_s": .number(cap(s.movingTime, 2e9).rounded()), "total_s": .number(cap(s.totalTime, 2e9).rounded()),
            "gain_m": .number(r1(cap(s.gain, 999_999))), "loss_m": .number(r1(cap(s.loss, 999_999))),
            "bbox": box.map { .array([.array([.number($0.west), .number($0.south)]), .array([.number($0.east), .number($0.north)])]) } ?? .null,
            "preview": .array(line.map { .array([.number(r6($0.lon)), .number(r6($0.lat))]) }),
            "waypoints": .array(r.waypoints.map { w in
                ["id": .string(w.id), "lat": .number(w.lat), "lon": .number(w.lon), "ele": JSON(w.ele), "time": JSON(w.time),
                 "name": .string(w.name), "desc": .string(w.desc), "type": .string(w.type.rawValue), "photo": .bool(w.photo)]
            }),
            "gpx_path": .string(gpxPath(uid, r.id)),
            "updated_at": .string(Dates.isoString(Date(timeIntervalSince1970: now / 1000))),
        ]
    }

    private static func ms(_ j: JSON) -> Double? { j.string.flatMap(Dates.parse).map { ($0.timeIntervalSince1970 * 1000).rounded() } }
    public static func updatedAt(_ j: JSON) -> Double? { ms(j["updated_at"]) }

    // Fila de la cuenta → ruta "liviana": la línea completa se baja al abrirla.
    public static func light(_ j: JSON) -> Route? {
        guard let id = j["id"].string, isSafe(id) else { return nil }
        let pts = (j["preview"].array ?? []).compactMap { p -> GeoPoint? in
            guard let lon = p[0].number, let lat = p[1].number, abs(lat) <= 90, abs(lon) <= 180 else { return nil }
            return GeoPoint(lat, lon)
        }
        var r = Route(id: id, name: j["name"].string ?? "Ruta", sport: Sport.of(j["sport"].string),
                      source: j["source"].string == "imported" ? .imported : .recorded,
                      startedAt: ms(j["started_at"]), createdAt: ms(j["created_at"]) ?? ms(j["updated_at"]) ?? 0,
                      segments: pts.isEmpty ? [] : [pts], waypoints: (j["waypoints"].array ?? []).compactMap { $0.decode(Waypoint.self) },
                      stats: RouteStats(distance: j["distance_m"].number ?? 0, movingTime: j["moving_s"].number ?? 0, totalTime: j["total_s"].number ?? 0,
                                        gain: j["gain_m"].number ?? 0, loss: j["loss_m"].number ?? 0))
        r.light = true; r.synced = true
        return r
    }
    // Las ids van en nombres de archivo: solo letras, números y guiones.
    public static func isSafe(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }
    }

    // La liviana con lo que trae su archivo. Los números de la cuenta (medidos
    // al grabar) ganan; del archivo salen los que la cuenta no guarda. Lo que se
    // cambió en este teléfono antes de bajar el archivo también gana.
    public static func full(_ light: Route, file: RouteFile) -> Route {
        var r = light
        r.segments = file.segments; r.light = false
        r.notes = light.notes.isEmpty ? file.notes : light.notes
        r.difficulty = light.difficulty ?? file.difficulty
        r.run = light.run ?? file.run
        let known = Set(file.photos.map(\.id))
        r.photos = file.photos.map { var p = $0; p.photoSynced = true; return p } + light.photos.filter { !known.contains($0.id) }
        r.waypoints = light.waypoints.map { var w = $0; w.photoSynced = w.photo; return w }
        let s = Geo.stats(file.segments)
        r.stats.maxEle = s.maxEle; r.stats.minEle = s.minEle
        if r.stats.distance == 0 { r.stats = s }
        return r
    }

    // Mensaje para la pantalla. nil si no hace falta decir nada.
    public static let missing = "Falta correr sql/2026-12-29-rutas.sql en Supabase. Mientras tanto, las rutas quedan en este teléfono."
    public static let offline = "Sin conexión: se copian a tu cuenta cuando vuelva la señal."
    public static func isMissing(_ message: String) -> Bool {
        let m = message.lowercased()
        return m.contains("bucket not found") || (m.contains("routes") && (m.contains("does not exist") || m.contains("not find")))
    }
}

// ---------- Clima ----------
// Open-Meteo: gratis para uso no comercial, sin cuenta; pide mostrar el crédito.
// Solo recibe el inicio de la ruta redondeado a ~1 km y su altura.
public struct Forecast: Codable, Sendable {
    public struct Day: Codable, Hashable, Identifiable, Sendable {
        public var date: String, code: Int?, max: Double, min: Double, rain: Double?
        public var id: String { date }
    }
    public var at: Double                   // ms
    public var offset: Double               // segundos de la zona horaria del lugar
    public var days: [Day]
    public static let count = 5

    public static func key(_ lat: Double, _ lon: Double, _ ele: Double?) -> String {
        String(format: "%.2f,%.2f,", lat, lon) + (ele.map { String(Int(($0 / 10).rounded() * 10)) } ?? "")
    }
    public static func url(_ lat: Double, _ lon: Double, _ ele: Double?) -> URL? {
        var s = String(format: "https://api.open-meteo.com/v1/forecast?latitude=%.2f&longitude=%.2f", lat, lon)
        if let e = ele { s += "&elevation=\(Int((e / 10).rounded() * 10))" }
        return URL(string: s + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=auto&forecast_days=\(count)")
    }
    public init?(_ j: JSON, now: Double) {
        let d = j["daily"]
        let list = (d["time"].array ?? []).enumerated().compactMap { i, t -> Day? in
            guard let date = t.string, case .number(let hi) = d["temperature_2m_max"][i], case .number(let lo) = d["temperature_2m_min"][i] else { return nil }
            return Day(date: date, code: d["weather_code"][i].int, max: hi, min: lo, rain: d["precipitation_probability_max"][i].number)
        }
        guard !list.isEmpty else { return nil }
        at = now; offset = j["utc_offset_seconds"].number ?? 0; days = list
    }
    // Días que todavía sirven: de hoy en adelante, con la hora de ese lugar.
    public func usable(now: Double) -> [Day] { let t = today(now); return days.filter { $0.date >= t } }
    public func today(_ now: Double) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        let p = c.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: now / 1000 + offset))
        return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
    }
    public func name(_ d: Day, now: Double) -> String {
        if d.date == today(now) { return "Hoy" }
        guard let day = Dates.day(d.date) else { return "" }
        return String(Dates.dayLabel(Dates.dayKey(day)).prefix(3))
    }
    // Códigos WMO: ícono y nombre.
    public static func kind(_ code: Int?) -> (symbol: String, label: String) {
        guard let c = code else { return ("cloud.fill", "") }
        switch c {
        case ...1: return ("sun.max.fill", "Despejado")
        case 2: return ("cloud.sun.fill", "Parcialmente nublado")
        case 3: return ("cloud.fill", "Nublado")
        case ...48: return ("cloud.fog.fill", "Niebla")
        case ...57: return ("cloud.drizzle.fill", "Llovizna")
        case ...67: return ("cloud.rain.fill", "Lluvia")
        case ...77: return ("cloud.snow.fill", "Nieve")
        case ...82: return ("cloud.heavyrain.fill", "Aguaceros")
        case ...86: return ("cloud.snow.fill", "Nieve")
        default: return ("cloud.bolt.rain.fill", "Tormenta")
        }
    }
}
