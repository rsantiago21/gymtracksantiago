// Archivos de rutas que entran y salen: GPX (Wikiloc, Strava, Garmin), KML y
// KMZ (Google Earth, Wikiloc) y FIT (relojes Garmin). Versión Swift de
// gpx.js e import.js; además abre los comprimidos (.kmz, .zip y .gz).
import Foundation

public struct RouteFileError: LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

// Lo que trae un archivo, sin guardar nada todavía.
public struct RouteFile: Sendable {
    public var name = "", notes = ""
    public var typeHint = ""                 // deporte escrito en el archivo
    public var difficulty: Difficulty?
    public var segments: [[GeoPoint]] = []
    public var waypoints: [Waypoint] = []
    public var photos: [RoutePhoto] = []     // solo en la copia de la cuenta
    public var run: RunRecord?               // vueltas y series, si lo escribió GymTrack
    public init() {}
}

public enum RouteFiles {
    public static let extensions = ["gpx", "kml", "kmz", "fit", "gz", "zip"]
    public static let maxBytes = 60 * 1024 * 1024
    public static let notesMax = 4000
    static let creator = "GymTrack Rutas"

    // Un archivo elegido o abierto con la app → ruta nueva lista para guardar.
    public static func parse(data: Data, name: String) throws -> Route {
        let f = try read(data: data, name: name)
        let hint = f.typeHint.lowercased()
        func has(_ w: String...) -> Bool { w.contains { hint.contains($0) } }
        let sport: Sport = has("run", "correr") ? .correr : has("bik", "cycl", "bici", "ride") ? .bici : has("walk", "camin") ? .caminata : .senderismo
        let first = f.segments.lazy.flatMap { $0 }.compactMap(\.time).first
        var r = Route(name: f.name.isEmpty ? cleanName(name) : f.name, sport: sport, source: .imported,
                      startedAt: RouteAnalysis.timesOk(f.segments, sport: sport) ? first : nil,
                      segments: f.segments, waypoints: f.waypoints)
        r.notes = f.notes
        r.difficulty = f.difficulty
        r.run = f.run
        return r
    }

    // Lee el archivo tal cual (también el que se baja de la cuenta).
    public static func read(data: Data, name: String = "") throws -> RouteFile {
        guard !data.isEmpty else { throw RouteFileError("El archivo está vacío.") }
        guard data.count <= maxBytes else { throw RouteFileError("El archivo es demasiado grande (más de 60 MB).") }
        var bytes = [UInt8](data), ext = (name as NSString).pathExtension.lowercased()
        // Comprimidos: uno adentro de otro como mucho.
        for _ in 0..<2 {
            if bytes.starts(with: [0x1F, 0x8B]) {
                bytes = try Unpack.gzip(bytes)
                ext = ((name as NSString).deletingPathExtension as NSString).pathExtension.lowercased()
            } else if bytes.starts(with: [0x50, 0x4B, 0x03, 0x04]) {
                (bytes, ext) = try Unpack.routeInZip(bytes)
            } else { break }
        }
        if ext == "fit" || FitReader.isFit(bytes) { return try tidy(FitReader.read(bytes)) }
        return try tidy(XMLRoute.read(bytes, ext: ext))
    }
    // Relojes y conversores escriben 0,0 cuando no hay GPS y alturas como -32768
    // cuando no hay dato: no son lugares ni alturas de verdad.
    private static func tidy(_ f: RouteFile) throws -> RouteFile {
        func real(_ e: Double?) -> Double? { e.flatMap { $0 > -12_000 && $0 < 60_000 ? $0 : nil } }
        var o = f
        o.segments = f.segments.compactMap { s in
            let t = s.filter { $0.lat != 0 || $0.lon != 0 }.map { p in var q = p; q.ele = real(p.ele); return q }
            return t.isEmpty ? nil : t
        }
        o.waypoints = f.waypoints.filter { $0.lat != 0 || $0.lon != 0 }.map { w in var q = w; q.ele = real(w.ele); return q }
        if o.segments.isEmpty && o.waypoints.isEmpty && o.run == nil { throw RouteFileError("El archivo no tiene puntos con GPS.") }
        return o
    }

    static func cleanName(_ file: String) -> String {
        var n = (file as NSString).lastPathComponent
        while extensions.contains((n as NSString).pathExtension.lowercased()) { n = (n as NSString).deletingPathExtension }
        return n.isEmpty ? "Ruta importada" : n
    }

