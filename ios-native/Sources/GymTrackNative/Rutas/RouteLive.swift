// La ruta en la pantalla bloqueada y la Dynamic Island: la línea, el tiempo,
// la distancia y el botón Pausar / Seguir.
import ActivityKit
import Foundation
import GymTrackCore
import GymTrackShared
import UIKit

@MainActor
enum RouteLive {
    private typealias Live = Activity<RouteActivityAttributes>
    private static var activity: Live?, forRoute: String?, closed: String?
    private static var sent: (state: RouteActivityAttributes.ContentState, at: Date)?
    private static var line: (points: [Float], at: Date) = ([], .distantPast)
    private static var tail: Task<Void, Never>?

    static func sync(_ s: RouteSession) {
        guard !Demo.fakeRoute, s.isOn, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if activity == nil {
            // La que quedó si iOS cerró la app en medio de la ruta.
            activity = Live.activities.first { $0.activityState == .active || $0.activityState == .stale }
        }
        if let a = activity, a.activityState == .dismissed || a.activityState == .ended { closed = s.id; activity = nil }
        guard closed != s.id else { return }                    // la quitó con el dedo: no insistir en esta ruta

        let now = Date()
        let changed = sent == nil || sent!.state.paused != s.paused || sent!.state.offRoute != s.offRoute
        guard changed || (!s.paused && now.timeIntervalSince(sent!.at) >= 5) else { return }
        if changed || now.timeIntervalSince(line.at) >= 15 { line = (Geo.thumbnail(s.segments), now) }
        let state = RouteActivityAttributes.ContentState(line: line.points, distance: s.stats.distance, elapsed: s.elapsed(now), runningSince: s.paused ? nil : now,
            gain: s.stats.gain, pace: RouteFormat.paceOrSpeed(distance: s.stats.distance, seconds: s.stats.movingTime, pace: RutasPrefs.shared.pace(s.sport)), offRoute: s.offRoute)
        let content = ActivityContent(state: state, staleDate: nil)
        if let a = activity { queue { await a.update(content) } }
        else {
            // Solo se puede crear con la app abierta.
            guard UIApplication.shared.applicationState == .active else { return }
            activity = try? Live.request(attributes: RouteActivityAttributes(sport: s.sport.label, symbol: s.sport.symbol), content: content, pushType: nil)
            guard activity != nil else { return }
        }
        sent = (state, now)
        if changed, UIApplication.shared.applicationState != .active { buttonNotice(s) }
    }
    static func flush() async { await tail?.value }
    static func end() {
        activity = nil; sent = nil; line = ([], .distantPast)
        clean()
    }
    static func clean() { for a in Live.activities { queue { await a.end(nil, dismissalPolicy: .immediate) } } }
    private static func queue(_ work: @escaping () async -> Void) {
        let before = tail
        tail = Task { await before?.value; await work() }
    }

    // Respaldo: un aviso con el botón Pausar o Seguir. Sale solo si el cuadro
    // de la pantalla bloqueada no está, o si se prende en Ajustes.
    static func buttonNotice(_ s: RouteSession) {
        guard !Demo.fakeRoute, s.isOn, activity == nil || RutasPrefs.shared.buttonNotice else { return }
        Notices.shared.schedule(group: "ruta", [.init(at: Date(), title: "\(s.sport.label) · \(s.paused ? "En pausa" : "Grabando")",
            body: "\(RouteFormat.km(s.stats.distance)) · \(RouteFormat.duration(s.elapsed())). Dejá apretado para \(s.paused ? "seguir" : "pausar").",
            category: s.paused ? Notices.Category.routePaused : Notices.Category.routeOn, sound: false)])
    }
}
