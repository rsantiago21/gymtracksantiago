// Zonas del mapa bajadas para usar sin señal.
import Foundation
import GymTrackCore
import UIKit

@MainActor
final class ZonasMapa: ObservableObject {
    static let shared = ZonasMapa()
    private static let file = "mapas.json"
    @Published private(set) var areas: [MapArea] = Disk.read([MapArea].self, ZonasMapa.file) ?? []
    private var jobs: [String: Task<Void, Never>] = [:]

    private init() {
        // Si la app se cerró bajando, queda en pausa para seguir después.
        for i in areas.indices where areas[i].status == .downloading { areas[i].status = .paused }
    }
    var hasSatellite: Bool { areas.contains { $0.satellite } }

    func start(_ a: MapArea) {
        guard jobs[a.id] == nil else { return }
        if let i = areas.firstIndex(where: { $0.id == a.id }) {
            // Otra vez la misma zona, quizás con otro margen.
            let old = areas[i]
            areas[i] = a; areas[i].createdAt = old.createdAt; areas[i].bytes = 0
            if old.box != a.box || old.satellite != a.satellite { remove(files: old, except: areas) }
        } else { areas.insert(a, at: 0) }
        change(a.id) { $0.status = .downloading; $0.error = nil; $0.done = 0; $0.failed = 0 }
        run(a.id)
    }
    func resume(_ id: String) { if let a = areas.first(where: { $0.id == id }) { start(a) } }
    func pause(_ id: String) { jobs[id]?.cancel(); jobs[id] = nil; change(id) { $0.status = .paused } }
    func delete(_ id: String) {
        jobs[id]?.cancel(); jobs[id] = nil
        guard let i = areas.firstIndex(where: { $0.id == id }) else { return }
        let a = areas.remove(at: i)
        save(); remove(files: a, except: areas)
    }

    private func change(_ id: String, _ f: (inout MapArea) -> Void) {
        guard let i = areas.firstIndex(where: { $0.id == id }) else { return }
        f(&areas[i]); save()
    }
    private func save() { if !Demo.on { Disk.write(areas, Self.file) } }

    // Borra los pedazos que ninguna otra zona usa.
    private func remove(files a: MapArea, except others: [MapArea]) {
        Task.detached(priority: .utility) {
            func keys(_ a: MapArea) -> [URL] {
                a.vector.map { MapTiles.file(.vector, $0) } + a.dem.map { MapTiles.file(.dem, $0) } + a.sat.map { MapTiles.file(.sat, $0) }
            }
            let keep = Set(others.flatMap(keys))
            for f in keys(a) where !keep.contains(f) { try? FileManager.default.removeItem(at: f) }
        }
    }

    // ---------- Descarga ----------
    private struct Progress: Sendable { var done = 0, failed = 0, bytes = 0, full = false }
    private func run(_ id: String) {
        guard let a = areas.first(where: { $0.id == id }) else { return }
        // Sin lugar en el teléfono fallarían todos, gastando los datos igual.
        let need = MapEstimate(a.box, satellite: a.satellite).bytes + 150 << 20
        let free = (try? MapTiles.root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
        if let free, free > 0, free < Int64(need) {
            change(id) { $0.status = .error; $0.error = "No hay espacio en el teléfono para esta zona." }
            return
        }
        let app = UIApplication.shared
        var token = UIBackgroundTaskIdentifier.invalid
        // Al salir de la app iOS da un rato más; si se acaba, queda en pausa.
        token = app.beginBackgroundTask { [weak self] in self?.pause(id); app.endBackgroundTask(token) }
        jobs[id] = Task { [weak self] in
            let end = await Self.fetch(a) { p in self?.show(id, p) }
            app.endBackgroundTask(token)
            guard let self, !Task.isCancelled else { return }
            jobs[id] = nil
            change(id) {
                $0.done = end.done; $0.failed = end.failed; $0.bytes = end.bytes
                if end.full { $0.status = .limit; $0.error = "Se llegó al límite de 50 MB por descarga. Bajá el resto en otra zona." }
                else if end.failed > 0 {
                    $0.status = end.done == 0 ? .error : .partial
                    $0.error = end.done == 0 ? "No se pudo bajar (¿sin señal?)." : "\(end.failed) pedazos no bajaron. Tocá Seguir para completarlos."
                } else { $0.status = .ready; $0.error = nil }
            }
            RutasMapa.shared.reloadOffline()
        }
    }
    private func show(_ id: String, _ p: Progress) {
        guard let i = areas.firstIndex(where: { $0.id == id }), areas[i].status == .downloading else { return }
        areas[i].done = p.done; areas[i].failed = p.failed; areas[i].bytes = p.bytes
    }

    nonisolated private static func fetch(_ a: MapArea, _ report: @escaping @MainActor (Progress) -> Void) async -> Progress {
        let list = a.dem.map { (MapTiles.Kind.dem, $0) } + a.vector.map { (MapTiles.Kind.vector, $0) } + a.sat.map { (MapTiles.Kind.sat, $0) }
        var p = Progress(), next = 0, mapBytes = 0, seen = 0, bad = 0
        await withTaskGroup(of: (MapTiles.Kind, Int, Int?).self) { g in            // tipo, bytes nuevos, tamaño (nil: falló)
            func add() {
                while next < list.count {
                    let (k, t) = list[next]; next += 1
                    if p.full && k != .sat { continue }                              // el tope es solo del mapa de OpenFreeMap
                    g.addTask { let r = await one(k, t); return (k, r.new, r.size) }
                    return
                }
            }
            for _ in 0..<4 { add() }                                                  // máximo 4 a la vez
            while let (k, new, size) = await g.next() {
                if Task.isCancelled { g.cancelAll(); return }
                if let size { p.done += 1; p.bytes += size; bad = 0 } else { p.failed += 1; bad += 1 }
                // Muchos seguidos sin bajar: no hay señal. El resto queda para Seguir.
                if bad >= 40, next < list.count { p.failed += list.count - next; next = list.count }
                if k != .sat { mapBytes += new; if mapBytes > MapArea.maxBytes { p.full = true } }
                seen += 1
                if seen % 10 == 0 { await report(p) }
                add()
            }
        }
        return p
    }
    nonisolated private static func one(_ k: MapTiles.Kind, _ t: TileId) async -> (new: Int, size: Int?) {
        let f = MapTiles.file(k, t)
        if let d = MapTiles.local(k, t) { return (0, d.count) }
        for i in 0..<2 {
            if Task.isCancelled { return (0, nil) }
            switch await MapTiles.download(k, t) {
            case .none: return (0, 0)
            case .data(let d):
                try? FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
                do { try d.write(to: f, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]); return (d.count, d.count) } catch { return (0, nil) }
            case .failed: if i == 0 { try? await Task.sleep(nanoseconds: 700_000_000) }
            }
        }
        return (0, nil)
    }
}
