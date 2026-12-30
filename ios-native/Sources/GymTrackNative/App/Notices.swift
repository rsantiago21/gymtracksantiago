// Avisos con la pantalla bloqueada (fin del descanso, apnea, ruta). No
// necesitan servidor ni internet, y su sonido no pausa la música.
import Foundation
import GymTrackShared
import UserNotifications

final class Notices: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notices()
    private let center = UNUserNotificationCenter.current()

    struct Item { var at: Date; var title: String; var body: String; var category: String? = nil; var sound = true }

    // Botones dentro del aviso: respaldo de los de la pantalla bloqueada.
    enum Category { static let routeOn = "ruta.grabando", routePaused = "ruta.pausada", rest = "descanso" }
    func register() {
        func action(_ id: String, _ title: String) -> UNNotificationAction { UNNotificationAction(identifier: id, title: title, options: []) }
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Category.routeOn, actions: [action("ruta.pausar", "Pausar")], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.routePaused, actions: [action("ruta.seguir", "Seguir")], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.rest, actions: [action("descanso.mas", "+30 s"), action("descanso.hecha", "Serie hecha")], intentIdentifiers: []),
        ])
    }

    @discardableResult
    func askPermission() async -> Bool {
        if Demo.on { return false }
        return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }
    func allowed() async -> Bool { await center.notificationSettings().authorizationStatus == .authorized }

    // Reemplaza lo que estaba pendiente en ese grupo ("descanso", "apnea", "ruta").
    func schedule(group: String, _ items: [Item]) {
        cancel(group: group)
        for (i, item) in items.prefix(60).enumerated() {
            let c = UNMutableNotificationContent()
            c.title = item.title; c.body = item.body
            c.sound = item.sound ? .default : nil
            c.threadIdentifier = group
            c.interruptionLevel = .active
            if let k = item.category { c.categoryIdentifier = k }
            let wait = item.at.timeIntervalSinceNow
            let trigger = wait > 0.5 ? UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false) : nil
            center.add(UNNotificationRequest(identifier: "gymtrack.\(group).\(i)", content: c, trigger: trigger))
        }
    }
    func cancel(group: String) {
        let ids = (0..<60).map { "gymtrack.\(group).\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    // Con la app abierta no se muestra: la propia app ya pita o habla.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) { done([]) }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        let id = response.actionIdentifier
        Task { @MainActor in
            let actions = LockScreenActions.shared
            switch id {
            case "ruta.pausar": await actions.pauseRoute()
            case "ruta.seguir": await actions.resumeRoute()
            case "descanso.mas": await actions.addRest(30)
            case "descanso.hecha": await actions.finishSet()
            default: break
            }
            done()
        }
    }
}
