// Lector de GPX y KML. Lee el archivo de corrido, sin armar el árbol
// completo: una ruta de cientos de miles de puntos no llena la memoria.
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

final class XMLRoute: NSObject, XMLParserDelegate {
    static func read(_ bytes: [UInt8], ext: String) throws -> RouteFile {
        let kind = ext == "kml" ? "KML" : "GPX"
        guard let data = clean(bytes) else { throw RouteFileError("El archivo no es un \(kind) válido.") }
        // Por partes: de una sola vez, el lector no acepta archivos de más de 10 MB.
        let p = XMLParser(stream: InputStream(data: data)), d = XMLRoute()
        p.delegate = d
        p.shouldProcessNamespaces = false
        p.shouldResolveExternalEntities = false
        let ok = p.parse()
        if let root = d.root, root != "gpx", root != "kml" { throw RouteFileError("El archivo no es un GPX, KML ni FIT.") }
        guard ok, d.stack.isEmpty, let root = d.root else { throw RouteFileError("El archivo no es un \(d.root?.uppercased() ?? kind) válido.") }
        let f = root == "kml" ? d.kmlResult() : d.gpxResult()
        if f.segments.isEmpty && f.waypoints.isEmpty && f.run == nil { throw RouteFileError("El \(root.uppercased()) no tiene ruta ni puntos.") }
        return f
    }

    // Texto en UTF-8 y sin el encabezado, que a veces dice otra cosa.
    private static func clean(_ b: [UInt8]) -> Data? {
        var s: String
        if b.starts(with: [0xFF, 0xFE]) || b.starts(with: [0xFE, 0xFF]) {
            guard let t = String(data: Data(b), encoding: .utf16) else { return nil }
            s = t
        } else {
            let head = String(decoding: b.prefix(200), as: UTF8.self).lowercased()
            if head.contains("iso-8859") || head.contains("windows-125"), String(validatingUTF8Bytes: b) == nil {
                s = String(data: Data(b), encoding: .windowsCP1252) ?? String(data: Data(b), encoding: .isoLatin1) ?? ""
            } else { s = String(decoding: b, as: UTF8.self) }
        }
        guard let lt = s.utf8.firstIndex(of: 60) else { return nil }
        s = String(s[lt...])
        if s.hasPrefix("<?xml"), let end = s.range(of: "?>") { s = String(s[end.upperBound...]) }
        return Data(s.utf8)
    }

