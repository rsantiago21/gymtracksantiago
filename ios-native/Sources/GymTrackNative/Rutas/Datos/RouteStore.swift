// Las rutas guardadas: primero en el teléfono, después en la cuenta (tabla
// routes y carpeta "rutas" de Supabase, las mismas que usa la web).
//  - rutas/<usuario>/lista.json  lo que muestra la lista (línea simplificada)
//  - rutas/<usuario>/<id>.json   la ruta completa
//  - rutas/<usuario>/fotos/      fotos de los puntos y de la galería
import Foundation
import GymTrackCore
import Network
import UIKit

@MainActor
final class RouteStore: ObservableObject {
    static let shared = RouteStore()
    @Published private(set) var items: [RouteItem] = []
    // Aviso de la copia a la cuenta (falta la tabla, sin conexión...).
    @Published private(set) var note: String?
    private(set) var missingTable = false

    private struct Index: Codable {
        struct Gone: Codable { var id: String; var paths: [String]; var row: Bool }
        var items: [RouteItem] = []
        var gone: [Gone] = []                   // borrado acá y todavía no en la cuenta
    }
    private var user: String?, gone: [Index.Gone] = []
    private var syncing = false, again = false
    private var delayed: [String: Task<Void, Never>] = [:]
    private let api = SupabaseAPI.shared
    private let monitor = NWPathMonitor()
    private var online = true

