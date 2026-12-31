// La ruta en la pantalla bloqueada y la Dynamic Island: la línea, el tiempo,
// la distancia y el botón Pausar / Seguir.
import ActivityKit
import Foundation
import GymTrackCore
import GymTrackShared
import UIKit

// Si el iPhone no deja mostrar el cuadro, se dice una vez por apertura (y por qué).
@MainActor
enum LiveProblem {
    private static var said = false
    static func say(_ error: Error?) {
        guard !said else { return }
        said = true
        Router.shared.say(error.map { "No se pudo mostrar en la pantalla bloqueada: \($0.localizedDescription)" }
            ?? "Las «Actividades en vivo» están apagadas en Ajustes › GymTrack, y así no sale nada en la pantalla bloqueada")
    }
}

@MainActor
enum RouteLive {
    private typealias Live = Activity<RouteActivityAttributes>
    private static var activity: Live?, closed: String?
    private static var noticed: Bool?                           // en pausa o no, según el último aviso con botón
    private static var sent: (state: RouteActivityAttributes.ContentState, at: Date)?
    private static var line: (points: [Float], at: Date) = ([], .distantPast)
    private static var tail: Task<Void, Never>?

    static func sync(_ s: RouteSession) {
        guard !Demo.fakeRoute, s.isOn else { return }
        let phase = UIApplication.shared.applicationState, allowed = ActivityAuthorizationInfo().areActivitiesEnabled
        note("permitido \(allowed) fase \(phase.rawValue) hay \(Live.activities.map { "\($0.activityState)" }) mía \(activity.map { "\($0.activityState)" } ?? "no") cerrada \(closed == s.id)")
        if activity == nil, allowed {
            // La que quedó si iOS cerró la app en medio de la ruta.
            activity = Live.activities.first { $0.activityState == .active || $0.activityState == .stale }
        }
        if let a = activity, a.activityState == .dismissed { closed = s.id; activity = nil; noticed = s.paused }     // la quitó con el dedo: no insistir en esta ruta
        if let a = activity, a.activityState == .ended {
            // iOS la termina sola a las 8 horas: se hace otra apenas se abra la app.
            activity = nil; sent = nil
            queue { await a.end(nil, dismissalPolicy: .immediate) }
        }
        // Solo se puede crear con la app abierta. Mientras tanto, el aviso con
        // botón cambia de Pausar a Seguir.
        if !allowed, phase == .active { LiveProblem.say(nil) }
        if closed == s.id || !allowed || (activity == nil && phase != .active) {
            if phase == .background, noticed != s.paused { buttonNotice(s) }
            return
        }

        let now = Date()
        let (step, stepEnd) = Self.step(s, now)
        let changed = sent == nil || sent!.state.paused != s.paused || sent!.state.offRoute != s.offRoute || sent!.state.step != step
        guard changed || (!s.paused && now.timeIntervalSince(sent!.at) >= 5) else { return }
        if changed || now.timeIntervalSince(line.at) >= 15 { line = (s.run?.track == nil ? Geo.thumbnail(s.segments) : [], now) }
        let state = RouteActivityAttributes.ContentState(line: line.points, distance: s.stats.distance, elapsed: s.elapsed(now), runningSince: s.paused ? nil : now,
            gain: s.stats.gain, pace: RouteFormat.paceOrSpeed(distance: s.stats.distance, seconds: s.stats.movingTime, pace: RutasPrefs.shared.pace(s.sport)), offRoute: s.offRoute, step: step, stepEnd: stepEnd)
        let content = ActivityContent(state: state, staleDate: nil, relevanceScore: 100)      // arriba del entreno si están los dos
        if let a = activity { queue { await a.update(content) } }
        else {
            do { activity = try Live.request(attributes: RouteActivityAttributes(sport: s.sport.label, symbol: s.sport.symbol), content: content, pushType: nil) }
            catch { note("no se pudo: \(error)"); LiveProblem.say(error) }
            guard activity != nil else { return }
        }
        sent = (state, now)
        if changed, UIApplication.shared.applicationState != .active { buttonNotice(s) }
    }
    // Solo en las pruebas del iPhone simulado: qué pasó con el cuadro.
    private static var lastNote = ""
    private static func note(_ t: @autoclosure () -> String) {
        guard Demo.on else { return }
        let t = t()
        guard t != lastNote else { return }
        lastNote = t; fputs("\(Date()) cuadro de la ruta: \(t)\n", stderr)
        let u = URL(fileURLWithPath: "/tmp/gymtrack-recorrido/cuadro.txt")
        guard let h = try? FileHandle(forWritingTo: u) else { try? Data("\(Date()) \(t)\n".utf8).write(to: u); return }
        _ = try? h.seekToEnd(); try? h.write(contentsOf: Data("\(Date()) \(t)\n".utf8)); try? h.close()
    }
    // "Rápido 3 de 8" y cuándo termina, o cuántas vueltas van en la pista.
    private static func step(_ s: RouteSession, _ now: Date) -> (String?, Date?) {
        guard let r = s.run else { return (nil, nil) }
        if let p = r.step { return ((p.goal.m.map { "\(p.title) · \(RunText.meters($0))" }) ?? p.title, s.paused ? nil : r.left(s.elapsed(now))?.s.map { now.addingTimeInterval($0) }) }
        if r.isDone { return ("Carrera terminada", nil) }
        return (r.track == nil ? nil : r.lapCount == 1 ? "1 vuelta" : "\(r.lapCount) vueltas", nil)
    }
    static func flush() async { await tail?.value }
    static func end() {
        activity = nil; sent = nil; line = ([], .distantPast); noticed = nil
        clean()
    }
    // Al cerrar la app a mano deja de grabar: que el reloj no siga corriendo ahí.
    static func endNow() {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            for a in Activity<RouteActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 2)
    }
    static func clean() { for a in Live.activities { queue { await a.end(nil, dismissalPolicy: .immediate) } } }
    private static func queue(_ work: @escaping () async -> Void) {
        let before = tail
        tail = Task { await before?.value; await work() }
    }

    // Respaldo: un aviso con el botón Pausar o Seguir. Sale solo si el cuadro
    // de la pantalla bloqueada no está, o si se prende en Ajustes.
    static func buttonNotice(_ s: RouteSession) {
        noticed = nil
        guard !Demo.fakeRoute, s.isOn, activity == nil || RutasPrefs.shared.buttonNotice else { return }
        noticed = s.paused
        Notices.shared.schedule(group: "ruta", [.init(at: Date(), title: "\(s.sport.label) · \(s.paused ? "En pausa" : "Grabando")",
            body: "\(RouteFormat.km(s.stats.distance)) · \(RouteFormat.duration(s.elapsed())). Dejá apretado para \(s.paused ? "seguir" : "pausar").",
            category: s.paused ? Notices.Category.routePaused : Notices.Category.routeOn, sound: false)])
    }
}
