// La apnea en la pantalla bloqueada y la Dynamic Island: respirar o aguantar,
// el tiempo que falta y la ronda. Sin botones: la sesión se maneja en la app.
import ActivityKit
import Foundation
import GymTrackCore
import GymTrackShared
import UIKit

@MainActor
enum ApneaLive {
    private typealias Live = Activity<ApneaActivityAttributes>
    private static var activity: Live?
    private static var sent: ApneaActivityAttributes.ContentState?
    private static var closed: String?                      // la quitó con el dedo: no insistir en esta sesión
    private static var tail: Task<Void, Never>?

    static func sync(_ run: ApneaRun) {
        guard !Demo.on || ProcessInfo.processInfo.environment["GYMTRACK_VIVO"] != nil else { return }
        guard let lock = run.lock() else { end(); return }
        let open = UIApplication.shared.applicationState == .active
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            if open { LiveProblem.say(nil) }
            return
        }
        // La de esta sesión, aunque la app se haya cerrado y abierto.
        if activity == nil {
            for a in Live.activities {
                if a.attributes.id == run.id, a.activityState == .active || a.activityState == .stale { activity = a }
                else { queue { await a.end(nil, dismissalPolicy: .immediate) } }
            }
        }
        if let a = activity, a.activityState == .dismissed || a.activityState == .ended { closed = run.id; activity = nil; sent = nil }
        guard closed != run.id else { return }

        let state = state(run, lock)
        guard state != sent else { return }
        // Al acabarse la fase, si la app no pudo avisar, se muestra la que sigue.
        let content = ActivityContent(state: state, staleDate: lock.pausedLeft == nil ? lock.step.end : nil, relevanceScore: 80)
        if let a = activity {
            sent = state
            queue { await a.update(content) }
        } else if open {                                    // solo se puede crear con la app abierta; si no, al volver
            do {
                activity = try Live.request(attributes: ApneaActivityAttributes(id: run.id, title: run.title), content: content, pushType: nil)
                sent = state
            } catch { LiveProblem.say(error) }
        }
    }

    static func end() {
        activity = nil; sent = nil
        for a in Live.activities { queue { await a.end(nil, dismissalPolicy: .immediate) } }
    }
    private static func queue(_ work: @escaping () async -> Void) {
        let before = tail
        tail = Task { await before?.value; await work() }
    }

    private static func state(_ run: ApneaRun, _ lock: ApneaLock) -> ApneaActivityAttributes.ContentState {
        func step(_ s: ApneaLock.Step) -> ApneaActivityAttributes.Step {
            let round = run.table != nil ? "Ronda \(s.round + 1) de \(run.rounds.count)" : s.kind == .prep ? "Preparación" : "Apnea máxima"
            return .init(title: s.title, hold: s.kind == .hold || s.kind == .open, round: round, start: s.start, end: s.end)
        }
        return .init(now: step(lock.step), next: lock.next.map(step), end: lock.end, pausedLeft: lock.pausedLeft)
    }
}
