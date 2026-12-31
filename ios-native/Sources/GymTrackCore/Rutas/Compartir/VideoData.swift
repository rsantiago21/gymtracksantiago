// Qué datos muestra el video de una ruta. Él los elige de una lista y solo se
// ofrecen los que esa ruta tiene. Lo mismo que share-data.js en la web.
import Foundation

public enum VideoDatum: String, CaseIterable, Sendable, Identifiable {
    case dist, up, time, speed, height, top, profile, name, sub, places
    public var id: String { rawValue }
    // Los que van como número debajo del mapa, en este orden.
    public static let numbers: [VideoDatum] = [.dist, .up, .time, .speed, .height, .top]
    // Marcados al principio: los que cada video mostraba antes de la lista.
    public static func initial(drone: Bool) -> Set<VideoDatum> {
        let all: Set<VideoDatum> = [.dist, .up, .time, .profile, .name, .sub, .places]
        return drone ? all.union([.speed, .height]) : all
    }
    public static func text(_ s: Set<VideoDatum>) -> String { allCases.filter(s.contains).map(\.rawValue).joined(separator: ",") }
    public static func parse(_ t: String) -> Set<VideoDatum> { Set(t.split(separator: ",").compactMap { VideoDatum(rawValue: String($0)) }) }

    // Cuántos números van en cada fila: hasta tres por fila, dos filas como mucho.
    public static func rows(_ n: Int) -> [Int] { n < 1 ? [] : n <= 3 ? [n] : n == 4 ? [2, 2] : [3, n - 3] }
}

extension ShareScene {
    // Los que esta ruta tiene. places: trae fotos o puntos sobre la línea.
    public func available(places: Bool) -> [VideoDatum] {
        VideoDatum.allCases.filter {
            switch $0 {
            case .dist, .name, .sub: return true
            case .up: return up != nil
            case .time: return time != nil
            case .speed: return pace != nil
            case .height, .profile: return profile != nil
            case .top: return top != nil
            case .places: return places
            }
        }
    }
    public func title(_ k: VideoDatum) -> String {
        switch k {
        case .dist: return "Distancia"
        case .up: return "Subida"
        case .time: return "Tiempo"
        case .speed: return pace?.label ?? "Velocidad"
        case .height: return "Altura en cada punto"
        case .top: return "Altura máxima"
        case .profile: return "Perfil de altura"
        case .name: return "Nombre de la ruta"
        case .sub: return date.isEmpty ? "Deporte" : "Deporte y fecha"
        case .places: return "Fotos y puntos"
        }
    }
    // Los números elegidos cuando el punto va por la parte p (0 a 1). Suben con
    // él y terminan justo en los de la ruta.
    public func cells(_ p: Double, _ on: Set<VideoDatum>) -> [ShareCell] {
        let head = at(total * p), all = counters(p, head)
        func counter(_ c: ShareCell?) -> ShareCell? { c.flatMap { k in all.first { $0.label == k.label } } }
        return VideoDatum.numbers.filter(on.contains).compactMap { k in
            switch k {
            case .dist: return counter(dist)
            case .up: return counter(up)
            case .time: return counter(time)
            case .speed:
                guard let pace else { return nil }
                guard p < 1, let v = speed(at: head.d) else { return pace }
                return ShareCell(pace.label, RouteFormat.paceOrSpeed(distance: v * 1000, seconds: 1000, pace: usesPace))
            case .height: return elevation(at: head.d).map { ShareCell("Altura", RouteFormat.meters($0)) }
            case .top:
                guard let top, p < 1, let max = stats.maxEle, head.index < highest.count, let seen = highest[head.index] else { return top }
                return ShareCell(top.label, RouteFormat.meters(Swift.min(seen, max)))
            default: return nil
            }
        }
    }
}

// ---------- El último pedazo de la línea ----------
// El mapa de Apple redibuja la línea a su ritmo y a veces queda atrás del
// punto. Ese pedazo final lo dibuja la app junto con el punto.
extension ShareScene {
    public struct TrailPoint: Sendable, Equatable { public var lat: Double, lon: Double, d: Double }
    // La línea entre dos distancias, cortada donde hubo una pausa.
    public func trail(_ from: Double, _ to: Double) -> [[TrailPoint]] {
        let a = max(0, min(from, to)), b = min(total, max(from, to))
        func place(_ x: Double, _ y: Double, _ d: Double) -> TrailPoint {
            TrailPoint(lat: atan(sinh(.pi * (1 - 2 * y))) * 180 / .pi, lon: x * 360 - 180, d: d)
        }
        guard b > a else { return [] }
        let h0 = at(a), h1 = at(b)
        var out: [[TrailPoint]] = [], run = [place(h0.x, h0.y, a)]
        for i in (h0.index + 1)..<max(h0.index + 1, h1.index + 1) {
            let q = path[i]
            if q.gap { if run.count > 1 { out.append(run) }; run = [] }
            if q.d >= a { run.append(place(q.x, q.y, q.d)) }
        }
        if let l = run.last, l.d < b { run.append(place(h1.x, h1.y, b)) }
        if run.count > 1 { out.append(run) }
        return out
    }
    // Entre valores conocidos a ciertas distancias (ordenadas), el de en medio.
    public static func blend(_ known: [(d: Double, x: Double, y: Double)], at d: Double) -> (x: Double, y: Double)? {
        guard let first = known.first, let last = known.last else { return nil }
        if d <= first.d { return (first.x, first.y) }
        if d >= last.d { return (last.x, last.y) }
        let j = known.firstIndex { $0.d >= d }!, p = known[j - 1], q = known[j]
        let f = q.d > p.d ? (d - p.d) / (q.d - p.d) : 1
        return (p.x + (q.x - p.x) * f, p.y + (q.y - p.y) * f)
    }
}
