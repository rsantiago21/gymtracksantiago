// Descanso entre series.
//  - Con la app abierta: al terminar habla o pita (la música baja un momento,
//    nunca se pausa) y vibra.
//  - Con la pantalla bloqueada: aviso del iPhone a la hora exacta (Notices,
//    grupo "descanso"). Si en Ajustes está encendido "Sonido con pantalla
//    bloqueada", la app sigue despierta y además habla o pita.
// Guarda la hora de fin, no un contador: si iOS cierra la app, sigue bien.
import Foundation
import GymTrackCore
import UIKit

@MainActor
final class RestTimer: ObservableObject {
    static let shared = RestTimer()

    struct State: Codable, Equatable {
        var endAt: Date
        var total: Double
        var exerciseId: Int?               // el ejercicio que se descansa (para recordar su tiempo)
        var label: String                  // el ejercicio que sigue
        var pausedLeft: Double?            // en pausa: segundos que quedaban
    }
    @Published private(set) var state: State?
    var onChange: () -> Void = {}          // el entreno actualiza la pantalla bloqueada

    private var task: Task<Void, Never>?
    private let file = "descanso.json", group = "descanso"
    private var settings: Settings { Store.shared.settings }

    var isRunning: Bool { state.map { $0.pausedLeft == nil && $0.endAt > Date() } ?? false }
    // Segundos que faltan (los que quedaban, si está en pausa).
    func left(_ now: Date = Date()) -> Double { state.map { $0.pausedLeft ?? max(0, $0.endAt.timeIntervalSince(now)) } ?? 0 }

    func start(seconds: Int, exerciseId: Int? = nil, label: String) {
        guard seconds > 0 else { stop(); return }
        set(State(endAt: Date().addingTimeInterval(Double(seconds)), total: Double(seconds), exerciseId: exerciseId, label: label))
        askOnce()
    }
    // ±15 s. Si ya había terminado, empieza uno nuevo con ese tiempo.
    func add(_ seconds: Double) {
        guard var s = state, s.pausedLeft != nil || s.endAt > Date() else {
            if seconds > 0 { start(seconds: Int(seconds), exerciseId: state?.exerciseId, label: state?.label ?? "") }
            return
        }
        s.total = max(5, s.total + seconds)
        if let p = s.pausedLeft { s.pausedLeft = max(0, p + seconds) } else { s.endAt = max(Date(), s.endAt.addingTimeInterval(seconds)) }
        set(s)
    }
    // Cambia el total sin perder lo que ya se descansó.
    func setTotal(_ seconds: Int) {
        guard var s = state else { return }
        let done = s.total - left()
        s.total = Double(seconds)
        if s.pausedLeft != nil { s.pausedLeft = max(0, s.total - done) } else { s.endAt = Date().addingTimeInterval(max(0, s.total - done)) }
        set(s)
    }
    func pause() {
        guard var s = state, s.pausedLeft == nil else { return }
        let l = left()
        guard l > 0 else { stop(); return }
        s.pausedLeft = l
        set(s)
    }
    func resume() {
        guard var s = state, let l = s.pausedLeft else { return }
        s.pausedLeft = nil; s.endAt = Date().addingTimeInterval(l)
        set(s)
    }
    func stop() { if state != nil { set(nil) } else { Notices.shared.cancel(group: group) } }

    // Al abrir la app: seguir el descanso que había, si no terminó hace rato.
    func restore() {
        guard !Demo.on, let s = Disk.read(State.self, file) else { return }
        if s.pausedLeft == nil && s.endAt < Date().addingTimeInterval(-5) { Disk.remove(file) } else { set(s) }
    }
    // Cambió un ajuste (voz, sonido con pantalla bloqueada): rearmar.
    func rearm() { if let s = state { arm(s) } }

    private func set(_ s: State?) {
        state = s
        if !Demo.on { if let s { Disk.write(s, file) } else { Disk.remove(file) } }
        if let s { arm(s) } else { disarm() }
        onChange()
    }
    private func disarm() {
        task?.cancel(); task = nil
        CueAudio.shared.hold(false, for: "descanso")
        Notices.shared.cancel(group: group)
    }
    private func arm(_ s: State) {
        task?.cancel()
        guard s.pausedLeft == nil else { disarm(); return }
        schedule(s)
        CueAudio.shared.hold(settings.lockAlarm && s.endAt > Date(), for: "descanso")
        task = Task { [weak self] in
            let wait = s.endAt.timeIntervalSinceNow
            // Reloj continuo: el normal se detiene con el teléfono dormido y avisaría tarde.
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, let self else { return }
            // Si despertó tarde (pantalla bloqueada), ya avisó el iPhone.
            if Date().timeIntervalSince(s.endAt) < 2 { self.finished(s) }
            CueAudio.shared.hold(false, for: "descanso")
            self.onChange()
            // "¡Vamos!" queda unos segundos y se va.
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled, self.state == s else { return }
            self.state = nil
            Disk.remove(self.file)
            self.onChange()
        }
    }
    private func finished(_ s: State) {
        let active = UIApplication.shared.applicationState == .active
        guard active || settings.lockAlarm else { return }
        // Suena acá: el aviso queda en la pantalla bloqueada, sin repetir el sonido.
        if active { Notices.shared.cancel(group: group) } else { Notices.shared.schedule(group: group, [notice(s, at: Date(), sound: false)]) }
        Haptics.success()
        if settings.voiceCues {
            CueAudio.shared.speak(s.label.isEmpty ? "Descanso terminado. Siguiente serie" : "Descanso terminado. Siguiente serie: \(s.label)", language: "es-ES", rate: 1.05)
        } else {
            CueAudio.shared.playTones(CueAudio.restTones, volume: 0.35)
        }
    }
    private func notice(_ s: State, at: Date, sound: Bool = true) -> Notices.Item {
        Notices.Item(at: at, title: "Descanso terminado", body: s.label.isEmpty ? "Siguiente serie" : "Siguiente serie: \(s.label)", category: Notices.Category.rest, sound: sound)
    }
    private func schedule(_ s: State) {
        guard !Demo.on, s.endAt.timeIntervalSinceNow > 1 else { Notices.shared.cancel(group: group); return }
        // Con el sonido de la app encendido, el aviso va un poquito después y solo
        // suena si iOS cerró la app antes.
        Notices.shared.schedule(group: group, [notice(s, at: s.endAt.addingTimeInterval(settings.lockAlarm ? 1.5 : 0))])
    }
    // Permiso de avisos: se pide en el primer descanso.
    private func askOnce() {
        guard !Demo.on else { return }
        Task { [weak self] in
            guard await !Notices.shared.allowed(), await Notices.shared.askPermission(), let self, let s = self.state, s.pausedLeft == nil else { return }
            self.schedule(s)
        }
    }
}
