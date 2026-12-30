// Fotos de una ruta en el orden del recorrido, como js/features/rutas/photos.js.
import Foundation

public struct RouteShot: Identifiable, Hashable, Sendable {
    public var id: String, label: String, time: Double?
    public var own: Bool                    // agregada de la galería (no de un punto)
    public var at: Double?                  // metros desde el inicio, si tiene lugar
    public var onMap: Bool { at != nil }
}
public enum RoutePhotos {
    public static let near = 200.0

    // Primero las que tienen lugar, según el recorrido; después las demás, por hora.
    public static func list(_ r: Route) -> [RouteShot] {
        func at(_ lat: Double?, _ lon: Double?) -> Double? {
            guard let lat, let lon else { return nil }
            return Geo.nearest(r.segments, lat: lat, lon: lon)?.at
        }
        let points = r.waypoints.filter(\.photo).map { w in
            RouteShot(id: w.id, label: w.name.isEmpty ? w.type.label : w.name, time: w.time, own: false, at: at(w.lat, w.lon))
        }
        let own = r.photos.map { p -> RouteShot in
            let a = at(p.lat, p.lon)
            return RouteShot(id: p.id, label: a.map { "A \(RouteFormat.km($0)) del inicio" } ?? "", time: p.time, own: true, at: a)
        }
        return (points + own).enumerated().sorted { a, b in
            let x = a.element, y = b.element
            if (x.at ?? .infinity) != (y.at ?? .infinity) { return (x.at ?? .infinity) < (y.at ?? .infinity) }
            if (x.time ?? 0) != (y.time ?? 0) { return (x.time ?? 0) < (y.time ?? 0) }
            return a.offset < b.offset
        }.map(\.element)
    }
    // Una foto nueva: va en el mapa solo si trae su lugar y está cerca de la ruta.
    public static func entry(id: String = UUID().uuidString.lowercased(), lat: Double?, lon: Double?, time: Double?, in segments: [[GeoPoint]]) -> RoutePhoto {
        var p = RoutePhoto(id: id, time: time)
        if let lat, let lon, abs(lat) <= 90, abs(lon) <= 180, lat != 0 || lon != 0, let n = Geo.nearest(segments, lat: lat, lon: lon), n.d <= near {
            p.lat = (lat * 1e6).rounded() / 1e6; p.lon = (lon * 1e6).rounded() / 1e6
        }
        return p
    }
}
