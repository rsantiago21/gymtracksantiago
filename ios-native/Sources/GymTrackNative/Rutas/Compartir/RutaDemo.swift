// Rutas de prueba y fotos, para la lista de Rutas y para Compartir.
import GymTrackCore
import UIKit

@MainActor
enum RutaDemo {
    static var route: Route { DemoRoutes.colors }
    // "Prueba con fotos": sale de la ruta que él importó, si la tiene.
    static func withPhotos(_ routes: [Route]) -> Route? { DemoRoutes.photosBase(routes).flatMap(DemoRoutes.withPhotos) }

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

    // Crédito del satélite escrito en la imagen y el video plano.
    static var showsCredit: () -> Bool = { true }

    static func image(_ route: Route, _ id: String) async -> UIImage? {
        if let n = route.waypoints.first(where: { $0.id == id })?.sample {
            return await Task.detached { SamplePhoto.image(n) }.value
        }
        return await photo(route, id)
    }
}
