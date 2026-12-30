// Seguir una ruta cargada (plan de Rutas, decisión 17).
//
// Con cada lectura del GPS mide qué tan lejos estás de la línea. Si pasás
// de la distancia elegida (25 m) durante el tiempo elegido (10 s), avisa
// con sonido, vibración y una notificación en la pantalla bloqueada, como
// Wikiloc. Al volver a la línea suena un pitido corto. Corre en Swift, así
// funciona con la pantalla apagada.
import Foundation
import AudioToolbox
import CoreLocation

final class RouteFollower {
    static let shared = RouteFollower()

    private(set) var active = false
    private var points: [(lat: Double, lon: Double)] = []
    private var cumulative: [Double] = []          // distancia acumulada a cada punto
    private(set) var thresholdM: Double = 25
    private(set) var seconds: Double = 10
    private var offSince: Date?
    private var alerted = false
    private(set) var distanceToLine: Double?
    private(set) var progressM: Double = 0
    private var alerts = 0

    var totalM: Double { cumulative.last ?? 0 }

    func start(line: [[Double]], thresholdM: Double, seconds: Double) {
        points = line.compactMap { p -> (lat: Double, lon: Double)? in p.count >= 2 ? (lat: p[0], lon: p[1]) : nil }
        cumulative = [0]
        for i in 1..<max(1, points.count) {
            let d = RouteRecorder.dist(points[i - 1].lat, points[i - 1].lon, points[i].lat, points[i].lon)
            cumulative.append(cumulative[i - 1] + d)
        }
        self.thresholdM = min(200, max(10, thresholdM))
        self.seconds = min(120, max(3, seconds))
        offSince = nil
        alerted = false
        distanceToLine = nil
        progressM = 0
        alerts = 0
        active = points.count >= 2
    }

    func stop() {
        active = false
        points = []
        cumulative = []
        Notifications.shared.cancel(group: "ruta-fuera")
    }

    func setLimits(thresholdM: Double?, seconds: Double?) {
        if let t = thresholdM { self.thresholdM = min(200, max(10, t)) }
        if let s = seconds { self.seconds = min(120, max(3, s)) }
    }

    func handle(_ fix: CLLocation) {
        guard active, fix.horizontalAccuracy >= 0, fix.horizontalAccuracy <= RouteRecorder.maxAccuracy else { return }
        let (d, along) = nearest(lat: fix.coordinate.latitude, lon: fix.coordinate.longitude)
        distanceToLine = d
        progressM = along
        // Se descuenta la precisión del GPS para no avisar por una lectura mala.
        let off = d - min(fix.horizontalAccuracy, 15) > thresholdM
        if off {
            if offSince == nil { offSince = fix.timestamp }
            if !alerted, let since = offSince, fix.timestamp.timeIntervalSince(since) >= seconds {
                alerted = true
                alerts += 1
                warnOff(distance: d)
            }
        } else {
            if alerted { warnBack() }
            offSince = nil
            alerted = false
        }
    }

    func status() -> [String: Any] {
        guard active else { return ["active": false] }
        return [
            "active": true,
            "offRoute": alerted,
            "distanceToLine": distanceToLine.map { $0 as Any } ?? NSNull(),
            "progress": progressM,
            "remaining": max(0, totalM - progressM),
            "total": totalM,
            "thresholdM": thresholdM,
            "seconds": seconds,
            "alerts": alerts,
        ]
    }

    // Distancia al tramo más cercano de la línea y cuánto de la ruta va.
    private func nearest(lat: Double, lon: Double) -> (Double, Double) {
        let cosLat = cos(lat * Double.pi / 180)
        func xy(_ la: Double, _ lo: Double) -> (Double, Double) { (lo * 111_320 * cosLat, la * 110_540) }
        let p = xy(lat, lon)
        var best = Double.greatestFiniteMagnitude, bestAlong = 0.0
        for i in 1..<points.count {
            let a = xy(points[i - 1].lat, points[i - 1].lon), b = xy(points[i].lat, points[i].lon)
            let dx = b.0 - a.0, dy = b.1 - a.1
            let len2 = max(dx * dx + dy * dy, 1e-9)
            let t = min(1, max(0, ((p.0 - a.0) * dx + (p.1 - a.1) * dy) / len2))
            let ex = a.0 + t * dx - p.0, ey = a.1 + t * dy - p.1
            let d = sqrt(ex * ex + ey * ey)
            if d < best {
                best = d
                bestAlong = cumulative[i - 1] + t * (cumulative[i] - cumulative[i - 1])
            }
        }
        return (best, bestAlong)
    }

    private func warnOff(distance: Double) {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        CueAudio.shared.playTones([
            CueAudio.Tone(delay: 0, frequency: 660, length: 0.25),
            CueAudio.Tone(delay: 0.35, frequency: 660, length: 0.25),
            CueAudio.Tone(delay: 0.7, frequency: 440, length: 0.45),
        ], volume: 0.5)
        Notifications.shared.schedule(group: "ruta-fuera", items: [[
            "at": (Date().timeIntervalSince1970 + 1) * 1000,
            "title": "Te saliste de la ruta",
            "body": "Estás a \(Int(distance.rounded())) m de la línea.",
            "tag": "ruta",
        ]])
    }

    private func warnBack() {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        CueAudio.shared.playTones([CueAudio.Tone(delay: 0, frequency: 990, length: 0.15)], volume: 0.4)
        Notifications.shared.cancel(group: "ruta-fuera")
    }
}
