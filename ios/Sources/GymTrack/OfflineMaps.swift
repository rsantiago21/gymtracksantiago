// Mapas para usar sin señal (plan de Rutas, decisiones 15, 24, 25 y 26).
//
// Qué baja, para una zona que elegís en el mapa:
//  - El mapa de OpenFreeMap (calles, senderos y lugares, datos de
//    OpenStreetMap) en pedazos vectoriales hasta el zoom 14. Como se dibuja
//    desde datos, se ve nítido aunque acerques más.
//  - La elevación gratuita de AWS Terrain Tiles (para curvas de nivel,
//    relieve y corregir la altura de las rutas).
//  - El estilo del mapa, sus íconos y sus letras (una sola vez).
//  - Si se pide, la vista satélite gratuita EOxCloudless (Sentinel-2, unos
//    10 m de detalle, licencia CC BY-NC-SA 4.0: uso personal sin fines de
//    lucro y con el crédito a la vista). Hasta el zoom 14, que es su detalle
//    real, máximo 3000 pedazos por zona.
//
// Reglas de OpenFreeMap para descargas: las empieza la persona, máximo
// 3000 pedazos y 50 MB por descarga, máximo 4 a la vez, y la app se
// identifica con su propio User-Agent. Una zona más grande se baja en
// varias descargas.
//
// La web pide el mapa a gymtrack://app/offline/... (ver AppSchemeHandler):
// si el pedazo está guardado sale del teléfono; si no, se pide a internet.
import Foundation

final class OfflineMaps {
    static let shared = OfflineMaps()
    static let userAgent = "GymTrack-Rutas/1.0 (app personal de iPhone)"

    static let styleURL = URL(string: "https://tiles.openfreemap.org/styles/liberty")!
    static let tileJSONURL = URL(string: "https://tiles.openfreemap.org/planet")!
    static let demTemplate = Elevation.demURL
    static let satTemplate = "https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2025_3857/default/GoogleMapsCompatible/{z}/{y}/{x}.jpg"
    static let satMaxZoom = 14

    static let maxTilesPerDownload = 3000
    static let maxBytesPerDownload = 50 * 1024 * 1024
    static let vectorMaxZoom = 14
    static let demMaxZoom = 12
    static let glyphRanges = ["0-255", "256-511", "512-767", "8192-8447"]

    enum Kind: String { case vector, dem, sat }

