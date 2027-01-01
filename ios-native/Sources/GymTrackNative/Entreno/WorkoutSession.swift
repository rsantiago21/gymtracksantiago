// El entreno en curso. Se guarda en el teléfono con cada cambio y vuelve solo
// si iOS cierra la app.
//
//   WorkoutSession.shared.start(routine:) / startBlank() / repeatWorkout(_:)
// se pueden llamar desde cualquier pantalla: muestran primero qué se va a
// hacer y el entreno (y su reloj) empieza recién con el botón grande Empezar.
import Combine
import GymTrackCore
import GymTrackShared
import SwiftUI
import UIKit

// Con qué se empieza.
enum StartPlan: Equatable {
    case routines([Routine]), blank, workout(Workout)
    var title: String {
        switch self {
        case .routines(let r): return r.map(\.name).joined(separator: " + ")
        case .blank: return "Entreno libre"
        case .workout(let w): return StartPlan.clean(w.name)
        }
    }
    // Nombre con que se guarda: "Empuje — 30/12".
    var draftName: String { self == .blank ? "Entrenamiento \(Dates.short(Date()))" : "\(title) — \(Dates.short(Date()))" }
    // Al repetir "Empuje — 12/12" no se acumulan las fechas.
    static func clean(_ name: String) -> String {
        name.replacingOccurrences(of: #"( — | )\d{1,2}/\d{1,2}$"#, with: "", options: .regularExpression)
    }
}

enum EntrenoSheet: Identifiable, Equatable {
    case ready(StartPlan), load, add, replace(UUID), zone(String), byMuscle, order, finish, rest, info(Exercise), recap(WorkoutRecap)
    var id: String {
        switch self {
        case .ready: return "ready"; case .load: return "load"; case .add: return "add"; case .replace: return "replace"; case .zone(let z): return "zone-\(z)"
        case .byMuscle: return "muscle"; case .order: return "order"; case .finish: return "finish"; case .rest: return "rest"; case .info(let e): return "info-\(e.id)"; case .recap: return "recap"
        }
    }
}

struct SwapChoice: Equatable { var block: UUID, from: Exercise, to: Exercise, done: Int }
struct RecordCard: Equatable, Identifiable { var id = UUID(); var title: String, name: String, detail: String, before: String }
struct WorkoutRecap: Equatable { var name: String; var blocks: [WorkoutBlock]; var minutes: Int; var records: [RecordCard]; var offline: Bool }

@MainActor
final class WorkoutSession: ObservableObject {
    static let shared = WorkoutSession()
    @Published private(set) var draft: WorkoutDraft?
    @Published var sheet: EntrenoSheet?
    @Published var askDiscard = false
    @Published private(set) var celebration: RecordCard?
    @Published private(set) var flash: Set<String> = []    // músculos que brillan al hacer un récord

    var isActive: Bool { draft != nil }
    var isPaused: Bool { draft?.isPaused ?? false }
    let rest = RestTimer.shared
    let hold = HoldRunner.shared                           // la serie por tiempo que corre
    @Published var askSwap: SwapChoice?                    // cambiar de ejercicio con series ya hechas
    private let store = Store.shared
    private var watching = Set<AnyCancellable>()
    private var loadedUser: String?
    private var face: UUID?

    // ---------- Guardado ----------
    // Un archivo por cuenta: si se cambia de usuario, cada uno conserva lo suyo.
    private func file(_ user: String?) -> String { "entreno-\(user ?? "local").json" }
    private func persist() {
        guard !Demo.on else { return }
        if let draft { Disk.write(draft, file(loadedUser)) } else { Disk.remove(file(loadedUser)) }
    }

