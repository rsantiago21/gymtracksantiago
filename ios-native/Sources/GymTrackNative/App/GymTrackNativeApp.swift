// GymTrack para iPhone: todo en SwiftUI, con los mismos datos de Supabase que la web.
import GymTrackCore
import SwiftUI
import UIKit
import UserNotifications

@main
struct GymTrackNativeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Root()
                .environmentObject(Router.shared)
                .themed()
                .onOpenURL { if !WidgetSync.open($0) { RutasEntrada.open($0) } }      // un widget, o un archivo GPX, KML o FIT
                .task { if Demo.on { DemoScreens.open(Demo.screen) } }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Firma.check(); Task { await Store.shared.refreshIfOld() } }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        CueAudio.shared.configureIdle()              // nada de la app pausa la música
        UNUserNotificationCenter.current().delegate = Notices.shared
        Notices.shared.register()
        // Lo que se estaba grabando si iOS cerró la app.
        RouteSession.shared.restore()
        WorkoutSession.shared.restore()
        ApneaRunner.shared.keepAlive = { CueAudio.shared.hold($0, for: "apnea") }
        ApneaRunner.shared.restore()
        WidgetSync.start()
        Task { @MainActor in MealNotices.shared.start() }
        return true
    }
}

private struct Root: View {
    @ObservedObject private var store = Store.shared
    var body: some View {
        if Demo.on, Demo.screen.hasPrefix("widgets") { WidgetGallery() }
        else if store.session == nil || Demo.on && Demo.screen == "login" { LoginView() } else { Shell() }
    }
}