    let root: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("rutas-mapas", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    private var areasFile: URL { root.appendingPathComponent("areas.json") }
    private var configFile: URL { root.appendingPathComponent("config.json") }
    private var styleDir: URL { root.appendingPathComponent("style", isDirectory: true) }

    private let queue = DispatchQueue(label: "gymtrack.offlinemaps")
    private var areas: [[String: Any]] = []
    private var cancelled: Set<String> = []
    private var running: Set<String> = []
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.httpAdditionalHeaders = ["User-Agent": OfflineMaps.userAgent]
        cfg.timeoutIntervalForRequest = 30
        cfg.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: cfg)
    }()

    init() {
        if let data = try? Data(contentsOf: areasFile),
           let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] {
            // Una descarga cortada por cerrar la app queda como "pausada".
            areas = list.map { a -> [String: Any] in
                var a = a
                if a["status"] as? String == "downloading" { a["status"] = "paused" }
                return a
            }
        }
    }

    // ---------- Archivos guardados ----------
    func tileFile(kind: Kind, z: Int, x: Int, y: Int) -> URL {
        root.appendingPathComponent("\(kind.rawValue)/\(z)/\(x)/\(y).\(kind == .vector ? "pbf" : kind == .dem ? "png" : "jpg")")
    }

    func localTile(kind: Kind, z: Int, x: Int, y: Int) -> Data? {
        try? Data(contentsOf: tileFile(kind: kind, z: z, x: x, y: y))
    }

    // ---------- Zonas ----------
    func list() -> [[String: Any]] { queue.sync { areas } }

    // Cuánto ocuparía una zona, sin bajar nada.
    // bbox: [oeste, sur, este, norte]
    func estimate(bbox: [Double], minZoom: Int, maxZoom: Int, demZoom: Int, satZoom: Int = 0) -> [String: Any] {
        guard bbox.count == 4 else { return ["error": "Zona inválida"] }
        let v = Tile.list(west: bbox[0], south: bbox[1], east: bbox[2], north: bbox[3],
                          minZoom: max(0, minZoom), maxZoom: min(Self.vectorMaxZoom, maxZoom))
        let d = Tile.list(west: bbox[0], south: bbox[1], east: bbox[2], north: bbox[3],
                          minZoom: 0, maxZoom: min(Self.demMaxZoom, demZoom))
        // Promedios aproximados (zona rural de Costa Rica). El tamaño real
        // se mide al bajar y la descarga se corta en 50 MB.
        let sat = satZoom > 0
            ? Tile.list(west: bbox[0], south: bbox[1], east: bbox[2], north: bbox[3],
                        minZoom: 0, maxZoom: min(Self.satMaxZoom, satZoom))
            : []
        let mapBytes = v.count * 25_000 + d.count * 90_000
        let bytes = mapBytes + sat.count * 35_000
        let fits = v.count <= Self.maxTilesPerDownload && mapBytes <= Self.maxBytesPerDownload
            && sat.count <= Self.maxTilesPerDownload
        return [
            "vectorTiles": v.count, "demTiles": d.count, "satTiles": sat.count,
            "estimatedBytes": bytes, "fits": fits,
            "maxTiles": Self.maxTilesPerDownload, "maxBytes": Self.maxBytesPerDownload,
        ]
    }

    func start(id: String, name: String, bbox: [Double], minZoom: Int, maxZoom: Int, demZoom: Int, satZoom: Int = 0) -> String? {
        guard RouteStore.isSafeId(id) else { return "Id inválido" }
        guard bbox.count == 4, bbox[0] < bbox[2], bbox[1] < bbox[3] else { return "Zona inválida" }
        let est = estimate(bbox: bbox, minZoom: minZoom, maxZoom: maxZoom, demZoom: demZoom, satZoom: satZoom)
        if (est["vectorTiles"] as? Int ?? 0) > Self.maxTilesPerDownload
            || (est["satTiles"] as? Int ?? 0) > Self.maxTilesPerDownload {
            return "La zona es muy grande para una sola descarga (más de \(Self.maxTilesPerDownload) pedazos). Dividila en dos o más."
        }
        queue.sync {
            if let i = areas.firstIndex(where: { $0["id"] as? String == id }) {
                areas[i]["status"] = "downloading"
                if satZoom > 0 { areas[i]["satZoom"] = min(Self.satMaxZoom, satZoom) }
            } else {
                areas.append([
                    "id": id, "name": String(name.prefix(80)), "bbox": bbox,
                    "minZoom": max(0, minZoom), "maxZoom": min(Self.vectorMaxZoom, maxZoom),
                    "demZoom": min(Self.demMaxZoom, demZoom),
                    "satZoom": min(Self.satMaxZoom, max(0, satZoom)),
                    "status": "downloading", "done": 0, "failed": 0, "bytes": 0,
                    "total": (est["vectorTiles"] as? Int ?? 0) + (est["demTiles"] as? Int ?? 0) + (est["satTiles"] as? Int ?? 0),
                    "createdAt": Date().timeIntervalSince1970 * 1000,
                ])
            }
            cancelled.remove(id)
            running.insert(id)
            saveAreas()
        }
        DispatchQueue.global(qos: .utility).async { self.run(id: id) }
        return nil
    }

    func cancel(id: String) {
        queue.sync {
            cancelled.insert(id)
            update(id) { $0["status"] = "paused" }
        }
    }

    // Borra la zona y los pedazos que ninguna otra zona usa.
    func delete(id: String) {
        cancel(id: id)
        let (area, others): ([String: Any]?, [[String: Any]]) = queue.sync {
            let a = areas.first { $0["id"] as? String == id }
            areas.removeAll { $0["id"] as? String == id }
            saveAreas()
            return (a, areas)
        }
        guard let area else { return }
        DispatchQueue.global(qos: .utility).async {
            let keep = Set(others.flatMap { self.keys(for: $0) })
            for key in self.keys(for: area) where !keep.contains(key) {
                try? FileManager.default.removeItem(at: self.root.appendingPathComponent(key))
            }
        }
    }

    // ---------- Descarga ----------
    private func run(id: String) {
        guard let area = queue.sync(execute: { areas.first { $0["id"] as? String == id } }) else { return }
        guard let template = vectorTemplate() else {
            queue.sync { update(id) { $0["status"] = "error"; $0["error"] = "No se pudo leer el mapa de OpenFreeMap (¿sin señal?)." } }
            return
        }
        _ = prepareStyle()

        let bbox = (area["bbox"] as? [NSNumber])?.map(\.doubleValue) ?? (area["bbox"] as? [Double]) ?? []
        guard bbox.count == 4 else { return }
        let minZ = area["minZoom"] as? Int ?? 0, maxZ = area["maxZoom"] as? Int ?? Self.vectorMaxZoom
        let demZ = area["demZoom"] as? Int ?? Self.demMaxZoom
        let satZ = area["satZoom"] as? Int ?? 0
        let vector = Tile.list(west: bbox[0], south: bbox[1], east: bbox[2], north: bbox[3], minZoom: minZ, maxZoom: maxZ)
        let dem = Tile.list(west: bbox[0], south: bbox[1], east: bbox[2], north: bbox[3], minZoom: 0, maxZoom: demZ)
        let sat = satZ > 0 ? Tile.list(west: bbox[0], south: bbox[1], east: bbox[2], north: bbox[3], minZoom: 0, maxZoom: satZ) : []
        let jobs: [(Kind, Int, Int, Int)] = vector.map { (Kind.vector, $0.z, $0.x, $0.y) }
            + dem.map { (Kind.dem, $0.z, $0.x, $0.y) }
            + sat.map { (Kind.sat, $0.z, $0.x, $0.y) }

        let sem = DispatchSemaphore(value: 4)            // máximo 4 a la vez
        let group = DispatchGroup()
        var bytes = 0, mapBytes = 0, done = 0, failed = 0
        let lock = NSLock()
        var stopReason: String?

        for (kind, z, x, y) in jobs {
            if queue.sync(execute: { cancelled.contains(id) }) { break }
            // El límite de 50 MB es la regla de OpenFreeMap: cuenta solo su mapa.
            lock.lock(); let over = kind == .vector && mapBytes > Self.maxBytesPerDownload; lock.unlock()
            if over { stopReason = "Se llegó al límite de 50 MB por descarga. Bajá el resto en otra zona."; break }

            let file = tileFile(kind: kind, z: z, x: x, y: y)
            if FileManager.default.fileExists(atPath: file.path) {
                lock.lock(); done += 1; lock.unlock()
                continue
            }
            let urlString = (kind == .vector ? template : kind == .dem ? Self.demTemplate : Self.satTemplate)
                .replacingOccurrences(of: "{z}", with: "\(z)")
                .replacingOccurrences(of: "{x}", with: "\(x)")
                .replacingOccurrences(of: "{y}", with: "\(y)")
            guard let url = URL(string: urlString) else { continue }
            sem.wait()
            group.enter()
            session.dataTask(with: url) { data, resp, _ in
                defer { sem.signal(); group.leave() }
                let ok = (resp as? HTTPURLResponse)?.statusCode == 200
                if ok, let data {
                    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? data.write(to: file, options: .atomic)
                    lock.lock(); bytes += data.count; if kind == .vector { mapBytes += data.count }; done += 1; lock.unlock()
                } else if (resp as? HTTPURLResponse)?.statusCode == 404 {
                    lock.lock(); done += 1; lock.unlock()     // mar u océano: no hay pedazo
                } else {
                    lock.lock(); failed += 1; lock.unlock()
                }
                lock.lock(); let d = done, f = failed, b = bytes; lock.unlock()
                if (d + f) % 25 == 0 {
                    self.queue.async { self.update(id) { $0["done"] = d; $0["failed"] = f; $0["bytes"] = b } }
                }
            }.resume()
        }
        group.wait()
        queue.sync {
            running.remove(id)
            let wasCancelled = cancelled.contains(id)
            update(id) { a in
                a["done"] = done; a["failed"] = failed
                a["bytes"] = max(a["bytes"] as? Int ?? 0, bytes)
                if let stopReason { a["status"] = "limit"; a["error"] = stopReason }
                else if wasCancelled { a["status"] = "paused" }
                else if failed > 0 { a["status"] = "partial"; a["error"] = "\(failed) pedazos no bajaron. Tocá descargar otra vez para completarlos." }
                else { a["status"] = "ready"; a.removeValue(forKey: "error") }
                a["updatedAt"] = Date().timeIntervalSince1970 * 1000
            }
            saveAreas()
        }
    }

    // Claves de archivo de una zona (para saber qué borrar).
    private func keys(for area: [String: Any]) -> [String] {
        let bbox = (area["bbox"] as? [NSNumber])?.map(\.doubleValue) ?? (area["bbox"] as? [Double]) ?? []
        guard bbox.count == 4 else { return [] }
        let minZ = area["minZoom"] as? Int ?? 0, maxZ = area["maxZoom"] as? Int ?? Self.vectorMaxZoom
        let demZ = area["demZoom"] as? Int ?? Self.demMaxZoom
        let v = Tile.list(west: bbox[0], south: bbox[1], east: bbox[2], north: bbox[3], minZoom: minZ, maxZoom: maxZ)
            .map { "vector/\($0.z)/\($0.x)/\($0.y).pbf" }
        let d = Tile.list(west: bbox[0], south: bbox[1], east: bbox[2], north: bbox[3], minZoom: 0, maxZoom: demZ)
            .map { "dem/\($0.z)/\($0.x)/\($0.y).png" }
        let satZ = area["satZoom"] as? Int ?? 0
        let s = satZ > 0
            ? Tile.list(west: bbox[0], south: bbox[1], east: bbox[2], north: bbox[3], minZoom: 0, maxZoom: satZ)
                .map { "sat/\($0.z)/\($0.x)/\($0.y).jpg" }
            : []
        return v + d + s
    }

    private func update(_ id: String, _ change: (inout [String: Any]) -> Void) {
        guard let i = areas.firstIndex(where: { $0["id"] as? String == id }) else { return }
        change(&areas[i])
    }

    private func saveAreas() {
        if let data = try? JSONSerialization.data(withJSONObject: areas) { try? data.write(to: areasFile, options: .atomic) }
    }

    // ---------- Estilo, íconos y letras ----------
    private func fetch(_ url: URL, timeout: Double = 20) -> Data? {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let sem = DispatchSemaphore(value: 0)
        var out: Data?
        session.dataTask(with: req) { data, resp, _ in
            if (resp as? HTTPURLResponse)?.statusCode == 200 { out = data }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + timeout + 1)
        return out
    }

    private func config() -> [String: Any] {
        guard let data = try? Data(contentsOf: configFile) else { return [:] }
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
    }

    private func saveConfig(_ c: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: c) { try? data.write(to: configFile, options: .atomic) }
    }

    // Dirección de los pedazos vectoriales (OpenFreeMap la cambia con cada
    // versión del mapa; se lee de su TileJSON y se guarda).
    func vectorTemplate() -> String? {
        if let t = config()["vectorTemplate"] as? String { refreshTemplateLater(); return t }
        return refreshTemplate()
    }

    private var refreshedThisRun = false
    private func refreshTemplateLater() {
        guard !refreshedThisRun else { return }
        refreshedThisRun = true
        DispatchQueue.global(qos: .background).async { _ = self.refreshTemplate() }
    }

    @discardableResult
    private func refreshTemplate() -> String? {
        guard let data = fetch(Self.tileJSONURL),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tiles = json["tiles"] as? [String], let t = tiles.first,
              t.hasPrefix("https://tiles.openfreemap.org/") else { return nil }
        var c = config()
        c["vectorTemplate"] = t
        if let a = json["attribution"] as? String { c["attribution"] = a }
        saveConfig(c)
        return t
    }

    // Baja el estilo "liberty" y lo cambia para que todo salga de
    // gymtrack://app/offline/... Devuelve el estilo listo, o nil sin señal.
    @discardableResult
    func prepareStyle() -> Data? {
        let localStyle = styleDir.appendingPathComponent("style.json")
        if let data = try? Data(contentsOf: localStyle) { return data }
        guard let raw = fetch(Self.styleURL),
              var style = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] else { return nil }
        try? FileManager.default.createDirectory(at: styleDir, withIntermediateDirectories: true)
        var c = config()

        if var sources = style["sources"] as? [String: Any], var omt = sources["openmaptiles"] as? [String: Any] {
            omt.removeValue(forKey: "url")
            omt["tiles"] = ["gymtrack://app/offline/vector/{z}/{x}/{y}.pbf"]
            omt["minzoom"] = 0
            omt["maxzoom"] = Self.vectorMaxZoom
            omt["attribution"] = (c["attribution"] as? String) ?? "OpenFreeMap © OpenMapTiles Data from OpenStreetMap"
            sources["openmaptiles"] = omt
            style["sources"] = sources
        }
        // Íconos (sprite)
        if let sprite = style["sprite"] as? String, sprite.hasPrefix("https://tiles.openfreemap.org/") {
            c["spriteBase"] = sprite
            for suffix in [".json", ".png", "@2x.json", "@2x.png"] {
                if let url = URL(string: sprite + suffix), let data = fetch(url) {
                    try? data.write(to: styleDir.appendingPathComponent("sprite" + suffix), options: .atomic)
                }
            }
            style["sprite"] = "gymtrack://app/offline/sprite/sprite"
        }
        // Letras (glyphs)
        if let glyphs = style["glyphs"] as? String, glyphs.hasPrefix("https://tiles.openfreemap.org/") {
            c["glyphsTemplate"] = glyphs
            for font in fontStacks(in: style) {
                for range in Self.glyphRanges {
                    let urlString = glyphs.replacingOccurrences(of: "{fontstack}", with: font.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? font)
                        .replacingOccurrences(of: "{range}", with: range)
                    if let url = URL(string: urlString), let data = fetch(url) {
                        let file = glyphFile(font: font, range: range)
                        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try? data.write(to: file, options: .atomic)
                    }
                }
            }
            style["glyphs"] = "gymtrack://app/offline/fonts/{fontstack}/{range}.pbf"
        }
        saveConfig(c)
        guard let out = try? JSONSerialization.data(withJSONObject: style) else { return nil }
        try? out.write(to: localStyle, options: .atomic)
        return out
    }

    func glyphFile(font: String, range: String) -> URL {
        let safeFont = font.replacingOccurrences(of: "/", with: "_")
        return styleDir.appendingPathComponent("fonts/\(safeFont)/\(range).pbf")
    }

    func spriteFile(name: String) -> URL? {
        let allowed = ["sprite.json", "sprite.png", "sprite@2x.json", "sprite@2x.png"]
        return allowed.contains(name) ? styleDir.appendingPathComponent(name) : nil
    }

    // Dirección de internet para algo que no está guardado (o nil).
    func upstream(for path: [String]) -> URL? {
        let c = config()
        guard let kind = path.first else { return nil }
        switch kind {
        case "vector", "dem", "sat":
            guard path.count == 4, let z = Int(path[1]), let x = Int(path[2]),
                  let y = Int(path[3].split(separator: ".").first ?? "") else { return nil }
            let template: String?
            if kind == "vector" { template = (c["vectorTemplate"] as? String) ?? vectorTemplate() }
            else if kind == "dem" { template = Self.demTemplate }
            else { template = z <= Self.satMaxZoom ? Self.satTemplate : nil }
            guard let template else { return nil }
            return URL(string: template.replacingOccurrences(of: "{z}", with: "\(z)")
                .replacingOccurrences(of: "{x}", with: "\(x)").replacingOccurrences(of: "{y}", with: "\(y)"))
        case "sprite":
            guard path.count == 2, let base = c["spriteBase"] as? String,
                  path[1].hasPrefix("sprite") else { return nil }
            return URL(string: base + path[1].dropFirst("sprite".count))
        case "fonts":
            guard path.count == 3, let t = c["glyphsTemplate"] as? String else { return nil }
            let font = path[1].addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path[1]
            let range = String(path[2].split(separator: ".").first ?? "")
            return URL(string: t.replacingOccurrences(of: "{fontstack}", with: font).replacingOccurrences(of: "{range}", with: range))
        default:
            return nil
        }
    }

    private func fontStacks(in style: [String: Any]) -> Set<String> {
        var out: Set<String> = []
        for layer in style["layers"] as? [[String: Any]] ?? [] {
            if let layout = layer["layout"] as? [String: Any], let fonts = layout["text-font"] as? [Any] {
                for f in fonts { if let s = f as? String, !s.hasPrefix("literal") { out.insert(s) } }
            }
        }
        if out.isEmpty { out = ["Noto Sans Regular", "Noto Sans Bold", "Noto Sans Italic"] }
        return out
    }
}