    // Al abrir la app: el entreno que había quedado abierto.
    func restore() {
        LockScreenActions.shared.finishSet = { [weak self] in await self?.finishFromLockScreen() }
        LockScreenActions.shared.addRest = { [weak self] s in self?.rest.add(s); await WorkoutLive.flush() }
        rest.onChange = { [weak self] in self?.sync() }
        hold.onChange = { [weak self] in self?.sync() }
        hold.onDone = { [weak self] id, seconds in self?.held(id, seconds) }
        if Demo.on { loadDemo(); return }
        load(store.session?.userId)
        store.$session.map { $0?.userId }.removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] u in if let self, u != self.loadedUser { self.load(u) } }.store(in: &watching)
        // La pantalla bloqueada solo se puede crear con la app abierta: probar al volver.
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }.store(in: &watching)
        store.$settings.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.sync() }.store(in: &watching)
    }
    // Sin sesión (user nil) no se ve ninguno: el archivo queda para cuando vuelva a entrar.
    private func load(_ user: String?) {
        loadedUser = user
        hold.cancel()
        hintCache = [:]; face = nil
        closeCelebration()
        rest.onChange = {}
        var d = Disk.read(WorkoutDraft.self, file(user))
        // Se cerró justo al guardarlo: si ya está en el historial, no repetirlo.
        if let at = d?.finishedAt {
            if store.db.workouts.contains(where: { abs($0.date.timeIntervalSince(at)) < 0.01 }) { d = nil; Disk.remove(file(user)) } else { d?.finishedAt = nil }
        }
        draft = d
        if d != nil { rest.restore() } else { rest.stop() }
        rest.onChange = { [weak self] in self?.sync() }
        turnBody()
        sync()
    }
    // Todo cambio al entreno pasa por acá.
    func change(_ f: (inout WorkoutDraft) -> Void) {
        guard var d = draft else { return }
        f(&d)
        guard d != draft else { return }
        draft = d
        persist()
        turnBody()
        sync()
    }
    // Lo de afuera de la pantalla: pantalla bloqueada y brillo encendido.
    private func sync() {
        WorkoutLive.sync(self)
        let awake = isActive && store.settings.keepAwake
        if awake != keepingAwake { keepingAwake = awake; KeepAwake.set("entreno", awake) }
        if store.settings.lockAlarm != lockAlarm { lockAlarm = store.settings.lockAlarm; rest.rearm() }
    }
    private var keepingAwake = false, lockAlarm = false

    // ---------- Empezar ----------
    func start(routine: Routine) { open(.ready(.routines([routine]))) }
    func start(routines: [Routine]) { open(.ready(.routines(routines))) }
    func preview(_ routine: Routine) { start(routine: routine) }
    func startBlank() { open(.ready(.blank)) }
    func repeatWorkout(_ w: Workout) { open(.ready(.workout(w))) }

    // Abre una ventana del entreno, cerrando antes la que haya encima.
    func open(_ s: EntrenoSheet) {
        let router = Router.shared
        router.sheet = nil; router.full = nil
        // La ficha de un ejercicio y el tiempo de descanso se ven sin cambiar de sección.
        if case .info = s {} else if s != .rest, router.section != .entrenar { router.go(.entrenar, panel: false) }
        Task {
            sheet = nil
            await Self.waitClosed()
            sheet = s
        }
    }
    // Espera a que termine de cerrarse la ventana que había (2,4 s como mucho).
    static func waitClosed() async {
        for _ in 0..<40 where presenting { try? await Task.sleep(nanoseconds: 60_000_000) }
    }
    private static var presenting: Bool {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.contains { $0.presentedViewController != nil }
    }

    // Los ejercicios con que abriría ese plan (también para la vista previa).
    func blocks(_ plan: StartPlan, prefill: Bool) -> [DraftBlock] {
        switch plan {
        case .blank: return []
        case .routines(let list):
            return current(list).flatMap { r -> [DraftBlock] in
                var note = RoutineSets.note(r, settings: store.settings)        // "AMRAP 12 min": arriba del primero
                return exercises(r).compactMap { ex -> DraftBlock? in
                    let planned = RoutineReader.planned(ex, in: r, db: store.db, settings: store.settings)
                    if planned?.isRest == true { return nil }       // el ciclo dice que hoy no toca
                    var b = DraftBlock.make(ex, last: last(ex), planned: planned, prefill: prefill)
                    if !note.isEmpty, planned?.byHand != false { b.planInfo = [note, b.planInfo ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }
                    note = ""
                    return b
                }
            }
        case .workout(let w):
            // Las mismas series con sus pesos y reps, sin marcar.
            return w.ex.compactMap { b in
                guard let ex = b.exerciseId.flatMap({ store.index.byId[$0] }) ?? store.index.find(b.name) else { return nil }
                return DraftBlock(exercise: ex, sets: b.sets.isEmpty ? [DraftSet()] : b.sets.map { DraftSet($0) })
            }
        }
    }
    // Las rutinas como están ahora: al empezar un ciclo pueden cambiar de días.
    func current(_ list: [Routine]) -> [Routine] { list.map { r in store.db.routines.first { $0.id == r.id } ?? r } }
    // Los ejercicios de esas rutinas que hoy no tocan.
    func resting(_ list: [Routine]) -> [Exercise] {
        current(list).flatMap { r in exercises(r).filter { RoutineReader.planned($0, in: r, db: store.db, settings: store.settings)?.isRest == true } }
    }
    func exercises(_ r: Routine) -> [Exercise] { r.exerciseIds.compactMap { store.index.byId[$0] }.map { store.index.find($0.name) ?? $0 } }
    func last(_ ex: Exercise) -> [SetRecord]? {
        let k = ex.name.lowercased()
        for w in store.db.workouts { if let b = w.ex.first(where: { $0.name.lowercased() == k && !$0.sets.isEmpty }) { return b.sets } }
        return nil
    }

    // El botón grande. Con un entreno abierto: agrega al que hay o lo reemplaza.
    func begin(_ plan: StartPlan, prefill: Bool = true, replace: Bool) {
        guard sheet != nil else { return }                                    // segundo toque mientras se cierra: agregaría todo otra vez
        let list = blocks(plan, prefill: prefill)
        if draft != nil && !replace {
            change { $0.blocks += list }
        } else {
            close()
            var d = WorkoutDraft(name: plan.draftName)
            d.blocks = list
            draft = d
            persist(); turnBody(); sync()
        }
        Haptics.success()
        Router.shared.go(.entrenar, panel: false)
        sheet = nil
        if draft?.blocks.isEmpty == true { open(.add) }
    }
    // Agrega con las series de la última vez.
    func add(exercise ex: Exercise) { add([ex]) }
    func add(_ list: [Exercise]) {
        guard !list.isEmpty else { return }
        let new = list.map { DraftBlock.make($0, last: last($0)) }
        change { d in
            let empty = d.current == nil
            d.blocks += new
            if empty { d.currentId = new[0].sets[0].id }
        }
        Haptics.tap()
    }

    // ---------- Series ----------
    // Lo de la vez anterior por ejercicio, calculado una vez.
    private var hintCache: [UUID: (key: Int, hints: BlockHints)] = [:]
    func hints(_ b: DraftBlock) -> BlockHints {
        var h = Hasher()
        h.combine(store.version); h.combine(b.exercise.id); h.combine(b.sets.map(\.kind)); h.combine(b.sets.lazy.compactMap(\.target).first); h.combine(b.planInfo)
        let key = h.finalize()
        if let c = hintCache[b.id], c.key == key { return c.hints }
        let v = BlockHints.make(b, workouts: store.db.workouts, units: store.units)
        hintCache[b.id] = (key, v)
        return v
    }
    func prev(_ id: UUID) -> SetRecord? {
        guard let d = draft, let s = d.find(id) else { return nil }
        return hints(d.blocks[s.block]).prev(s.set)
    }
    func canFinish(_ id: UUID) -> Bool { draft?.canFinish(id, prev: prev(id)) ?? false }

    // El ✓ de una serie: la marca, arranca el descanso y pasa a la siguiente.
    @discardableResult
    func toggle(_ id: UUID) -> Bool {
        // El ✓ de la serie que está contando es "ya está": anota lo que se aguantó.
        if let h = hold.state { if h.setId == id { hold.stop(); return true } else { hold.cancel() } }
        guard let d = draft, let at = d.find(id) else { return false }
        let p = prev(id), block = d.blocks[at.block]
        var result = WorkoutDraft.Toggle.missing
        change { result = $0.toggle(id, prev: p); if result == .done { $0.resume() } }
        switch result {
        case .missing:
            Router.shared.say(block.type == "cardio" ? "Anotá los minutos primero" : block.type == "time" ? "Anotá los segundos primero" : block.type == "reps" ? "Anotá las reps primero" : "Anotá el peso y las reps primero")
            return false
        case .undone: Haptics.tap()
        case .done:
            Haptics.thump()
            checkRecord(id)
            if let c = draft?.current, let next = draft?.blocks[c.block].exercise {
                rest.start(seconds: store.settings.restSeconds(block.exercise.id), exerciseId: block.exercise.id, label: store.name(next))
            } else { rest.stop() }                                            // era la última
        }
        return true
    }
    // ---------- Serie por tiempo ----------
    func startHold(_ id: UUID) {
        guard let d = draft, let at = d.find(id), !d.blocks[at.block].sets[at.set].done else { return }
        Keyboard.close()
        if d.isPaused { togglePause() }
        rest.stop()
        change { $0.currentId = id }
        let s = d.blocks[at.block].sets[at.set]
        hold.start(id, seconds: WorkoutDraft.filled(s, type: "time", prev: prev(id))?.sec)
        Haptics.thump()
    }
    private func held(_ id: UUID, _ seconds: Int) {
        change { $0.update(id) { $0.sec = seconds } }
        toggle(id)
    }

    // ---------- Calentamiento ----------
    func warmup(_ b: DraftBlock) -> [Warmup.Step] {
        guard let d = draft else { return [] }
        let h = hints(b), gear = store.db.meta.first { $0.exerciseId == b.exercise.id }?.equipment ?? ""
        return d.warmup(for: b.id, prev: h.prev, equipment: gear, units: store.units)
    }
    // Para el cuadro: solo si esos músculos todavía no trabajaron hoy.
    func coldWarmup(_ b: DraftBlock) -> [Warmup.Step] {
        let steps = warmup(b)
        guard !steps.isEmpty, let d = draft else { return [] }
        let heat = BodyData.shared.heat
        let done = d.blocks.filter { $0.id != b.id && $0.doneCount > 0 }.map { heat.shares($0.exercise) }
        return Warmup.alreadyWarm(heat.shares(b.exercise), done: done) ? [] : steps
    }
    func addWarmup(_ b: DraftBlock) {
        let steps = warmup(b)
        change { $0.addWarmup(steps, to: b.id, units: store.units) }
        Haptics.tap()
    }

    // ---------- Cambiar ejercicio ----------
    func similar(_ ex: Exercise) -> [Swap.Match] {
        var uses: [Int: Int] = [:]
        for w in store.db.workouts { for b in w.ex { if let id = b.exerciseId { uses[id, default: 0] += 1 } } }
        let heat = BodyData.shared.heat
        return Swap.similar(to: ex, in: store.db.exercises.filter { !store.index.isArchived($0.id) }, skip: Set(draft?.blocks.map(\.exercise.id) ?? []), uses: uses) { heat.shares($0) }
    }
    func swap(_ id: UUID, to ex: Exercise) {
        guard let b = draft?.blocks.first(where: { $0.id == id }), b.exercise.id != ex.id else { return }
        guard b.doneCount > 0 else { hold.cancel(); change { $0.replace(id, with: ex, last: last(ex)) }; return }
        // Con series hechas se pregunta, cuando la lista termine de cerrarse.
        Task { try? await Task.sleep(nanoseconds: 300_000_000); await Self.waitClosed(); askSwap = SwapChoice(block: id, from: b.exercise, to: ex, done: b.doneCount) }
    }
    func answerSwap(_ c: SwapChoice, all: Bool) {
        hold.cancel()
        change { if all { $0.replace(c.block, with: c.to, last: last(c.to)) } else { $0.split(c.block, with: c.to, last: last(c.to)) } }
        Haptics.tap()
    }

    private var lockTap = Date.distantPast
    private func finishFromLockScreen() async {
        // Dos toques seguidos en la pantalla bloqueada no marcan dos series.
        if abs(Date().timeIntervalSince(lockTap)) > 1.5, let d = draft, let c = d.current {
            lockTap = Date()
            toggle(d.blocks[c.block].sets[c.set].id)
        }
        await WorkoutLive.flush()
    }

    // ---------- Récords ----------
    private func checkRecord(_ id: UUID) {
        guard let d = draft, let at = d.find(id), let (hit, mark) = d.record(id, workouts: store.db.workouts) else { return }
        change { $0.update(id) { $0.recordShown = "\(mark.w)x\(mark.reps)" } }
        let ex = d.blocks[at.block].exercise
        guard UIApplication.shared.applicationState == .active else { return }
        celebrate(card(ex, hit, mark), zones: Set((BodyData.shared.heat.shares(ex) ?? [:]).filter { $0.value >= 0.15 }.keys.map { $0.hasPrefix("chest") ? "chest" : $0 }))
    }
    private func card(_ ex: Exercise, _ hit: Records.Hit, _ mark: Records.Mark) -> RecordCard {
        let u = store.units
        func text(_ w: Double, _ r: Int) -> String { w > 0 ? "\(u.fine(w)) \(u.label) × \(r)" : "\(r) reps" }
        return RecordCard(title: hit.kind == .weight ? "¡Récord de peso!" : "¡Récord de reps!", name: store.name(ex), detail: text(mark.w, mark.reps),
                          before: hit.prevReps > 0 ? "Antes: \(text(hit.prevW, hit.prevReps))" : "")
    }
    func celebrate(_ card: RecordCard, zones: Set<String>) {
        celebration = card; flash = zones
        Haptics.success()
        if Demo.on { return }                                                 // que salga en la foto
        Task {
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if celebration?.id == card.id { flash = [] }
            try? await Task.sleep(nanoseconds: 800_000_000)
            if celebration?.id == card.id { celebration = nil }
        }
    }
    func closeCelebration() { celebration = nil; flash = [] }

    // ---------- Pausar, terminar, descartar ----------
    func togglePause() {
        hold.cancel()
        if isPaused { change { $0.resume() }; rest.resume() } else { change { $0.pause() }; rest.pause() }
        Haptics.tap()
    }
    // Terminar: si hay algo marcado, primero se ve el resumen.
    func askFinish() {
        guard let d = draft else { return }
        if d.finished().isEmpty { Router.shared.say("Marcá al menos una serie como hecha antes de terminar") } else { Keyboard.close(); open(.finish) }
    }
    func finish() {
        guard var d = draft else { return }
        let blocks = d.finished()
        guard !blocks.isEmpty else { return }
        let now = Date(), minutes = Int((d.elapsed(now) / 60).rounded())
        let name = d.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let records = d.records(workouts: store.db.workouts).map { card($0.exercise, $0.hit, $0.mark) }     // antes de guardar este
        // La hora de fin queda anotada antes: si la app se cierra a mitad, no se pierde ni se repite.
        d.finishedAt = now
        draft = d
        persist()
        GymHealth.shared.save(name: name.isEmpty ? "Entrenamiento" : name, blocks: blocks, end: now, seconds: d.elapsed(now))
        store.saveWorkout(name: name.isEmpty ? "Entrenamiento" : name, blocks: blocks, durationMinutes: minutes > 0 ? minutes : nil, performedAt: now)
        let recap = WorkoutRecap(name: name.isEmpty ? "Entrenamiento" : name, blocks: blocks, minutes: minutes, records: records, offline: !store.online)
        close()
        Router.shared.panelUp = false
        open(.recap(recap))
    }
    func discard() {
        close()
        Router.shared.panelUp = false
        Router.shared.say("Entreno descartado")
    }
    private func close() {
        hold.cancel()
        draft = nil
        hintCache = [:]; face = nil
        closeCelebration()
        persist()
        rest.stop()
        sync()
    }

    // Girar la silueta al lado que más trabaja el ejercicio actual.
    private func turnBody() {
        guard let d = draft, let c = d.current else { return }
        let b = d.blocks[c.block]
        guard face != b.id else { return }
        face = b.id
        guard let s = BodyData.shared.heat.shares(b.exercise) else { return }
        let back = s.filter { Zones.view($0.key) == "back" }.values.reduce(0, +)
        StageState.shared.back = back > s.values.reduce(0, +) - back
    }

    // ---------- Fotos de prueba ----------
    private func loadDemo() {
        guard Demo.screen.contains("curso"), let r = store.db.routines.last else { return }
        var d = WorkoutDraft(name: StartPlan.routines([r]).draftName, startedAt: Date().addingTimeInterval(-23 * 60))
        d.blocks = blocks(.routines([r]), prefill: true)
        for (i, b) in d.blocks.prefix(2).enumerated() { for s in b.sets.prefix(i == 0 ? 9 : 1) { d.toggle(s.id, prev: nil) } }
        draft = d
        turnBody()
        // La rutina de prueba no trae ninguna serie por tiempo.
        if Demo.screen.hasSuffix("contador") || Demo.screen.hasSuffix("plancha"), let e = store.db.exercises.first(where: { $0.type == "time" }) {
            d.blocks.append(DraftBlock(exercise: e, sets: (0..<3).map { _ in DraftSet(target: .init(sec: 45)) }))
        }
        if Demo.screen.hasSuffix("contador"), let b = d.blocks.first(where: { $0.type == "time" }) {
            d.select(block: b.id); draft = d
            hold.start(b.sets[0].id, seconds: 45, demo: 20)
            return
        }
        if let name = ["calentar": "Press militar", "plancha": "Plancha"].first(where: { Demo.screen.hasSuffix($0.key) })?.value, let b = d.blocks.first(where: { $0.exercise.name == name }) { d.select(block: b.id); draft = d; return }
        rest.start(seconds: 90, label: d.current.map { store.name(d.blocks[$0.block].exercise) } ?? "")
    }
}
