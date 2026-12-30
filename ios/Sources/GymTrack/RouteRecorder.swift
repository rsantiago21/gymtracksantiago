// Grabar rutas con el GPS del iPhone, también con la pantalla apagada.
//
// Esto corre en Swift (no en la web) porque iOS detiene la página cuando se
// bloquea la pantalla. La web solo pide los números cada segundo mientras
// está a la vista (acción "routeStatus" del puente).
//
// Reglas de precisión (plan de Rutas, decisiones 8 y 9):
//  - Un punto por segundo, o cada 2 m si vas rápido. Sin suavizar la línea.
//  - Lecturas peores que ±25 m no entran en la línea ni en la distancia.
//  - Saltos imposibles para el deporte (más rápido de lo que se puede ir)
//    se descartan.
//  - Altura: barómetro del iPhone para subida y bajada (exacto al metro),
//    anclado a la altura del GPS, y al terminar se corrige con datos de
//    elevación del mapa (ver Elevation.swift).
import Foundation
import CoreLocation
import CoreMotion
import UIKit

final class RouteRecorder: NSObject, CLLocationManagerDelegate {
    static let shared = RouteRecorder()

    struct Sport {
        let maxSpeed: Double   // m/s creíbles; más que esto es un salto del GPS
        let autoPause: Bool
    }
    static let sports: [String: Sport] = [
        "caminata":   Sport(maxSpeed: 4,  autoPause: false),
        "senderismo": Sport(maxSpeed: 4,  autoPause: false),
        "correr":     Sport(maxSpeed: 9,  autoPause: true),
        "bici":       Sport(maxSpeed: 25, autoPause: true),
    ]

    static let maxAccuracy: Double = 25        // m
    static let minInterval: Double = 1          // s entre puntos
    static let minStepFast: Double = 2          // m: guarda aunque no haya pasado 1 s
    static let minStepSlow: Double = 1          // m: quieto no suma puntos
    static let autoPauseAfter: Double = 10      // s sin moverse

    enum State: String { case idle, recording, paused }

    // Un punto guardado: lat, lon, altura GPS, tiempo, precisión,
    // altura relativa del barómetro y precisión vertical.
    struct Point {
        let lat: Double, lon: Double
        let gpsAlt: Double?
        let time: Date
        let hAcc: Double
        let baro: Double?
        let vAcc: Double?
    }

    private(set) var state: State = .idle
    private var id = UUID().uuidString.lowercased()
    private var sportKey = "senderismo"
    private var autoPauseOn = false
    private var startedAt: Date?
    private var segments: [[Point]] = []
    private var waypoints: [[String: Any]] = []

    private var lastFix: CLLocation?
    private var lastKeptAt: Date?
    private var activeSince: Date?
    private var activeSeconds: Double = 0

    private var distance: Double = 0
    private var moving: Double = 0
    private var climbRef: Double?
    private var gain: Double = 0
    private var loss: Double = 0

