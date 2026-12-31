// La sesión en marcha: pitidos y voz con la app abierta, avisos del iPhone con
// la pantalla bloqueada. Todo sale de la hora real (ApneaRun), y queda en un
// archivo: si iOS cierra la app, al abrirla sigue donde va.
import Foundation
import GymTrackCore
import UIKit

enum ApneaOutcome: Equatable {
    case record(ApneaRecord, previous: ApneaRecord?)
    case table(ApneaSession)
    case tooShort
}

@MainActor
final class ApneaRunner: ObservableObject {
    static let shared = ApneaRunner()
    @Published private(set) var run: ApneaRun?
    @Published var outcome: ApneaOutcome?
    @Published private(set) var noticesOff = false         // sin permiso de avisos

    private var cues: [(at: Date, kind: ApneaCue.Kind)] = []
    private var loop: Task<Void, Never>?
    private static let file = "apnea-sesion.json", group = "apnea"

    private var voice: Bool { ApneaStore.shared.data.prefs.voice }
    private var visible: Bool { UIApplication.shared.applicationState != .background }
    // Durante la sesión la app sigue despierta con el teléfono bloqueado (un
    // silencio mezclado con la música, que no la pausa: CueAudio.shared.hold), para
    // cambiar de fase en la pantalla bloqueada. En pausa y al terminar, se suelta.
    var keepAlive: ((Bool) -> Void)?
    // "Sonido continuo con pantalla bloqueada" de Ajustes: con eso suena ella
    // misma; apagado, suenan los avisos del iPhone.
    private var lockSound: Bool { keepAlive != nil && Store.shared.settings["lockAlarmOn"].bool == true }
    private var audible: Bool { visible || lockSound }
    private var watching: NSObjectProtocol?

    // MARK: - Empezar y seguir

    func startTable(_ type: ApneaType) {
        let store = ApneaStore.shared
        guard let rec = store.current else { return }
        start(ApneaRun(table: type, record: rec.sec, rounds: store.rounds(type)))
    }
    func startRecord() { start(ApneaRun(prepSec: ApneaStore.shared.data.prefs.prepSec)) }

