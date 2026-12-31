// Les deja a los widgets lo que tienen que mostrar, cada vez que cambia algo, y
// abre la pantalla que pide cada uno al tocarlo.
import Combine
import GymTrackCore
import GymTrackShared
import UIKit
import WidgetKit

@MainActor
enum WidgetSync {
    private static var watching = Set<AnyCancellable>()
    private static var saved: WidgetSnapshot?

    // Buscar la carpeta le pregunta a iOS: aparte, para que la app abra sin esperar esa respuesta.
    static func start() {
        Task.detached(priority: .utility) {
            guard WidgetFile.folder != nil else { return }                   // sin carpeta compartida no hay a quién avisar
            let before = WidgetFile.read()
            await watch(before)
        }
    }
    private static func watch(_ before: WidgetSnapshot?) {
        guard watching.isEmpty else { return }
        saved = before
        Store.shared.$version.map { _ in () }
            .merge(with: Store.shared.$session.map { _ in () }, ApneaStore.shared.$data.map { _ in () })
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { _ in MainActor.assumeIsolated { update() } }
            .store(in: &watching)
        // Si sale de la app antes de ese segundo, se guarda ya.
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { _ in MainActor.assumeIsolated { update() } }
            .store(in: &watching)
    }
    private static var current: WidgetSnapshot {
        let store = Store.shared
        if store.session != nil { return WidgetSnapshot(db: store.db, settings: store.settings, apnea: ApneaStore.shared.data) }
        // Al cerrar sesión se borra todo lo suyo; queda solo el color.
        var s = WidgetSnapshot()
        s.theme = store.settings.theme; s.accent = store.settings.accent
        return s
    }
    private static func update() {
        let now = current
        guard now != saved, WidgetFile.write(now) else { return }
        saved = now
        WidgetCenter.shared.reloadAllTimelines()
    }

    // true si el enlace es de un widget.
    static func open(_ url: URL) -> Bool {
        guard let link = WidgetLink(url) else { return false }
        guard Store.shared.session != nil else { return true }
        let router = Router.shared, workout = WorkoutSession.shared
        Intro.shared.skip()
        // Una apnea en curso no se tapa con otra pantalla.
        if ApneaRunner.shared.run != nil { router.full = .apnea; return true }
        switch link {
        case .hoy:
            // Muestra la rutina de hoy, o la que falta; empezar es otro toque.
            let i = EntrenoHome.info, left = Set(current.day(Date()).left.map(\.name))
            let due = i.doneToday.isEmpty ? i.today : i.today.filter { left.contains($0.name) }
            if !workout.isActive, !due.isEmpty { workout.start(routines: due); return true }
            show { router.go(.entrenar, panel: true) }
        case .semana: show { router.go(.inicio, panel: true) }
        case .rutas: if router.full != .rutas { show { router.full = .rutas } }
        case .apnea: if router.full != .apnea { show { router.full = .apnea } }
        case .comida: if router.sheet != .comida { show { router.sheet = .comida } }
        }
        return true
    }
    // Cierra lo que haya encima y después abre.
    private static func show(_ go: @escaping @MainActor () -> Void) {
        Router.shared.sheet = nil; Router.shared.full = nil; WorkoutSession.shared.sheet = nil
        Task { @MainActor in
            await WorkoutSession.waitClosed()
            go()
        }
    }
}
