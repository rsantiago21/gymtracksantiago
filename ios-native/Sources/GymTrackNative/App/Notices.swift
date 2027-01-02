// Avisos con la pantalla bloqueada (fin del descanso, apnea, ruta, comida). No
// necesitan servidor ni internet, y su sonido no pausa la música.
import Foundation
import GymTrackShared
import UIKit
import UserNotifications

final class Notices: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notices()
    private let center = UNUserNotificationCenter.current()

    // iOS contesta estos pedidos cuando puede, y con el teléfono recién prendido
    // tarda: en el hilo principal la app se quedaba en el logo. Van en fila, para
    // que "quitar" y "poner" no se crucen, y con permiso para terminar si la app
    // justo pasa a segundo plano.
    private let line = DispatchQueue(label: "gymtrack.avisos", qos: .userInitiated)
    private func run(_ work: @escaping () -> Void) {
        guard Thread.isMainThread else { line.async(execute: work); return }
        MainActor.assumeIsolated {
            var task = UIBackgroundTaskIdentifier.invalid
            func end() { if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid } }
            task = UIApplication.shared.beginBackgroundTask(withName: "avisos") { MainActor.assumeIsolated { end() } }
            line.async { work(); DispatchQueue.main.async { MainActor.assumeIsolated { end() } } }
        }
    }

    struct Item { var at: Date; var title: String; var body: String; var category: String? = nil; var sound = true }

    // Botones dentro del aviso: respaldo de los de la pantalla bloqueada.
    enum Category { static let routeOn = "ruta.grabando", routePaused = "ruta.pausada", rest = "descanso" }
    func register() {
        func action(_ id: String, _ title: String) -> UNNotificationAction { UNNotificationAction(identifier: id, title: title, options: []) }
        let all: Set<UNNotificationCategory> = [
            UNNotificationCategory(identifier: Category.routeOn, actions: [action("ruta.pausar", "Pausar")], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.routePaused, actions: [action("ruta.seguir", "Seguir")], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.rest, actions: [action("descanso.mas", "+30 s"), action("descanso.hecha", "Serie hecha")], intentIdentifiers: []),
        ]
        run { self.center.setNotificationCategories(all) }
    }

    @discardableResult
    func askPermission() async -> Bool {
        if !Demo.notices { return false }
        return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }
    func allowed() async -> Bool { await center.notificationSettings().authorizationStatus == .authorized }

    // Reemplaza lo que estaba pendiente en ese grupo ("descanso", "apnea", "ruta").
    func schedule(group: String, _ items: [Item]) {
        run {
            self.clear(group)
            for (i, item) in items.prefix(60).enumerated() {
                let c = UNMutableNotificationContent()
                c.title = item.title; c.body = item.body
                c.sound = item.sound ? .default : nil
                c.threadIdentifier = group
                c.interruptionLevel = .active
                if let k = item.category { c.categoryIdentifier = k }
                let wait = item.at.timeIntervalSinceNow
                let trigger = wait > 0.5 ? UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false) : nil
                self.center.add(UNNotificationRequest(identifier: "gymtrack.\(group).\(i)", content: c, trigger: trigger))
            }
        }
    }
    // Avisos a una hora fija, que siguen puestos aunque no se abra la app. all: todos los
    // que puede tener el grupo (los que sobran se quitan); seen: los ya mostrados que se borran.
    struct Fixed { var id: String; var title: String; var body: String; var info: [String: String]; var when: DateComponents; var repeats: Bool }
    func fix(group: String, _ items: [Fixed], all: [String], seen: [String]) {
        run {
            func full(_ id: String) -> String { "gymtrack.\(group).\(id)" }
            let keep = Set(items.map(\.id))
            self.center.removePendingNotificationRequests(withIdentifiers: all.filter { !keep.contains($0) }.map(full))
            self.center.removeDeliveredNotifications(withIdentifiers: seen.map(full))
            for i in items {
                let c = UNMutableNotificationContent()
                c.title = i.title; c.body = i.body; c.sound = .default; c.userInfo = i.info; c.threadIdentifier = group
                self.center.add(UNNotificationRequest(identifier: full(i.id), content: c, trigger: UNCalendarNotificationTrigger(dateMatching: i.when, repeats: i.repeats)))
            }
        }
    }
    func cancel(group: String) { run { self.clear(group) } }
    private func clear(_ group: String) {
        let ids = (0..<60).map { "gymtrack.\(group).\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    // Con la app abierta no se muestra: la propia app ya pita o habla. El de la comida sí, menos en plena apnea.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        guard notification.request.content.threadIdentifier == MealNotices.group else { done([]); return }
        Task { @MainActor in done(ApneaRunner.shared.run == nil ? [.banner, .list, .sound] : [.list]) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        let id = response.actionIdentifier, date = response.notification.date
        let meal = id == UNNotificationDefaultActionIdentifier ? response.notification.request.content.userInfo[MealNotices.mealKey] as? String : nil
        Task { @MainActor in
            if let meal { MealNotices.shared.open(meal, at: date) }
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
