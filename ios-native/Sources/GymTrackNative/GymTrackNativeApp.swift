// GymTrack nativo: todo en SwiftUI, con los mismos datos de Supabase que la web.
import SwiftUI
import UIKit
import UserNotifications

@main
struct GymTrackNativeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = Store()
    @StateObject private var rest = RestTimer()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(rest)
                .tint(Theme.accent)
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.refresh() } }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        CueAudio.shared.configureIdle()   // nada de la app pausa la música
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        return true
    }
}

enum Theme {
    static let accent = Color(red: 0.2, green: 0.85, blue: 0.55)
    static let card = Color(white: 0.11)
}

struct RootView: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        if store.session == nil {
            LoginView()
        } else {
            MainView()
        }
    }
}

struct MainView: View {
    @EnvironmentObject private var store: Store
    @State private var showWorkout = false

    var body: some View {
        TabView {
            HomeView(showWorkout: $showWorkout)
                .tabItem { Label("Inicio", systemImage: "house") }
            RoutinesView(showWorkout: $showWorkout)
                .tabItem { Label("Rutinas", systemImage: "list.bullet.rectangle") }
            HistoryView()
                .tabItem { Label("Historial", systemImage: "clock.arrow.circlepath") }
            SettingsView()
                .tabItem { Label("Ajustes", systemImage: "gearshape") }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if store.active != nil && !showWorkout {
                ActiveWorkoutBar { showWorkout = true }
                    .padding(.bottom, 52)   // encima de la barra de pestañas
            }
        }
        .fullScreenCover(isPresented: $showWorkout) {
            WorkoutView(isPresented: $showWorkout)
        }
        .task { await store.refresh() }
    }
}

// Barra "Entreno en curso" cuando el entreno está minimizado.
struct ActiveWorkoutBar: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var rest: RestTimer
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack {
                Image(systemName: "figure.strengthtraining.traditional")
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.active?.name ?? "Entreno").font(.subheadline.bold())
                    if let start = store.active?.startedAt {
                        Text(start, style: .timer).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let end = rest.endAt, rest.isRunning {
                    Label { Text(end, style: .timer).monospacedDigit() } icon: { Image(systemName: "timer") }
                        .font(.subheadline)
                }
                Image(systemName: "chevron.up")
            }
            .padding(12)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 12)
        }
        .buttonStyle(.plain)
    }
}
