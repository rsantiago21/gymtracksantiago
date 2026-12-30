// Descanso entre series.
//  - Con la app abierta: al terminar pita o habla (la música baja un momento).
//  - Con la pantalla bloqueada: notificación del iPhone a la hora exacta,
//    que no pausa la música.
import Foundation
import UserNotifications

@MainActor
final class RestTimer: ObservableObject {
    @Published private(set) var endAt: Date?
    @Published private(set) var total: TimeInterval = 0
    @Published private(set) var label = ""

    private var cueTask: Task<Void, Never>?
    private let notifID = "gymtrack.rest"

    var isRunning: Bool { (endAt?.timeIntervalSinceNow ?? 0) > 0 }

    func start(seconds: Int, next label: String) {
        guard seconds > 0 else { stop(); return }
        let end = Date().addingTimeInterval(TimeInterval(seconds))
        self.label = label
        total = TimeInterval(seconds)
        endAt = end
        arm(end)
    }

    func add(_ seconds: Int) {
        guard let end = endAt else { return }
        let newEnd = max(Date().addingTimeInterval(1), end.addingTimeInterval(TimeInterval(seconds)))
        total = max(1, total + TimeInterval(seconds))
        endAt = newEnd
        arm(newEnd)
    }

    func stop() {
        endAt = nil
        cueTask?.cancel()
        cueTask = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notifID])
    }

    private func arm(_ end: Date) {
        cueTask?.cancel()
        let label = self.label
        cueTask = Task { [weak self] in
            let wait = end.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard !Task.isCancelled, let self else { return }
            // Si la app estuvo en segundo plano y despierta tarde, ya avisó la notificación.
            if Date().timeIntervalSince(end) < 2 { self.cue(next: label) }
            self.endAt = nil
        }
        scheduleNotification(at: end, next: label)
    }

    private func cue(next: String) {
        if AppSettings.voiceCues {
            let text = next.isEmpty ? "Descanso terminado" : "Descanso terminado. Siguiente: \(next)"
            CueAudio.shared.speak(text, language: "es-ES", rate: 1.05)
        } else {
            CueAudio.shared.playTones([
                .init(delay: 0, frequency: 880, length: 0.18),
                .init(delay: 0.25, frequency: 880, length: 0.18),
                .init(delay: 0.5, frequency: 1320, length: 0.18),
            ], volume: 0.35)
        }
    }

    private func scheduleNotification(at end: Date, next: String) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [notifID])
        let seconds = end.timeIntervalSinceNow
        guard seconds > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Descanso terminado"
        content.body = next.isEmpty ? "Siguiente serie" : "Siguiente: \(next)"
        content.sound = .default
        content.interruptionLevel = .active
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        center.add(UNNotificationRequest(identifier: notifID, content: content, trigger: trigger))
    }

    static func askPermissionOnce() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { s in
            guard s.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }
}

// Ajustes simples guardados en el teléfono.
enum AppSettings {
    private static let d = UserDefaults.standard

    static var restSeconds: Int {
        get { let v = d.integer(forKey: "restSeconds"); return v > 0 ? v : 90 }
        set { d.set(newValue, forKey: "restSeconds") }
    }
    static var voiceCues: Bool {
        get { d.object(forKey: "voiceCues") as? Bool ?? true }
        set { d.set(newValue, forKey: "voiceCues") }
    }
    static var keepAwake: Bool {
        get { d.object(forKey: "keepAwake") as? Bool ?? true }
        set { d.set(newValue, forKey: "keepAwake") }
    }
}

// Con la app abierta no se muestra la notificación: ya avisó la app.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([])
    }
}
