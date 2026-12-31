// Rutas de prueba y fotos, para la lista de Rutas y para Compartir.
import GymTrackCore
import UIKit

@MainActor
enum RutaDemo {
    static var route: Route { DemoRoutes.colors }
    // "Prueba con fotos": sale de la ruta que él importó, si la tiene.
    static func withPhotos(_ routes: [Route]) -> Route? { DemoRoutes.photosBase(routes).flatMap(DemoRoutes.withPhotos) }

    // Una carrera ya guardada, en pista o con series, para las fotos del iPhone simulado.
    static func carrera(series: Bool) -> Route {
        var e = RunEngine(workout: series ? RunWorkouts.find("8x400", .null) : nil, track: series ? nil : 400), d = 0.0
        _ = e.start()
        let secs = series ? 2360 : 1290, now = Date().timeIntervalSince1970 * 1000, start = now - Double(secs) * 1000
        for s in 1...secs {
            let k = e.step?.kind
            d += k == .rest ? 0.4 : k == .warm || k == .cool ? 2.6 : 3.9 + 0.35 * sin(Double(s) / 70)
            _ = e.update(elapsed: Double(s), raw: d)
            if e.track != nil, e.sinceMark >= 400 { _ = e.lap(at: Double(s)) }
        }
        let rec = e.finish(at: Double(secs)), p = DemoRoutes.colors.segments[0]
        let line = series ? p.enumerated().map { GeoPoint($1.lat, $1.lon, $1.ele, start + Double($0) * Double(secs) * 1000 / Double(p.count)) } : [GeoPoint(p[0].lat, p[0].lon, nil, start), GeoPoint(p[0].lat, p[0].lon, nil, now)]
        var r = Route(id: "00000000-0000-0000-0000-0000000000c\(series ? 1 : 2)", name: series ? "Series en el parque" : "Pista del TEC", sport: .correr, source: .recorded, startedAt: start, createdAt: now, segments: [line],
                      stats: RouteStats(distance: rec.distance, movingTime: rec.movingTime, totalTime: Double(secs)))
        r.run = rec
        return r
    }

    // Se pueden quitar de la lista y volver a mostrar.
    private static func key(_ id: String) -> String { id == DemoRoutes.photosId ? "gymtrack_rutas_prueba_fotos_oculta" : "gymtrack_rutas_prueba_oculta" }
    static func visible(_ id: String = DemoRoutes.colorsId) -> Bool { !Local.bool(key(id), false) }
    static func setVisible(_ on: Bool, _ id: String = DemoRoutes.colorsId) { Local.d.set(!on, forKey: key(id)) }
}

// Lo que Compartir necesita del resto de Rutas. La pantalla de Rutas lo pone
// una vez al abrir la app.
@MainActor
enum RutaFuentes {
    // Foto guardada de un punto o de la galería, por su id.
    static var photo: (Route, String) async -> UIImage? = { _, _ in nil }
    // Pedazo del satélite bajado para usar sin señal (zoom, x, y).
    nonisolated(unsafe) static var satTile: (@Sendable (Int, Int, Int) -> Data?)?
    // Ritmo (min/km) o velocidad, según lo que él eligió para ese deporte.
    static var usesPace: (Sport) -> Bool = { $0.pace }

    static func image(_ route: Route, _ id: String) async -> UIImage? {
        if let n = route.waypoints.first(where: { $0.id == id })?.sample {
            return await Task.detached { SamplePhoto.image(n) }.value
        }
        return await photo(route, id)
    }
}