    // ---------- Estado común ----------
    private var root: String?
    private var stack: [String] = []
    private var capture: String?
    private var captureDepth = 0
    private func up(_ n: Int) -> String { stack.count > n ? stack[stack.count - 1 - n] : "" }
    private static func local(_ q: String) -> String {
        guard let i = q.utf8.lastIndex(of: 58) else { return q }
        return String(q[q.index(after: i)...])
    }

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        let n = Self.local(element)
        if root == nil {
            root = n
            creator = a["creator"] ?? ""
            if n != "gpx" && n != "kml" { parser.abortParsing(); return }
        }
        stack.append(n)
        if capture != nil { return }
        let want = root == "kml" ? kmlStart(n) : gpxStart(n, a)
        if want { capture = ""; captureDepth = stack.count }
    }
    func parser(_ parser: XMLParser, foundCharacters s: String) { capture?.append(s) }
    func parser(_ parser: XMLParser, foundCDATA data: Data) { capture?.append(String(decoding: data, as: UTF8.self)) }
    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        guard let n = stack.last else { return }
        if let t = capture {
            if stack.count == captureDepth {
                capture = nil
                if root == "kml" { kmlText(n, t) } else { gpxText(n, t) }
            }
        } else if root == "kml" { kmlEnd(n) } else { gpxEnd(n) }
        stack.removeLast()
    }

    private static func float(_ s: String?) -> Double? {
        guard let s else { return nil }
        if let v = Double(s), v.isFinite { return v }
        // Como parseFloat: lo que se entienda del principio.
        var t = "", seen = false
        for c in s.trimmed {
            if c.isASCII && c.isNumber { t.append(c); seen = true }
            else if (c == "-" || c == "+") && t.isEmpty { t.append(c) }
            else if c == "." && !t.contains(".") { t.append(c) }
            else { break }
        }
        return seen ? Double(t.hasSuffix(".") ? String(t.dropLast()) : t.hasPrefix(".") ? "0" + t : t) : nil
    }

    // ---------- GPX ----------
    private struct Pt { var lat: Double, lon: Double; var ok: Bool; var ele: Double?; var time: Double?; var text: [String: String] = [:] }
    private var creator = ""
    private var seg: [GeoPoint]?, rteSeg: [GeoPoint]?
    private var tracks: [[GeoPoint]] = [], plans: [[GeoPoint]] = []
    private var pt: Pt?
    private var ptDepth = 0
    private var wpts: [Waypoint] = []
    private var trkCount = 0, metaCount = 0
    private var trk: [String: String] = [:], meta: [String: String] = [:], rte: [String: String] = [:]
    private var photos: [RoutePhoto] = []

    private func gpxStart(_ n: String, _ a: [String: String]) -> Bool {
        if pt != nil {
            guard stack.count == ptDepth + 1 else { return false }
            if n == "ele" || n == "time" { return true }
            return stack[ptDepth - 1] == "wpt" && ["name", "desc", "cmt", "type", "sym"].contains(n)
        }
        switch n {
        case "trk": trkCount += 1
        case "metadata": metaCount += 1
        case "trkseg": seg = []
        case "rte": rteSeg = []
        case "trkpt" where seg != nil, "rtept" where rteSeg != nil, "wpt" where stack.count == 2:
            let la = Self.float(a["lat"]), lo = Self.float(a["lon"])
            let ok = la.map { abs($0) <= 90 } == true && lo.map { abs($0) <= 180 } == true
            pt = Pt(lat: la ?? 0, lon: lo ?? 0, ok: ok); ptDepth = stack.count
        case "name", "desc", "type":
            return (up(1) == "trk" && trkCount == 1) || (up(1) == "metadata" && metaCount == 1) || up(1) == "rte"
        case "dificultad", "carrera": return up(1) == "extensions" && up(2) == "trk" && trkCount == 1
        case "foto" where up(1) == "extensions" && up(2) == "trk" && trkCount == 1:
            guard let id = a["id"], !id.isEmpty, id.utf8.allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 95 || $0 == 45 }) else { break }
            let la = Self.float(a["lat"]), lo = Self.float(a["lon"]), both = la != nil && lo != nil
            photos.append(RoutePhoto(id: id, lat: both ? la : nil, lon: both ? lo : nil, time: a["time"].flatMap(IsoTime.parse), photoSynced: true))
        default: break
        }
        return false
    }
    private func gpxText(_ n: String, _ t: String) {
        if pt != nil {
            switch n {
            case "ele": if pt!.ele == nil { pt!.ele = Self.float(t) }
            case "time": if pt!.time == nil { pt!.time = IsoTime.parse(t) }
            default: if pt!.text[n] == nil { pt!.text[n] = t.trimmed }
            }
            return
        }
        switch up(1) {
        case "trk": if trk[n] == nil { trk[n] = t.trimmed }
        case "metadata": if meta[n] == nil { meta[n] = t.trimmed }
        case "rte": if rte[n] == nil { rte[n] = t.trimmed }
        case "extensions": if trk[n] == nil { trk[n] = t.trimmed }
        default: break
        }
    }
    private func gpxEnd(_ n: String) {
        if let p = pt {
            guard stack.count == ptDepth else { return }
            pt = nil
            guard p.ok else { return }
            let g = GeoPoint(p.lat, p.lon, p.ele, p.time)
            if n == "trkpt" { seg?.append(g) } else if n == "rtept" { rteSeg?.append(g) }
            else {
                let name = p.text["name"] ?? "", desc = (p.text["desc"] ?? "").isEmpty ? p.text["cmt"] ?? "" : p.text["desc"]!
                let hint = (p.text["type"] ?? "").isEmpty ? p.text["sym"] ?? "" : p.text["type"]!
                wpts.append(Waypoint(lat: p.lat, lon: p.lon, ele: p.ele, time: p.time, name: name, desc: desc,
                                     type: WaypointType(rawValue: hint) ?? .guess("\(hint) \(name)")))
            }
            return
        }
        if n == "trkseg", let s = seg { if !s.isEmpty { tracks.append(s) }; seg = nil }
        if n == "rte", let s = rteSeg { if !s.isEmpty { plans.append(s) }; rteSeg = nil }
    }
    private func gpxResult() -> RouteFile {
        func first(_ v: String?...) -> String { v.compactMap { $0 }.first { !$0.isEmpty } ?? "" }
        var f = RouteFile()
        f.segments = tracks.isEmpty ? plans : tracks      // rutas planificadas si no hay track
        f.waypoints = wpts; f.photos = photos
        f.name = first(trk["name"], meta["name"], rte["name"])
        f.typeHint = trk["type"] ?? ""
        let desc = first(trk["desc"], meta["desc"])
        // Lo que escribió él mismo se respeta tal cual; lo de otras apps se limpia.
        f.notes = creator == RouteFiles.creator ? String(desc.prefix(RouteFiles.notesMax)) : RouteFiles.cleanDesc(desc, name: f.name)
        f.difficulty = trk["dificultad"].flatMap(Difficulty.init(rawValue:))
        f.run = trk["carrera"].flatMap(RunRecord.init(text:))
        return f
    }

    // ---------- KML ----------
    private struct Place { var name = "", desc = ""; var point: GeoPoint?; var pointSeen = false, line = false }
    private var place: Place?
    private var placeDepth = 0, docDepth = 0, docCount = 0
    private var doc: [String: String] = [:]
    private var whens: [Double?] = [], coords: [GeoPoint?] = [], inTrack = false
    private var lines: [[GeoPoint]] = [], timed: [[GeoPoint]] = []
    private var lineDesc: String?, lineName = ""

    private func kmlStart(_ n: String) -> Bool {
        switch n {
        case "Document": docCount += 1; if docCount == 1 { docDepth = stack.count }
        case "Placemark": place = Place(); placeDepth = stack.count
        case "Track": inTrack = true; whens = []; coords = []; place?.line = true
        case "LineString": place?.line = true
        case "when", "coord": return inTrack
        case "coordinates":
            if up(1) == "LineString" { return true }
            return up(1) == "Point" && place != nil && place?.pointSeen == false
        case "name", "description":
            if place != nil { return stack.count == placeDepth + 1 }
            return docCount == 1 && docDepth > 0 && stack.count == docDepth + 1
        default: break
        }
        return false
    }
    private func kmlText(_ n: String, _ t: String) {
        switch n {
        case "when": whens.append(IsoTime.parse(t))
        case "coord": coords.append(Self.coords(t, separator: 32).first)
        case "coordinates":
            let c = Self.coords(t, separator: 44)
            if up(1) == "Point" { place?.pointSeen = true; place?.point = c.first } else if c.count > 1 { lines.append(c) }
        case "name", "description":
            if place != nil {
                if n == "name" { if place!.name.isEmpty { place!.name = t.trimmed } } else if place!.desc.isEmpty { place!.desc = t }
            } else if doc[n] == nil { doc[n] = t }
        default: break
        }
    }
    private func kmlEnd(_ n: String) {
        if n == "Track" {
            inTrack = false
            var s: [GeoPoint] = []
            for (i, c) in coords.enumerated() {
                guard var p = c else { continue }
                p.time = i < whens.count ? whens[i] : nil
                s.append(p)
            }
            if s.count > 1 { timed.append(s) }
            whens = []; coords = []
        }
        if n == "Placemark", let p = place {
            place = nil
            if p.line, lineDesc == nil { lineDesc = p.desc; lineName = p.name }
            if let c = p.point {
                let desc = String(p.desc.replacing("<[^>]+>", " ").trimmed.prefix(300))
                wpts.append(Waypoint(lat: c.lat, lon: c.lon, ele: c.ele, name: p.name, desc: desc, type: .guess(p.name)))
            }
        }
        if n == "Document", stack.count == docDepth { docDepth = 0 }
    }
    private func kmlResult() -> RouteFile {
        var f = RouteFile()
        f.segments = timed.isEmpty ? lines : timed
        f.waypoints = wpts
        f.name = (doc["name"] ?? "").trimmed
        if f.name.isEmpty { f.name = lineName }
        let d = doc["description"] ?? ""
        f.notes = RouteFiles.cleanDesc(d.isEmpty ? lineDesc ?? "" : d, name: f.name)
        return f
    }

    // "lon,lat,altura lon,lat,altura..." (o "lon lat altura" en gx:coord).
    private static func coords(_ s: String, separator: UInt8) -> [GeoPoint] {
        var out: [GeoPoint] = [], v: [Double?] = [], num: [UInt8] = []
        func flush() { v.append(Double(String(decoding: num, as: UTF8.self))); num.removeAll(keepingCapacity: true) }
        func point() {
            if v.count >= 2, let lo = v[0], let la = v[1], lo.isFinite, la.isFinite, abs(la) <= 90, abs(lo) <= 180 {
                let e = v.count > 2 ? v[2] : nil
                out.append(GeoPoint(la, lo, e?.isFinite == true ? e : nil))
            }
            v.removeAll(keepingCapacity: true)
        }
        if separator == 32 {
            v = s.split(whereSeparator: \.isWhitespace).map { Double($0) }
            point()
            return out
        }
        for c in s.utf8 {
            if c == separator { flush() }
            else if c <= 32 { if !num.isEmpty || !v.isEmpty { flush(); point() } }
            else { num.append(c) }
        }
        if !num.isEmpty || !v.isEmpty { flush(); point() }
        return out
    }
}

private extension String {
    init?(validatingUTF8Bytes b: [UInt8]) {
        guard let s = String(data: Data(b), encoding: .utf8) else { return nil }
        self = s
    }
}