    private init() {
        // Al volver la señal sube lo que quedó pendiente.
        monitor.pathUpdateHandler = { [weak self] p in
            let ok = p.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let back = ok && !self.online
                self.online = ok
                if back { await self.catchUp() }
            }
        }
        monitor.start(queue: .global(qos: .utility))
    }
    // Sube lo pendiente, si hay algo.
    func catchUp() async {
        open()
        guard !gone.isEmpty || items.contains(where: { !$0.route.synced && !$0.route.light }) else { return }
        await sync()
    }

    // ---------- Archivos ----------
    private var dir: String { "rutas/\(user ?? "local")" }
    private func file(_ id: String) -> String { "\(dir)/\(id).json" }
    private func photoURL(_ id: String) -> URL { Disk.folder("\(dir)/fotos").appendingPathComponent("\(id).jpg") }
    private func saveIndex() { if user != nil { Disk.write(Index(items: items, gone: gone), "\(dir)/lista.json") } }

    // Carga las rutas de la cuenta que está abierta.
    func open() {
        let now = Demo.on ? "demo" : Store.shared.userId
        guard now != user else { return }
        user = now; note = nil; missingTable = false
        _ = Disk.folder(dir)
        let i = Disk.read(Index.self, "\(dir)/lista.json") ?? Index()
        items = i.items; gone = i.gone
        if user != nil { recover() }
        items.sort { $0.sortKey > $1.sortKey }
        if Demo.on { items = RutaPrueba.items() }
    }

    // Rutas guardadas que no están en la lista (la app se cerró justo antes de anotarlas).
    private func recover() {
        let known = Set(items.map(\.id) + gone.map(\.id))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Disk.folder(dir).path)) ?? []
        for f in files where f.hasSuffix(".json") && f != "lista.json" {
            let id = String(f.dropLast(5))
            guard !known.contains(id), let r = Disk.read(Route.self, file(id)), r.id == id else { continue }
            items.append(RouteItem(r))
        }
    }

    // Sin el archivo queda la línea simplificada, y nunca se sube como si fuera la completa.
    func full(_ id: String) -> Route? {
        if let r = Disk.read(Route.self, file(id)) { return r }
        guard var r = items.first(where: { $0.id == id })?.route else { return nil }
        r.light = true
        return r
    }
    // La ruta completa; si todavía no está en el teléfono, la baja de la cuenta.
    func load(_ id: String) async -> Route? {
        guard let r = full(id) else { return nil }
        guard r.light, let uid = user, !Demo.on else { return r }
        do {
            let data = try await api.download(bucket: "rutas", path: RouteCloud.gpxPath(uid, id))
            let f = try await Task.detached { try RouteFiles.read(data: data, name: "ruta.gpx") }.value
            guard user == uid, let now = full(id), now.light else { return full(id) }
            let whole = RouteCloud.full(now, file: f)
            write(whole, remoteAt: items.first { $0.id == id }?.remoteAt)
            return whole
        } catch { explain(error); return r }
    }

    @discardableResult
    private func write(_ r: Route, remoteAt: Double? = nil) -> Bool {
        Disk.write(r, file(r.id))
        guard FileManager.default.fileExists(atPath: Disk.dir.appendingPathComponent(file(r.id)).path) else { return false }
        let i = RouteItem(r, remoteAt: remoteAt ?? items.first { $0.id == r.id }?.remoteAt)
        if let k = items.firstIndex(where: { $0.id == r.id }) { items[k] = i } else { items.append(i) }
        items.sort { $0.sortKey > $1.sortKey }
        saveIndex()
        return true
    }

    // Guarda en el teléfono y un momento después en la cuenta (varios toques
    // seguidos suben una sola vez). false: no se pudo escribir en el teléfono.
    @discardableResult
    func save(_ r: Route, soon: Bool = false) -> Bool {
        guard !r.demo else { return false }
        open()
        var r = r; r.synced = false
        // La pantalla no se entera de qué fotos ya subieron: no se suben otra vez.
        if let old = Disk.read(Route.self, file(r.id)) {
            let up = Set(old.waypoints.filter { $0.photo && $0.photoSynced }.map(\.id) + old.photos.filter(\.photoSynced).map(\.id))
            for k in r.waypoints.indices where r.waypoints[k].photo && up.contains(r.waypoints[k].id) { r.waypoints[k].photoSynced = true }
            for k in r.photos.indices where up.contains(r.photos[k].id) { r.photos[k].photoSynced = true }
        }
        guard write(r) else { return false }
        guard !Demo.on else { return true }
        delayed[r.id]?.cancel()
        delayed[r.id] = Task { [weak self] in
            if !soon { try? await Task.sleep(nanoseconds: 900_000_000) }
            guard !Task.isCancelled else { return }
            self?.delayed[r.id] = nil
            await self?.sync()
        }
        return true
    }
    func delete(_ r: Route) {
        delayed[r.id]?.cancel(); delayed[r.id] = nil
        items.removeAll { $0.id == r.id }
        Disk.remove(file(r.id))
        let photos = r.waypoints.filter(\.photo).map(\.id) + r.photos.map(\.id)
        photos.forEach { try? FileManager.default.removeItem(at: photoURL($0)) }
        if let uid = user { gone.append(.init(id: r.id, paths: [RouteCloud.gpxPath(uid, r.id)] + photos.map { RouteCloud.photoPath(uid, r.id, $0) }, row: true)) }
        saveIndex()
        Task { await sync() }
    }

    // ---------- Fotos ----------
    // Se guardan achicadas: 1600 px de lado como máximo.
    @discardableResult
    func savePhoto(_ img: UIImage, id: String) -> Bool {
        open()
        let k = min(1, 1600 / max(img.size.width * img.scale, img.size.height * img.scale, 1))
        let size = CGSize(width: (img.size.width * img.scale * k).rounded(), height: (img.size.height * img.scale * k).rounded())
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        let data = UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: 0.8) { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        return (try? data.write(to: photoURL(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
    func photo(_ r: Route, _ id: String) async -> UIImage? {
        open()
        let url = photoURL(id)
        if let i = await Task.detached(operation: { UIImage(contentsOfFile: url.path)?.preparingForDisplay() }).value { return i }
        guard let uid = user, !Demo.on, !r.demo else { return nil }
        guard let d = try? await api.download(bucket: "rutas", path: RouteCloud.photoPath(uid, r.id, id)), let i = UIImage(data: d) else { return nil }
        try? d.write(to: url, options: .atomic)
        return i
    }
    func dropPhotos(_ ids: [String]) { ids.forEach { try? FileManager.default.removeItem(at: photoURL($0)) } }
    // Quita una foto de una ruta ya guardada, acá y en la cuenta.
    func removePhoto(_ id: String, from r: Route) {
        dropPhotos([id])
        if let uid = user { gone.append(.init(id: id, paths: [RouteCloud.photoPath(uid, r.id, id)], row: false)); saveIndex() }
    }

    // ---------- Cuenta ----------
    func sync() async {
        open()
        guard let uid = user, !Demo.on, Store.shared.userId == uid else { return }
        if syncing { again = true; return }
        syncing = true
        // Que termine de subir aunque se salga de la app.
        var token = UIBackgroundTaskIdentifier.invalid
        token = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(token) }
        defer { syncing = false; UIApplication.shared.endBackgroundTask(token) }
        repeat {
            again = false
            // Si una falla por algo suyo, las demás siguen; sin conexión, se corta.
            var problem: Error?
            func attempt(_ work: () async throws -> Void) async -> Bool {
                do { try await work() } catch { problem = problem ?? error; if error is URLError { return false } }
                return user == uid
            }
            // Pregunta chica primero: sin la tabla no se gastan datos subiendo archivos.
            _ = await attempt { _ = try await api.selectJSON("routes", query: [URLQueryItem(name: "select", value: "id"), URLQueryItem(name: "limit", value: "1")]) }
            guard user == uid else { return }
            if let problem { explain(problem); return }
            for g in gone {
                guard await attempt({
                    try await api.remove(bucket: "rutas", paths: g.paths)
                    if g.row { try await api.delete("routes", query: [URLQueryItem(name: "id", value: "eq.\(g.id)")]) }
                    if user == uid { gone.removeAll { $0.id == g.id }; saveIndex() }
                }) else { break }
            }
            for i in items where !i.route.synced && !i.route.light && !blocked(problem) {
                guard await attempt({ try await push(i.id, uid) }) else { break }
            }
            guard user == uid else { return }
            if !blocked(problem) { _ = await attempt { try await pull(uid) } }
            guard user == uid else { return }
            if let problem { explain(problem); return }
            note = nil; missingTable = false
        } while again
    }
    // Con esto fallan todas igual: no se sigue probando una por una.
    private func blocked(_ e: Error?) -> Bool {
        guard let e else { return false }
        return e is URLError || RouteCloud.isMissing(e.localizedDescription)
    }
    private func push(_ id: String, _ uid: String) async throws {
        guard let r = Disk.read(Route.self, file(id)), !r.light else { return }      // nunca la línea simplificada
        let gpx = await Task.detached { Data(RouteFiles.gpx(r, photos: true).utf8) }.value
        try await api.upload(bucket: "rutas", path: RouteCloud.gpxPath(uid, id), data: gpx, contentType: "application/gpx+xml")
        var sent: Set<String> = []
        for p in r.waypoints.filter({ $0.photo && !$0.photoSynced }).map(\.id) + r.photos.filter({ !$0.photoSynced }).map(\.id) {
            guard let d = try? Data(contentsOf: photoURL(p)) else { continue }
            try await api.upload(bucket: "rutas", path: RouteCloud.photoPath(uid, id, p), data: d, contentType: "image/jpeg")
            sent.insert(p)
        }
        let now = (Date().timeIntervalSince1970 * 1000).rounded()
        try await api.upsertJSON("routes", row: RouteCloud.row(r, uid: uid, now: now))
        // Si mientras subía se cambió o se borró, eso manda.
        guard user == uid, items.contains(where: { $0.id == id }), var last = full(id) else { return }
        for k in last.waypoints.indices where sent.contains(last.waypoints[k].id) { last.waypoints[k].photoSynced = true }
        for k in last.photos.indices where sent.contains(last.photos[k].id) { last.photos[k].photoSynced = true }
        func content(_ r: Route) -> Route { var r = r; r.synced = false; for k in r.waypoints.indices { r.waypoints[k].photoSynced = false }; for k in r.photos.indices { r.photos[k].photoSynced = false }; return r }
        last.synced = content(last) == content(r)
        if !last.synced { again = true }
        write(last, remoteAt: now)
    }
    // Trae lo que se grabó o cambió en otro lado (por ejemplo, en la web).
    private func pull(_ uid: String) async throws {
        let rows = try await api.selectJSON("routes", query: [URLQueryItem(name: "select", value: "*"), URLQueryItem(name: "order", value: "started_at.desc")])
        guard user == uid else { return }
        for j in rows.array ?? [] {
            guard let r = RouteCloud.light(j), !gone.contains(where: { $0.id == r.id }) else { continue }
            let at = RouteCloud.updatedAt(j)
            if let have = items.first(where: { $0.id == r.id }) {
                // Ya está: solo se cambia si no hay nada sin subir y la cuenta es más nueva.
                guard have.route.synced, let at, at > (have.remoteAt ?? .infinity) + 1000 else {
                    if have.remoteAt == nil, have.route.synced, let k = items.firstIndex(where: { $0.id == r.id }) { items[k].remoteAt = at }
                    continue
                }
            }
            write(r, remoteAt: at)
        }
        saveIndex()
    }

    private func explain(_ e: Error) {
        let text = e.localizedDescription
        if RouteCloud.isMissing(text) { missingTable = true; note = RouteCloud.missing }
        else if e is URLError || !RutasMapa.shared.online { note = RouteCloud.offline }
        else if e is CancellationError { return }
        else { note = "No se pudo copiar a tu cuenta: \(text)" }
    }
}

// Rutas inventadas para las fotos del iPhone simulado.
@MainActor
private enum RutaPrueba {
    static func items() -> [RouteItem] {
        let day = 86_400_000.0, now = Date().timeIntervalSince1970 * 1000
        func moved(_ n: Int, _ name: String, _ sport: Sport, _ dLat: Double, _ dLon: Double, imported: Bool) -> Route {
            var r = DemoRoutes.colors
            r.id = "00000000-0000-0000-0000-00000000000\(n)"; r.name = name; r.sport = sport; r.source = imported ? .imported : .recorded
            let shift = now - Double(n) * 6 * day - (r.startedAt ?? now)
            r.startedAt = r.startedAt.map { $0 + shift }
            r.segments = r.segments.map { $0.map { GeoPoint($0.lat + dLat, $0.lon + dLon, $0.ele, $0.time.map { $0 + shift }) } }
            r.waypoints = r.waypoints.map { var w = $0; w.lat += dLat; w.lon += dLon; w.photo = false; w.sample = nil; return w }
            r.synced = n != 1
            return r
        }
        return [moved(1, "Senderismo 24 dic", .senderismo, 0, 0, imported: false), moved(2, "Vuelta a la laguna", .bici, 0.02, 0.03, imported: false),
                moved(3, "Cerro de la Muerte", .senderismo, -0.03, 0.02, imported: true)].map { RouteItem($0) }
    }
}
