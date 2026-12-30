// Canal entre la web (js/core/native.js) y Swift.
// La web llama: window.webkit.messageHandlers.gymtrack.postMessage({ action, payload })
// y recibe una promesa con la respuesta.
import Foundation
import UIKit
import WebKit
import HealthKit

final class NativeBridge: NSObject, WKScriptMessageHandlerWithReply {
    weak var webView: WKWebView?

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    // Se ejecuta antes que la web: le avisa que está dentro de la app.
    static var bootstrapJS: String {
        """
        window.GymTrackNative = Object.freeze({ isNative: true, platform: 'ios', version: '\(appVersion)' });
        """
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping (Any?, String?) -> Void
    ) {
        // Solo atender a las páginas propias de la app.
        guard message.frameInfo.isMainFrame,
              message.frameInfo.securityOrigin.protocol == AppSchemeHandler.scheme else {
            replyHandler(nil, "No permitido")
            return
        }
        guard let body = message.body as? [String: Any],
              let action = body["action"] as? String else {
            replyHandler(nil, "Mensaje inválido")
            return
        }
        let payload = body["payload"] as? [String: Any] ?? [:]
        let reply: (Any?, String?) -> Void = { value, error in
            DispatchQueue.main.async { replyHandler(value, error) }
        }

        switch action {
        case "info":
            reply([
                "version": Self.appVersion,
                "health": HKHealthStore.isHealthDataAvailable(),
            ], nil)

        // ---- Avisos con la pantalla bloqueada ----
        case "notifyPermission":
            let ask = payload["ask"] as? Bool ?? false
            Notifications.shared.permission(ask: ask) { granted in reply(["granted": granted], nil) }

        case "schedule":
            let group = payload["group"] as? String ?? "default"
            let items = payload["items"] as? [[String: Any]] ?? []
            Notifications.shared.schedule(group: group, items: items)
            reply(["ok": true], nil)

        case "cancel":
            let group = payload["group"] as? String ?? "default"
            Notifications.shared.cancel(group: group)
            reply(["ok": true], nil)

        // ---- Pitidos y voz (bajan la música un momento) ----
        case "tones":
            let raw = payload["tones"] as? [[String: Any]] ?? []
            let tones = raw.map {
                CueAudio.Tone(
                    delay: Self.number($0["d"]),
                    frequency: Self.number($0["f"], default: 880),
                    length: Self.number($0["len"], default: 0.2)
                )
            }
            CueAudio.shared.playTones(tones, volume: Self.number(payload["volume"], default: 0.35))
            reply(["ok": true], nil)

        case "speak":
            let text = payload["text"] as? String ?? ""
            let lang = payload["lang"] as? String ?? "es-ES"
            CueAudio.shared.speak(text, language: lang, rate: Self.number(payload["rate"], default: 1))
            reply(["ok": true], nil)

        case "stopSpeaking":
            CueAudio.shared.stopSpeaking()
            reply(["ok": true], nil)

        // ---- Pantalla encendida durante el entreno ----
        case "keepAwake":
            UIApplication.shared.isIdleTimerDisabled = payload["on"] as? Bool ?? false
            reply(["ok": true], nil)

        // ---- Salud (HealthKit) ----
        case "healthSave":
            Health.shared.saveNutrition(
                day: payload["date"] as? String,
                proteinGrams: Self.number(payload["protein_g"]),
                kcal: Self.number(payload["kcal"])
            ) { ok, error in
                var result: [String: Any] = ["ok": ok]
                if let error { result["error"] = error }
                reply(result, nil)
            }

        // ---- Rutas: grabar con el GPS (también con la pantalla apagada) ----
        case "routePermission":
            if payload["ask"] as? Bool == true {
                RouteRecorder.shared.requestPermission { status in reply(["status": status], nil) }
            } else {
                reply(["status": RouteRecorder.shared.permissionStatus()], nil)
            }

        case "routeWarmUp":
            RouteRecorder.shared.warmUp()
            reply(["ok": true], nil)

        case "routeStart":
            let error = RouteRecorder.shared.start(
                sport: payload["sport"] as? String ?? "senderismo",
                id: payload["id"] as? String
            )
            if let error { reply(["ok": false, "error": error], nil) }
            else { reply(["ok": true, "status": RouteRecorder.shared.status(since: 0)], nil) }

        case "routePause":
            RouteRecorder.shared.pause()
            reply(["ok": true], nil)

        case "routeResume":
            RouteRecorder.shared.resume()
            reply(["ok": true], nil)

        case "routeAutoPause":
            RouteRecorder.shared.setAutoPause(payload["on"] as? Bool ?? false)
            reply(["ok": true], nil)

        case "routeStatus":
            let since = Int(Self.number(payload["since"]))
            reply(RouteRecorder.shared.status(since: since), nil)

        case "routeWaypoint":
            if let wp = RouteRecorder.shared.addWaypoint(
                type: payload["type"] as? String ?? "otro",
                name: payload["name"] as? String ?? "",
                desc: payload["desc"] as? String ?? ""
            ) { reply(["ok": true, "waypoint": wp], nil) }
            else { reply(["ok": false, "error": "Todavía no hay posición del GPS."], nil) }

        case "routeStop":
            RouteRecorder.shared.stop(name: payload["name"] as? String) { route in
                reply(["ok": route != nil, "route": route.map { $0 as Any } ?? NSNull()], nil)
            }

        case "routeDiscard":
            RouteRecorder.shared.discard()
            reply(["ok": true], nil)

        // Seguir una ruta: aviso al salirse (distancia y segundos ajustables).
        case "followStart":
            let line = (payload["line"] as? [Any] ?? []).map { Self.numbers($0) }
            RouteRecorder.shared.startFollowing(
                line: line,
                thresholdM: Self.number(payload["thresholdM"], default: 25),
                seconds: Self.number(payload["seconds"], default: 10)
            )
            reply(RouteFollower.shared.status(), nil)

        case "followLimits":
            RouteFollower.shared.setLimits(
                thresholdM: payload["thresholdM"] == nil ? nil : Self.number(payload["thresholdM"]),
                seconds: payload["seconds"] == nil ? nil : Self.number(payload["seconds"])
            )
            reply(RouteFollower.shared.status(), nil)

        case "followStop":
            RouteRecorder.shared.stopFollowing()
            reply(["ok": true], nil)

        // Guardar una ruta grabada como entrenamiento en Salud, con su línea.
        case "healthRoute":
            Health.shared.saveRouteWorkout(route: payload["route"] as? [String: Any] ?? [:]) { ok, error in
                var result: [String: Any] = ["ok": ok]
                if let error { result["error"] = error }
                reply(result, nil)
            }

        // Rutas terminadas que la web todavía no guardó (las guarda y avisa).
        case "routePending":
            reply(["routes": RouteStore.pending()], nil)

        case "routeAck":
            if let id = payload["id"] as? String { RouteStore.ackPending(id: id) }
            reply(["ok": true], nil)

        // Altura del terreno en un punto (para rutas importadas sin altura).
        case "elevationAt":
            let lat = Self.number(payload["lat"]), lon = Self.number(payload["lon"])
            DispatchQueue.global(qos: .userInitiated).async {
                let ele = Elevation.elevationAt(lat: lat, lon: lon)
                reply(["ele": ele.map { $0 as Any } ?? NSNull()], nil)
            }

        // ---- Rutas: mapas para usar sin señal ----
        case "mapsList":
            reply(["areas": OfflineMaps.shared.list()], nil)

        case "mapsEstimate":
            reply(OfflineMaps.shared.estimate(
                bbox: Self.numbers(payload["bbox"]),
                minZoom: Int(Self.number(payload["minZoom"], default: 0)),
                maxZoom: Int(Self.number(payload["maxZoom"], default: 14)),
                demZoom: Int(Self.number(payload["demZoom"], default: 12)),
                satZoom: Int(Self.number(payload["satZoom"], default: 0))
            ), nil)

        case "mapsDownload":
            let error = OfflineMaps.shared.start(
                id: payload["id"] as? String ?? UUID().uuidString.lowercased(),
                name: payload["name"] as? String ?? "Zona",
                bbox: Self.numbers(payload["bbox"]),
                minZoom: Int(Self.number(payload["minZoom"], default: 0)),
                maxZoom: Int(Self.number(payload["maxZoom"], default: 14)),
                demZoom: Int(Self.number(payload["demZoom"], default: 12)),
                satZoom: Int(Self.number(payload["satZoom"], default: 0))
            )
            if let error { reply(["ok": false, "error": error], nil) } else { reply(["ok": true], nil) }

        case "mapsCancel":
            if let id = payload["id"] as? String { OfflineMaps.shared.cancel(id: id) }
            reply(["ok": true], nil)

        case "mapsDelete":
            if let id = payload["id"] as? String { OfflineMaps.shared.delete(id: id) }
            reply(["ok": true], nil)

        // Archivo abierto con "Abrir con GymTrack" que la web todavía no leyó.
        case "openedFiles":
            reply(["files": OpenedFiles.shared.take()], nil)

        default:
            reply(nil, "Acción desconocida: \(action)")
        }
    }

    static func numbers(_ value: Any?) -> [Double] {
        (value as? [Any] ?? []).map { number($0) }
    }

    static func number(_ value: Any?, default fallback: Double = 0) -> Double {
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String, let d = Double(s) { return d }
        return fallback
    }
}
