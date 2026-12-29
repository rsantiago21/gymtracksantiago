// Avisos con la pantalla bloqueada (fin del descanso, apnea) como
// notificaciones locales del iPhone. No necesitan servidor ni internet,
// y su sonido se mezcla con la música: no la pausa.
import Foundation
import UserNotifications

final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifications()
    private let center = UNUserNotificationCenter.current()
    private let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let iso = ISO8601DateFormatter()

    func permission(ask: Bool, done: @escaping (Bool) -> Void) {
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                done(true)
            case .notDetermined where ask:
                self.center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    done(granted)
                }
            default:
                done(false)
            }
        }
    }

    // items: [{ at: "2026-12-29T15:00:00.000Z" (o milisegundos), title, body, tag }]
    // Reemplaza lo que estaba pendiente en ese grupo.
    func schedule(group: String, items: [[String: Any]]) {
        let prefix = Self.prefix(for: group)
        let batch = UUID().uuidString.prefix(8)
        let now = Date()
        var requests: [UNNotificationRequest] = []
        for (index, item) in items.prefix(60).enumerated() {
            guard let at = date(from: item["at"]) else { continue }
            let seconds = at.timeIntervalSince(now)
            guard seconds > 0.5 else { continue }
            let content = UNMutableNotificationContent()
            content.title = item["title"] as? String ?? "GymTrack"
            content.body = item["body"] as? String ?? ""
            content.sound = .default
            if let tag = item["tag"] as? String, !tag.isEmpty { content.threadIdentifier = tag }
            content.interruptionLevel = .active
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
            requests.append(UNNotificationRequest(identifier: "\(prefix)\(batch).\(index)", content: content, trigger: trigger))
        }
        removePending(prefix: prefix) {
            for request in requests { self.center.add(request) }
        }
    }

    func cancel(group: String) {
        let prefix = Self.prefix(for: group)
        removePending(prefix: prefix) {}
        center.getDeliveredNotifications { delivered in
            let ids = delivered.map(\.request.identifier).filter { $0.hasPrefix(prefix) }
            self.center.removeDeliveredNotifications(withIdentifiers: ids)
        }
    }

    private func removePending(prefix: String, then next: @escaping () -> Void) {
        center.getPendingNotificationRequests { pending in
            let ids = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
            self.center.removePendingNotificationRequests(withIdentifiers: ids)
            next()
        }
    }

    private static func prefix(for group: String) -> String { "gymtrack.\(group)." }

    private func date(from value: Any?) -> Date? {
        if let n = value as? NSNumber { return Date(timeIntervalSince1970: n.doubleValue / 1000) }
        if let s = value as? String {
            return isoFractional.date(from: s) ?? iso.date(from: s)
        }
        return nil
    }

    // Con la app abierta no se muestra la notificación: la propia app ya
    // pita o habla en ese momento.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}
