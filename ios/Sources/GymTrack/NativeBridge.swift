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

        default:
            reply(nil, "Acción desconocida: \(action)")
        }
    }

    static func number(_ value: Any?, default fallback: Double = 0) -> Double {
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String, let d = Double(s) { return d }
        return fallback
    }
}