    // Texto de una descripción: sin etiquetas HTML y con un tope de largo.
    public static func cleanDesc(_ t: String, name: String = "") -> String {
        var s = t.replacing(#"<br\s*/?>|</p>"#, "\n").replacing(#"<[a-z/!][^>]*>"#, "")
        s = s.replacing(#"[ \t]+"#, " ").replacing(#"\s*\n\s*\n\s*"#, "\n\n").trimmed
        s = String(s.prefix(notesMax))
        return s == name.trimmed ? "" : s
    }

    // ---------- Escribir ----------
    // photos: anota también las fotos de la galería (solo para la copia de la cuenta).
    public static func gpx(_ route: Route, photos: Bool = false) -> String {
        var ext = route.difficulty.map { "<gt:dificultad>\($0.rawValue)</gt:dificultad>" } ?? ""
        if let run = route.run { ext += "<gt:carrera>\(escape(run.text))</gt:carrera>" }
        if photos {
            for p in route.photos {
                ext += "<gt:foto id=\"\(escape(p.id))\""
                if let la = p.lat, let lo = p.lon, la.isFinite, lo.isFinite { ext += " lat=\"\(la)\" lon=\"\(lo)\"" }
                if let t = p.time, t > 0 { ext += " time=\"\(IsoTime.text(t))\"" }
                ext += "/>"
            }
        }
        var o = ""
        o.reserveCapacity(400 + route.segments.reduce(0) { $0 + $1.count } * 110)
        func open(_ tag: String, _ lat: Double, _ lon: Double, _ ele: Double?, _ time: Double?) {
            o += "<\(tag) lat=\"\(fixed(lat, 7))\" lon=\"\(fixed(lon, 7))\">"
            if let e = ele, e.isFinite { o += "<ele>\(fixed(e, 1))</ele>" }
            if let t = time, t.isFinite { o += "<time>\(IsoTime.text(t))</time>" }
        }
        let name = escape(route.name)
        o += "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"\(creator)\" xmlns=\"http://www.topografix.com/GPX/1/1\" xmlns:gt=\"urn:gymtrack:gpx:1\">\n"
        o += "  <metadata><name>\(name)</name>"
        if let s = route.startedAt, s > 0 { o += "<time>\(IsoTime.text(s))</time>" }
        o += "</metadata>\n  "
        for (i, w) in route.waypoints.enumerated() {
            if i > 0 { o += "\n  " }
            open("wpt", w.lat, w.lon, w.ele, w.time)
            o += "<name>\(escape(w.name.isEmpty ? w.type.label : w.name))</name>"
            if !w.desc.isEmpty { o += "<desc>\(escape(w.desc))</desc>" }
            o += "<sym>\(w.type.rawValue)</sym><type>\(w.type.rawValue)</type></wpt>"
        }
        o += "\n  <trk>\n    <name>\(name)</name>\n    "
        if !route.notes.isEmpty { o += "<desc>\(escape(route.notes))</desc>\n    " }
        o += "<type>\(route.sport.rawValue)</type>\n    "
        if !ext.isEmpty { o += "<extensions>\(ext)</extensions>" }
        o += "\n    "
        for (i, s) in route.segments.enumerated() {
            if i > 0 { o += "\n    " }
            o += "<trkseg>\n      "
            for (k, p) in s.enumerated() {
                if k > 0 { o += "\n      " }
                open("trkpt", p.lat, p.lon, p.ele, p.time)
                o += "</trkpt>"
            }
            o += "\n    </trkseg>"
        }
        o += "\n  </trk>\n</gpx>\n"
        return o
    }

    // Nombre del archivo para compartir: "Cerro-Chirripó.gpx".
    public static func fileName(_ route: Route, _ ext: String) -> String {
        let base = String((route.name.isEmpty ? "ruta" : route.name).unicodeScalars.filter {
            CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0) || CharacterSet.nonBaseCharacters.contains($0) || " _-".unicodeScalars.contains($0)
        }.map(Character.init)).trimmed.replacing(#"\s+"#, "-")
        return "\(base.isEmpty ? "ruta" : String(base.prefix(80))).\(ext)"
    }

    static func escape(_ s: String) -> String {
        var o = ""
        for c in s.unicodeScalars {
            switch c {
            case "<": o += "&lt;"
            case ">": o += "&gt;"
            case "&": o += "&amp;"
            case "'": o += "&apos;"
            case "\"": o += "&quot;"
            default:
                // Los caracteres de control no se permiten en XML: el archivo no abriría.
                if c.value >= 0x20 && c.value != 0xFFFE && c.value != 0xFFFF || c == "\n" || c == "\t" || c == "\r" { o.unicodeScalars.append(c) }
            }
        }
        return o
    }

    // Igual que toFixed() de JavaScript (la mitad exacta se aleja del cero).
    static func fixed(_ v: Double, _ d: Int) -> String {
        if d == 1, (v * 4).truncatingRemainder(dividingBy: 2).magnitude == 1, v.magnitude < 1e9 {
            return String(format: "%.1f", v + (v < 0 ? -0.01 : 0.01))
        }
        return String(format: "%.\(d)f", v)
    }
}

// ---------- Horas ----------
// Rápido y sin DateFormatter: un archivo largo trae decenas de miles.
enum IsoTime {
    // Días desde 1970 (calendario gregoriano).
    static func days(_ y: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y - 1 : y
        let era = (y >= 0 ? y : y - 399) / 400, yoe = y - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        return era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719468
    }
    static func text(_ ms: Double) -> String {
        guard ms.isFinite, abs(ms) < 8.64e15 else { return "" }
        let t = Int(ms.rounded(.towardZero))
        let day = t >= 0 ? t / 86400000 : (t - 86399999) / 86400000, r = t - day * 86400000
        let z = day + 719468, era = (z >= 0 ? z : z - 146096) / 146097, doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1, m = mp < 10 ? mp + 3 : mp - 9, y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        func p(_ v: Int, _ n: Int) -> String { let s = String(v); return String(repeating: "0", count: max(0, n - s.count)) + s }
        return "\(p(y, 4))-\(p(m, 2))-\(p(d, 2))T\(p(r / 3600000, 2)):\(p(r / 60000 % 60, 2)):\(p(r / 1000 % 60, 2)).\(p(r % 1000, 3))Z"
    }
    // "2026-12-29T15:00:00Z", con o sin fracción y con o sin zona. Sin zona es
    // hora local, como en Date.parse. nil si no se entiende.
    static func parse(_ s: String) -> Double? {
        let b = Array(s.utf8.drop { $0 <= 32 })
        var i = 0
        func num(_ n: Int) -> Int? {
            guard i + n <= b.count else { return nil }
            var v = 0
            for k in i..<(i + n) { guard b[k] >= 48, b[k] <= 57 else { return nil }; v = v * 10 + Int(b[k] - 48) }
            i += n
            return v
        }
        func eat(_ c: Character) -> Bool { if i < b.count, b[i] == c.asciiValue { i += 1; return true }; return false }
        guard let y = num(4), eat("-"), let mo = num(2), eat("-"), let d = num(2), (1...12).contains(mo), (1...31).contains(d) else { return nil }
        var t = Double(days(y, mo, d)) * 86400
        guard eat("T") || eat("t") || eat(" ") else { return t * 1000 }
        guard let h = num(2), eat(":"), let mi = num(2), h <= 24, mi < 60 else { return nil }
        t += Double(h * 3600 + mi * 60)
        if eat(":") {
            guard let se = num(2), se <= 60 else { return nil }
            t += Double(se)
            if eat(".") || eat(",") {
                var k = 0.1
                while i < b.count, b[i] >= 48, b[i] <= 57 { t += Double(b[i] - 48) * k; k /= 10; i += 1 }
            }
        }
        // Milisegundos enteros, como en la web.
        t = (t * 1000 + 0.0005).rounded(.down)
        if eat("Z") || eat("z") { return t }
        let plus = eat("+"), minus = !plus && eat("-")
        if plus || minus {
            guard let oh = num(2) else { return nil }
            _ = eat(":")
            let om = num(2) ?? 0
            return t - Double(oh * 60 + om) * 60000 * (plus ? 1 : -1)
        }
        let guess = Date(timeIntervalSince1970: t / 1000)
        let off = TimeZone.current.secondsFromGMT(for: guess.addingTimeInterval(-Double(TimeZone.current.secondsFromGMT(for: guess))))
        return t - Double(off) * 1000
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    func replacing(_ pattern: String, _ with: String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return self }
        return re.stringByReplacingMatches(in: self, range: NSRange(startIndex..., in: self), withTemplate: NSRegularExpression.escapedTemplate(for: with))
    }
}