    private func start(_ r: ApneaRun) {
        guard run == nil else { return }
        outcome = nil
        run = r
        begin(at: r.phaseStart)
        announce()
        Task { [weak self] in
            var ok = await Notices.shared.allowed()
            if !ok { ok = await Notices.shared.askPermission(); if ok { self?.arm(Date()) } }
            self?.noticesOff = !ok && !Demo.on
        }
    }
    private func begin(at now: Date) {
        KeepAwake.set("apnea", true)
        save()
        if let run { ApneaLive.sync(run) }
        arm(now)
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
        }
    }

    // Al abrir la app: si había una sesión en marcha, seguirla o guardarla.
    func restore() {
        // La pantalla bloqueada solo se puede crear con la app abierta: probar al volver.
        if watching == nil {
            watching = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.cameBack() }
            }
        }
        guard !Demo.on, run == nil else { return }
        guard var r = Disk.read(ApneaRun.self, Self.file) else { ApneaLive.end(); return }
        let now = Date()
        r.advance(now)
        if let p = r.pausedAt, now.timeIntervalSince(p) > 6 * 3600 { r.stop(p) }
        // Una prueba de récord de más de 15 minutos quedó olvidada: no es un récord.
        if r.phase?.kind == .open, r.elapsed(now) > 900 { r.stop(now) }
        run = r
        if r.isOver {
            finish(r, now: now)
            if now.timeIntervalSince(r.endedAt ?? now) > 3600 { outcome = nil }
        } else {
            begin(at: now)
            Router.shared.full = .apnea
        }
    }
    private func cameBack() {
        if let run { ApneaLive.sync(run) } else { Notices.shared.cancel(group: Self.group) }     // el aviso de que terminó ya se vio
    }
    private func save() { if let run, !Demo.on { Disk.write(run, Self.file) } }

    // MARK: - El reloj

    private func tick() {
        guard var r = run else { return }
        let now = Date()
        while let c = cues.first, c.at <= now {
            cues.removeFirst()
            guard now.timeIntervalSince(c.at) < 0.8 else { continue }   // lo viejo ya lo avisó el iPhone
            play(c.kind, r)
            if lockSound && !visible && Self.notice(c.kind) != nil { schedule(now) }   // ya sonó: quitar su aviso
        }
        guard r.advance(now) else { return }
        run = r
        if r.isOver { finish(r, now: now); return }
        save()
        ApneaLive.sync(r)
        if now.timeIntervalSince(r.phaseStart) < 1.5 { announce() }
    }

    // MARK: - Botones

    func breathed() {
        guard var r = run else { return }
        let now = Date()
        guard r.breathed(now) else { return }
        run = r
        if r.isOver { finish(r, now: now); return }
        save(); arm(now); announce(); ApneaLive.sync(r)
    }
    func togglePause() {
        guard var r = run else { return }
        let now = Date()
        r.togglePause(now)
        run = r
        if r.isOver { finish(r, now: now); return }
        save()
        CueAudio.shared.stopSpeaking()
        arm(now)
        ApneaLive.sync(r)
    }
    func markContraction() {
        guard var r = run else { return }
        r.markContraction()
        run = r
        save()
        Haptics.thump()
    }
    func stop() {
        guard var r = run else { return }
        let now = Date()
        r.stop(now)
        run = r
        CueAudio.shared.stopSpeaking()
        finish(r, now: now)
    }

    // MARK: - Terminar

    private func finish(_ r: ApneaRun, now: Date) {
        loop?.cancel(); loop = nil
        cues = []
        let store = ApneaStore.shared, fresh = now.timeIntervalSince(r.endedAt ?? now) < 1.5
        // Bloqueada y sin sonar ella misma, el "Terminaste" lo da el aviso del iPhone, que sale justo ahora.
        if audible || r.stopped || !fresh { Notices.shared.cancel(group: Self.group) }
        KeepAwake.set("apnea", false)
        ApneaLive.end()
        keepAlive?(false)
        if let rec = r.newRecord {
            let before = store.best
            store.update { $0.add(rec) }
            outcome = .record(rec, previous: before)
            if voice && fresh { speak(Apnea.spoken(rec.sec)) }
        } else if let s = r.session {
            store.update { $0.add(s) }
            outcome = .table(s)
            if !r.stopped && voice && fresh { speak("Terminaste. Respira normal") }
        } else {
            outcome = r.table == nil && !r.stopped ? .tooShort : nil
        }
        if fresh && !r.stopped { Haptics.success() }
        run = nil
        Disk.remove(Self.file)                     // recién ahora, con la sesión ya guardada
    }

    // MARK: - Avisos

    // Vuelve a armar los pitidos y los avisos desde este momento.
    private func arm(_ now: Date) {
        guard let r = run else { return }
        cues = r.cues(now)
        keepAlive?(!r.isPaused)
        schedule(now)
    }
    private func schedule(_ now: Date) {
        // Si la app misma suena, el aviso va un poquito después: solo se oye si iOS la cerró.
        let late = lockSound ? 1.5 : 0
        let items = cues.compactMap { c -> Notices.Item? in
            guard c.at.timeIntervalSince(now) > 1, let t = Self.notice(c.kind) else { return nil }
            return Notices.Item(at: c.at.addingTimeInterval(late), title: t.0, body: t.1)
        }
        if items.isEmpty { Notices.shared.cancel(group: Self.group) } else { Notices.shared.schedule(group: Self.group, items) }
    }
    private static func notice(_ k: ApneaCue.Kind) -> (String, String)? {
        switch k {
        case .hold: return ("Aguanta", "Empieza la apnea")
        case .breathe: return ("Respira", "Termina la apnea")
        case .ten: return ("Faltan 10 segundos", "Preparate para aguantar")
        case .end: return ("Terminaste", "Respira normal")
        case .tick, .minute: return nil
        }
    }

    private func announce() {
        guard audible, let r = run, let ph = r.phase else { return }
        if ph.isHold { Haptics.thump() } else { Haptics.tap() }
        if voice { speak(r.phrase) }
    }
    private func speak(_ text: String) {
        guard audible else { return }
        CueAudio.shared.speak(text, language: "es-ES", rate: 1.05)
    }
    private func play(_ kind: ApneaCue.Kind, _ r: ApneaRun) {
        guard audible else { return }
        CueAudio.shared.playTones(Self.tones(kind), volume: 0.35)
        if kind == .ten && voice { speak(r.phase?.kind == .prep ? "Diez segundos. Preparate" : "Diez segundos") }
    }
    private static func tones(_ k: ApneaCue.Kind) -> [CueAudio.Tone] {
        func t(_ d: Double, _ f: Double, _ l: Double) -> CueAudio.Tone { CueAudio.Tone(delay: d, frequency: f, length: l) }
        switch k {
        case .hold: return [t(0, 520, 0.7)]
        case .breathe: return [t(0, 990, 0.16), t(0.25, 990, 0.16)]
        case .ten: return [t(0, 880, 0.12)]
        case .tick: return [t(0, 1250, 0.07)]
        case .minute: return [t(0, 700, 0.09)]
        case .end: return [t(0, 880, 0.4), t(0.55, 880, 0.4), t(1.1, 1320, 0.6)]
        }
    }

    // Solo para las fotos de prueba: una sesión por la mitad, andando de verdad.
    func demoSession() {
        let store = ApneaStore.shared
        guard Demo.on, let rec = store.current else { return }
        var r = ApneaRun(table: .co2, record: rec.sec, rounds: store.rounds(.co2), now: Date().addingTimeInterval(-470))
        r.advance()
        run = r
        begin(at: Date())
    }
}
