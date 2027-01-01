// Corre una serie por tiempo: 3, 2, 1, los segundos, y avisa al terminar (el
// entreno la marca y arranca el descanso). Las cuentas están en HoldTimer.
//  - Los pitidos bajan la música un momento, nunca la pausan.
//  - Mientras cuenta, la pantalla no se apaga; si se bloquea a mano, la app sigue
//    despierta con un silencio mezclado, como en Apnea. El aviso del iPhone es el
//    respaldo por si iOS la cierra.
import Foundation
import GymTrackCore
import UIKit

@MainActor
final class HoldRunner: ObservableObject {
    static let shared = HoldRunner()
    struct State: Equatable { var setId: UUID, timer: HoldTimer }
    @Published private(set) var state: State?
    var onChange: () -> Void = {}
    var onDone: (UUID, Int) -> Void = { _, _ in }
    private var task: Task<Void, Never>?
    private let group = "contador"

    // demo: para la foto, ya empezada hace esos segundos.
    func start(_ set: UUID, seconds: Int?, demo: Double? = nil) {
        task?.cancel()
        let t = HoldTimer(seconds: seconds, now: demo.map { Date().addingTimeInterval(-$0) } ?? Date())
        state = State(setId: set, timer: t)
        onChange()
        guard demo == nil else { return }
        CueAudio.shared.hold(true, for: "contador")
        KeepAwake.set(group, true)
        Notices.shared.schedule(group: group, [.init(at: t.endAt.addingTimeInterval(2), title: "Serie terminada", body: "Abrí GymTrack para anotarla")])
        play(HoldTimer.startTones)
        task = Task { [weak self] in
            await Self.wait(t.endTonesAt)
            guard !Task.isCancelled else { return }
            self?.play(t.endTones)
            await Self.wait(t.endAt)
            guard !Task.isCancelled else { return }
            self?.finish(t.seconds, ended: true)
        }
    }
    // Reloj continuo: el normal se detiene con el teléfono dormido.
    private static func wait(_ at: Date) async {
        let s = at.timeIntervalSinceNow
        if s > 0 { try? await Task.sleep(for: .seconds(s)) }
    }
    // "Parar": anota lo que se aguantó. Antes de empezar (o casi) no anota nada.
    func stop() {
        guard let s = state else { return }
        let n = s.timer.held()
        if n < 2 { cancel(); Haptics.tap() } else { finish(n, ended: false) }
    }
    func cancel() {
        guard state != nil else { return }
        end(); onChange()
    }
    private func finish(_ seconds: Int, ended: Bool) {
        guard let s = state else { return }
        end()
        if ended {
            Haptics.success()
            if Store.shared.settings.voiceCues { CueAudio.shared.speak("Serie terminada", language: "es-ES", rate: 1.05) }
            else { CueAudio.shared.playTones(CueAudio.restTones, volume: 0.35) }
        }
        onDone(s.setId, seconds)
    }
    private func end() {
        task?.cancel(); task = nil
        state = nil
        CueAudio.shared.hold(false, for: "contador")
        KeepAwake.set(group, false)
        Notices.shared.cancel(group: group)
    }
    private func play(_ tones: [HoldTimer.Tone]) {
        CueAudio.shared.playTones(tones.map { .init(delay: $0.after, frequency: $0.frequency, length: $0.length) }, volume: 0.35)
    }
}
