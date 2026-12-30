// GymTrack para iPhone: una "cáscara" en Swift que abre la app web
// (copiada dentro de la app, así abre sin esperar a internet) y le suma
// cosas que solo una app de verdad puede hacer:
//  - avisos con la pantalla bloqueada que no cortan la música
//  - pitidos y voz que bajan la música un momento y la vuelven a subir
//  - anotar comida directo en la app Salud
import SwiftUI
import UserNotifications

@main
struct GymTrackApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            WebAppView()
                .ignoresSafeArea()
                .background(Color.black)
                // "Abrir con GymTrack" desde Archivos, Safari o WhatsApp (GPX, KML, FIT)
                .onOpenURL { url in OpenedFiles.shared.add(url) }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        // Desde el arranque: nada que suene en la app pausa la música de otras apps.
        CueAudio.shared.configureIdle()
        UNUserNotificationCenter.current().delegate = Notifications.shared
        return true
    }
}
