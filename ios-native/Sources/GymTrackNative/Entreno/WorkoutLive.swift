// El entreno en la pantalla bloqueada y la Dynamic Island: la serie que toca,
// el descanso que corre y los botones Serie hecha y +15 s. Se apaga con el
// ajuste "Aviso de entreno en curso".
import ActivityKit
import Foundation
import GymTrackCore
import GymTrackShared
import UIKit

@MainActor
enum WorkoutLive {
    typealias State = WorkoutActivityAttributes.ContentState
    private static var activity: Activity<WorkoutActivityAttributes>?
    private static var sent: State?
    private static var closedFor: Date?          // el usuario la quitó en este entreno: no insistir
    private static var tail: Task<Void, Never>?

    private static var waiting: Task<Void, Never>?

    // Con la app abierta se junta lo que cambia seguido (escribir un peso).
    static func sync(_ session: WorkoutSession) {
        guard !Demo.on || ProcessInfo.processInfo.environment["GYMTRACK_VIVO"] != nil else { return }
        waiting?.cancel()
        guard activity != nil, session.isActive, UIApplication.shared.applicationState == .active else { push(session); return }
        waiting = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            if !Task.isCancelled { push(session) }
        }
    }
    private static func push(_ session: WorkoutSession) {
        guard let d = session.draft, d.finishedAt == nil, Store.shared.settings.activeNotice else { end(); return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            if UIApplication.shared.applicationState == .active { LiveProblem.say(nil) }
            end(); return
        }
        // La de este entreno, aunque la app se haya cerrado y abierto.
        if activity == nil {
            for a in Activity<WorkoutActivityAttributes>.activities {
                if abs(a.attributes.startedAt.timeIntervalSince(d.startedAt)) < 1, a.activityState == .active || a.activityState == .stale { activity = a }
                else { queue { await a.end(nil, dismissalPolicy: .immediate) } }
            }
        }
        if let a = activity, a.attributes.startedAt != d.startedAt, abs(a.attributes.startedAt.timeIntervalSince(d.startedAt)) >= 1 { end() }
        if let a = activity, a.activityState == .dismissed || a.activityState == .ended { closedFor = d.startedAt; activity = nil; sent = nil }
        guard closedFor != d.startedAt else { return }

        let state = state(session, d)
        guard state != sent else { return }
        let content = ActivityContent(state: state, staleDate: state.restEnd, relevanceScore: 50)
        if let a = activity {
            sent = state
            queue { await a.update(content) }
        } else if !d.blocks.isEmpty {
            // Solo se puede crear con la app abierta; si no, se crea al volver.
            guard UIApplication.shared.applicationState == .active else { return }
            do {
                activity = try Activity.request(attributes: WorkoutActivityAttributes(name: d.name, startedAt: d.startedAt), content: content, pushType: nil)
                sent = state
            } catch { LiveProblem.say(error) }
        }
    }
    // Esperar a que lo último llegue a la pantalla (botones con el teléfono bloqueado).
    static func flush() async { await tail?.value }

    private static func end() {
        guard activity != nil || !Activity<WorkoutActivityAttributes>.activities.isEmpty else { return }
        activity = nil; sent = nil
        for a in Activity<WorkoutActivityAttributes>.activities { queue { await a.end(nil, dismissalPolicy: .immediate) } }
    }
    private static func queue(_ work: @escaping () async -> Void) {
        let before = tail
        tail = Task { await before?.value; await work() }
    }

    private static func state(_ session: WorkoutSession, _ d: WorkoutDraft) -> State {
        var name = "", text = ""
        if let c = d.current {
            let b = d.blocks[c.block], s = b.sets[c.set]
            name = Store.shared.name(b.exercise)
            let next = SetText.next(s, type: b.type, prev: session.hints(b).prev(c.set), Store.shared.units)
            text = "Serie \(c.set + 1) de \(b.sets.count)" + (s.kind == .normal ? "" : " · \(s.kind.label)") + (next.isEmpty ? "" : " · \(next)")
        }
        let r = session.rest.state.flatMap { $0.pausedLeft == nil ? $0 : nil }
        if let h = session.hold.state {
            return State(exercise: name, setText: text, done: d.doneSets, total: d.totalSets, restStart: h.timer.startAt, restEnd: h.timer.endAt,
                         clockStart: d.clockStart, holding: true)
        }
        return State(exercise: name, setText: text, done: d.doneSets, total: d.totalSets,
                     restStart: r.map { $0.endAt.addingTimeInterval(-$0.total) }, restEnd: r?.endAt, clockStart: d.isPaused ? nil : d.clockStart)
    }
}