    private let manager = CLLocationManager()
    private var backgroundSession: CLBackgroundActivitySession?
    private let altimeter = CMAltimeter()
    private var baroNow: Double?
    private var baroOffsets: [Double] = []     // gpsAlt - baro, para anclar
    private var saveTimer: Timer?
    private var permissionWaiters: [(String) -> Void] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
        NotificationCenter.default.addObserver(self, selector: #selector(saveDraft),
                                               name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(saveDraft),
                                               name: UIApplication.willTerminateNotification, object: nil)
        restoreDraft()
    }

    var hasBarometer: Bool { CMAltimeter.isRelativeAltitudeAvailable() }

    // ---------- Permiso ----------
    func permissionStatus() -> String {
        switch manager.authorizationStatus {
        case .authorizedAlways: return "always"
        case .authorizedWhenInUse: return "whenInUse"
        case .denied: return "denied"
        case .restricted: return "restricted"
        case .notDetermined: return "notDetermined"
        @unknown default: return "unknown"
        }
    }

    func requestPermission(done: @escaping (String) -> Void) {
        if manager.authorizationStatus == .notDetermined {
            permissionWaiters.append(done)
            manager.requestWhenInUseAuthorization()
        } else {
            done(permissionStatus())
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager.authorizationStatus != .notDetermined else { return }
        let status = permissionStatus()
        let waiters = permissionWaiters
        permissionWaiters.removeAll()
        waiters.forEach { $0(status) }
    }

    // ---------- Mirar el GPS sin grabar (para "GPS listo") ----------
    func warmUp() {
        manager.startUpdatingLocation()
    }

    // ---------- Seguir una ruta (con o sin grabar) ----------
    func startFollowing(line: [[Double]], thresholdM: Double, seconds: Double) {
        RouteFollower.shared.start(line: line, thresholdM: thresholdM, seconds: seconds)
        if state == .idle { beginUpdates(recording: false) }
    }

    func stopFollowing() {
        RouteFollower.shared.stop()
        if state == .idle { stopUpdates() }
    }

    // ---------- Grabar ----------
    func start(sport: String, id newId: String?) -> String? {
        if state != .idle { return nil }
        switch manager.authorizationStatus {
        case .denied, .restricted: return "Sin permiso de ubicación. Activalo en Ajustes > GymTrack > Ubicación."
        default: break
        }
        reset()
        if let newId, RouteStore.isSafeId(newId) { id = newId.lowercased() }
        sportKey = Self.sports[sport] != nil ? sport : "senderismo"
        autoPauseOn = Self.sports[sportKey]?.autoPause ?? false
        startedAt = Date()
        state = .recording
        activeSince = Date()
        segments = [[]]
        beginUpdates()
        saveDraft()
        return nil
    }

    func pause() {
        guard state == .recording else { return }
        if let since = activeSince { activeSeconds += Date().timeIntervalSince(since) }
        activeSince = nil
        state = .paused
        saveDraft()
    }

    func resume() {
        guard state == .paused else { return }
        state = .recording
        activeSince = Date()
        lastKeptAt = Date()
        segments.append([])
        climbRef = nil
        beginUpdates()
        saveDraft()
    }

    func setAutoPause(_ on: Bool) { autoPauseOn = on; saveDraft() }

    func addWaypoint(type: String, name: String, desc: String) -> [String: Any]? {
        guard state != .idle, let fix = lastFix else { return nil }
        let wp: [String: Any] = [
            "id": UUID().uuidString.lowercased(),
            "lat": fix.coordinate.latitude,
            "lon": fix.coordinate.longitude,
            "ele": orNull(currentElevation()),
            "time": ms(Date()),
            "type": String(type.prefix(20)),
            "name": String(name.prefix(60)),
            "desc": String(desc.prefix(300)),
            "acc": fix.horizontalAccuracy,
        ]
        waypoints.append(wp)
        saveDraft()
        return wp
    }

    // Termina y devuelve la ruta lista para la web (con la altura corregida
    // por los datos del mapa cuando se pueden bajar a tiempo).
    func stop(name: String?, done: @escaping ([String: Any]?) -> Void) {
        guard state != .idle else { done(nil); return }
        if state == .recording, let since = activeSince { activeSeconds += Date().timeIntervalSince(since) }
        state = .idle
        if !RouteFollower.shared.active { stopUpdates() }
        var route = exportRoute(name: name)
        let segs = route["segments"] as? [[[Any]]] ?? []
        Elevation.correct(segments: segs, timeout: 8) { corrected, offset in
            if let corrected {
                route["segments"] = corrected
                route["eleCorrection"] = offset
            }
            RouteStore.savePending(route)
            RouteStore.clearRecording()
            self.reset()
            done(route)
        }
    }

    func discard() {
        if !RouteFollower.shared.active { stopUpdates() }
        RouteStore.clearRecording()
        reset()
    }

    // ---------- Números en vivo para la web ----------
    // since: cuántos puntos ya tiene la web; se mandan solo los nuevos.
    func status(since: Int) -> [String: Any] {
        var out: [String: Any] = [
            "state": state.rawValue,
            "id": id,
            "sport": sportKey,
            "startedAt": orNull(startedAt.map { ms($0) }),
            "distance": distance,
            "movingTime": moving,
            "totalTime": totalSeconds(),
            "gain": gain,
            "loss": loss,
            "ele": orNull(currentElevation()),
            "autoPause": autoPauseOn,
            "autoPaused": isAutoPaused(),
            "barometer": hasBarometer,
            "permission": permissionStatus(),
            "waypoints": waypoints,
            "follow": RouteFollower.shared.status(),
        ]
        if let fix = lastFix {
            out["last"] = [
                "lat": fix.coordinate.latitude,
                "lon": fix.coordinate.longitude,
                "acc": fix.horizontalAccuracy,
                "speed": orNull(fix.speed >= 0 ? fix.speed : nil),
                "course": orNull(fix.course >= 0 ? fix.course : nil),
                "time": ms(fix.timestamp),
            ] as [String: Any]
        }
        // Puntos nuevos: [tramo, lat, lon]
        var tail: [[Double]] = []
        var index = 0
        for (s, seg) in segments.enumerated() {
            for p in seg {
                if index >= since { tail.append([Double(s), p.lat, p.lon]) }
                index += 1
            }
        }
        out["points"] = index
        out["tail"] = since > index ? [] : tail
        return out
    }

    // ---------- CLLocationManagerDelegate ----------
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for fix in locations { handle(fix) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // El GPS sigue intentando solo; nada que hacer.
    }

    private func handle(_ fix: CLLocation) {
        guard fix.horizontalAccuracy >= 0 else { return }
        lastFix = fix
        RouteFollower.shared.handle(fix)
        // Anclar el barómetro a la altura del GPS con lecturas buenas.
        if let baro = baroNow, fix.verticalAccuracy > 0, fix.verticalAccuracy <= 10 {
            baroOffsets.append(fix.altitude - baro)
            if baroOffsets.count > 60 { baroOffsets.removeFirst() }
        }
        guard state == .recording else { return }
        guard fix.horizontalAccuracy <= Self.maxAccuracy else { return }
        if segments.isEmpty { segments = [[]] }

        let point = Point(
            lat: fix.coordinate.latitude, lon: fix.coordinate.longitude,
            gpsAlt: fix.verticalAccuracy > 0 ? fix.altitude : nil,
            time: fix.timestamp, hAcc: fix.horizontalAccuracy,
            baro: baroNow, vAcc: fix.verticalAccuracy > 0 ? fix.verticalAccuracy : nil
        )
        if let prev = segments[segments.count - 1].last {
            let d = Self.dist(prev.lat, prev.lon, point.lat, point.lon)
            let dt = point.time.timeIntervalSince(prev.time)
            if dt <= 0 { return }
            let maxSpeed = Self.sports[sportKey]?.maxSpeed ?? 4
            if d > 15 && d / dt > maxSpeed * 1.5 { return }          // salto imposible
            if d < Self.minStepSlow { return }                       // quieto
            if dt < Self.minInterval && d < Self.minStepFast { return }
            distance += d
            if dt <= 120 && d / dt > 0.3 { moving += dt }
        }
        segments[segments.count - 1].append(point)
        lastKeptAt = point.time
        trackClimb(point)
    }

    // Subida y bajada: con barómetro, umbral de 2 m; con GPS, de 3 m.
    private func trackClimb(_ p: Point) {
        let value: Double?
        let threshold: Double
        if let b = p.baro { value = b; threshold = 2 } else { value = p.gpsAlt; threshold = 3 }
        guard let v = value else { return }
        guard let ref = climbRef else { climbRef = v; return }
        let d = v - ref
        if d >= threshold { gain += d; climbRef = v }
        else if d <= -threshold { loss -= d; climbRef = v }
    }

    // ---------- Ayudas ----------
    private func beginUpdates(recording: Bool = true) {
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        if backgroundSession == nil { backgroundSession = CLBackgroundActivitySession() }
        manager.startUpdatingLocation()
        if hasBarometer {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                if let data { self?.baroNow = data.relativeAltitude.doubleValue }
            }
        }
        saveTimer?.invalidate()
        if recording {
            saveTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.saveDraft() }
        }
    }

    private func stopUpdates() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        backgroundSession?.invalidate()
        backgroundSession = nil
        altimeter.stopRelativeAltitudeUpdates()
        saveTimer?.invalidate()
        saveTimer = nil
    }

    private func reset() {
        id = UUID().uuidString.lowercased()
        startedAt = nil
        segments = []
        waypoints = []
        lastKeptAt = nil
        activeSince = nil
        activeSeconds = 0
        distance = 0; moving = 0; gain = 0; loss = 0
        climbRef = nil
        baroOffsets = []
        state = .idle
    }

    private func isAutoPaused() -> Bool {
        guard autoPauseOn, state == .recording, let last = lastKeptAt else { return false }
        return Date().timeIntervalSince(last) > Self.autoPauseAfter
    }

    private func totalSeconds() -> Double {
        activeSeconds + (activeSince.map { Date().timeIntervalSince($0) } ?? 0)
    }

    private var baroAnchor: Double? {
        guard !baroOffsets.isEmpty else { return nil }
        let sorted = baroOffsets.sorted()
        return sorted[sorted.count / 2]
    }

    private func elevation(of p: Point) -> Double? {
        if let b = p.baro, let anchor = baroAnchor { return anchor + b }
        return p.gpsAlt
    }

    private func currentElevation() -> Double? {
        if let b = baroNow, let anchor = baroAnchor { return anchor + b }
        if let fix = lastFix, fix.verticalAccuracy > 0 { return fix.altitude }
        return nil
    }

    private func ms(_ date: Date) -> Double { (date.timeIntervalSince1970 * 1000).rounded() }
    private func orNull(_ v: Double?) -> Any { v.map { $0 as Any } ?? NSNull() }

    private func exportRoute(name: String?) -> [String: Any] {
        let segs: [[[Any]]] = segments.filter { $0.count > 1 }.map { seg in
            seg.map { p -> [Any] in
                [p.lat, p.lon, orNull(elevation(of: p).map { ($0 * 10).rounded() / 10 }), ms(p.time)]
            }
        }
        return [
            "id": id,
            "name": name ?? "",
            "sport": sportKey,
            "source": "recorded",
            "startedAt": orNull(startedAt.map { ms($0) }),
            "createdAt": ms(Date()),
            "segments": segs,
            "waypoints": waypoints,
            "stats": [
                "distance": distance, "movingTime": moving, "totalTime": totalSeconds(),
                "gain": gain, "loss": loss,
            ],
            "barometer": hasBarometer,
            "native": true,
        ]
    }

    // ---------- Borrador en archivo ----------
    @objc func saveDraft() {
        guard state != .idle else { return }
        if state == .recording, let since = activeSince {
            // Contar el tiempo hasta ahora sin cortar la grabación.
            activeSeconds += Date().timeIntervalSince(since)
            activeSince = Date()
        }
        let segs: [[[Any]]] = segments.map { seg in
            seg.map { p -> [Any] in
                [p.lat, p.lon, orNull(p.gpsAlt), ms(p.time), p.hAcc, orNull(p.baro), orNull(p.vAcc)]
            }
        }
        RouteStore.saveRecording([
            "id": id, "sport": sportKey, "autoPause": autoPauseOn,
            "startedAt": orNull(startedAt.map { ms($0) }),
            "activeSeconds": activeSeconds,
            "distance": distance, "moving": moving, "gain": gain, "loss": loss,
            "baroOffsets": baroOffsets,
            "segments": segs, "waypoints": waypoints,
            "savedAt": ms(Date()),
        ])
    }

    // Si la app se cerró grabando, vuelve en pausa con todo lo grabado.
    private func restoreDraft() {
        guard let d = RouteStore.loadRecording() else { return }
        func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        id = (d["id"] as? String).flatMap { RouteStore.isSafeId($0) ? $0 : nil } ?? id
        sportKey = d["sport"] as? String ?? "senderismo"
        autoPauseOn = d["autoPause"] as? Bool ?? false
        startedAt = num(d["startedAt"]).map { Date(timeIntervalSince1970: $0 / 1000) }
        activeSeconds = num(d["activeSeconds"]) ?? 0
        distance = num(d["distance"]) ?? 0
        moving = num(d["moving"]) ?? 0
        gain = num(d["gain"]) ?? 0
        loss = num(d["loss"]) ?? 0
        baroOffsets = (d["baroOffsets"] as? [NSNumber])?.map(\.doubleValue) ?? []
        waypoints = d["waypoints"] as? [[String: Any]] ?? []
        let raw = d["segments"] as? [[[Any]]] ?? []
        segments = raw.map { seg in
            seg.compactMap { a -> Point? in
                guard a.count >= 5, let lat = num(a[0]), let lon = num(a[1]), let t = num(a[3]) else { return nil }
                return Point(lat: lat, lon: lon, gpsAlt: num(a[2]),
                             time: Date(timeIntervalSince1970: t / 1000), hAcc: num(a[4]) ?? 0,
                             baro: nil, vAcc: a.count > 6 ? num(a[6]) : nil)
            }
        }
        // El barómetro empieza de cero en cada arranque: los puntos viejos
        // usan la altura del GPS y el ancla se arma de nuevo.
        baroOffsets = []
        state = .paused
    }

    static func dist(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6371008.8, toRad = Double.pi / 180
        let dLat = (lat2 - lat1) * toRad, dLon = (lon2 - lon1) * toRad
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * toRad) * cos(lat2 * toRad) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }
}
