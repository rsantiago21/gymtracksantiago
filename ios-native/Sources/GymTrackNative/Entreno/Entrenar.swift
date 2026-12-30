// Entrenar: lo que va alrededor de la silueta y dentro del panel.
import GymTrackCore
import SwiftUI

// Cuentas de la pantalla, hechas una vez por cambio de datos (y por día).
@MainActor
enum EntrenoHome {
    struct Info {
        var today: [Routine] = []          // rutinas de hoy
        var doneToday: [Workout] = []
        var title = "", subtitle = "", empty = ""
        var totals: [String: Double] = [:]
        var heat: [String: Double] = [:]
        var week = Progression.week([])
    }
    private static var cache: (key: String, info: Info)?

    // scheduledDay puede traer varios días: "monday,thursday".
    static func routines(_ all: [Routine], on date: Date) -> [Routine] {
        let key = Dates.dayKey(date)
        return all.filter { ($0.scheduledDay ?? "").split(separator: ",").contains { $0.trimmingCharacters(in: .whitespaces) == key } }
    }
    static var info: Info {
        let store = Store.shared, now = Date(), key = "\(store.version)|\(Dates.iso(now))"
        if let c = cache, c.key == key { return c.info }
        var i = Info()
        i.today = routines(store.db.routines, on: now)
        i.doneToday = store.db.workouts.filter { Dates.calendar.isDate($0.date, inSameDayAs: now) }
        i.week = Progression.week(store.db.workouts, now: now)
        let heat = BodyData.shared.heat
        if !i.doneToday.isEmpty {
            i.title = "Trabajado hoy"; i.subtitle = "Series de hoy repartidas por músculo"
            i.totals = heat.sets(blocks: i.doneToday.flatMap(\.ex))
        } else if !i.today.isEmpty {
            i.title = "Hoy trabajás"; i.subtitle = "Según las series de tu rutina de hoy"
            i.totals = heat.sets(blocks: planned(i.today))
        } else {
            i.title = "Últimos 7 días"; i.subtitle = "Lo que trabajaste esta semana"; i.empty = "Todavía no hay series en los últimos 7 días."
            i.totals = BodyData.shared.weekSets
        }
        i.heat = Heat.normalize(i.totals)
        cache = (key, i)
        return i
    }
    // Series que se van a hacer: las de la rutina, o las de la última vez, o 3.
    private static func planned(_ routines: [Routine]) -> [WorkoutBlock] {
        let store = Store.shared, session = WorkoutSession.shared
        return routines.flatMap { r in session.exercises(r).map { ex in
            let n = RoutineReader.planned(ex, in: r, db: store.db, settings: store.settings)?.sets ?? session.last(ex)?.count ?? 3
            return WorkoutBlock(exerciseId: ex.id, name: ex.name, muscleGroup: ex.muscleGroup, radarGroup: ex.radarGroup, type: ex.type, sets: Array(repeating: SetRecord(), count: n))
        } }
    }
    // "Empezar rutina": la de hoy, o la lista para elegir. Siempre se ve antes de empezar.
    static func startToday() {
        let i = info
        if i.today.isEmpty || !i.doneToday.isEmpty { WorkoutSession.shared.open(.load) } else { WorkoutSession.shared.start(routines: i.today) }
    }
}

enum EntrenarStage: SectionStage {
    static func widgets() -> [StageSlot: StageWidget] {
        let session = WorkoutSession.shared, router = Router.shared
        if let d = session.draft {
            return [.tl: next(d), .tr: lastTime(d, session),
                    .bl: .button("plus", "Ejercicio") { session.open(.add) },
                    .br: .button("checkmark", "Terminar", primary: true) { session.askFinish() }]
        }
        return [.tl: .button("play.fill", "Empezar rutina", primary: true) { EntrenoHome.startToday() },
                .ml: .button("point.topleft.down.to.point.bottomright.curvepath", "Rutas") { router.full = .rutas },
                .bl: .button("lungs", "Apnea") { router.full = .apnea },
                .tr: .button("list.bullet", "Cargar rutina") { session.open(.load) },
                .mr: .button("plus", "Entreno\nlibre") { session.startBlank() },
                .br: .button("clock.arrow.circlepath", "Historial") { router.sheet = .historial }]
    }

    // Lo que sigue en la rutina.
    private static func next(_ d: WorkoutDraft) -> StageWidget {
        guard let i = d.nextBlock else { return .stat("Sigue", "—", d.blocks.isEmpty ? "sin ejercicios" : d.current != nil ? "es el último" : "todo hecho") }
        let n = d.blocks[i].sets.count
        return .stat("Sigue", Store.shared.name(d.blocks[i].exercise), "\(n) \(n == 1 ? "serie" : "series")")
    }
    // La mejor serie de la última vez en el ejercicio actual.
    private static func lastTime(_ d: WorkoutDraft, _ session: WorkoutSession) -> StageWidget {
        let u = Store.shared.units, label = "La última vez"
        guard let c = d.current else {
            let v = u.display(d.summary.volume)
            return .stat("Volumen", v >= 10_000 ? "\(Num.text(v / 1000))k" : Num.grouped(v), u.label)
        }
        let h = session.hints(d.blocks[c.block]), ago = h.date.map { Dates.ago($0) } ?? ""
        let prev = h.prev.compactMap { $0 }.filter { $0.w > 0 || $0.reps > 0 || ($0.durationSec ?? 0) > 0 }
        guard let best = prev.max(by: { $0.w * Double(max(1, $0.reps)) < $1.w * Double(max(1, $1.reps)) }) else { return .stat(label, "—", "sin registro") }
        if best.w > 0 { return .stat(label, "\(u.fine(best.w)) × \(best.reps)", [u.label, ago].filter { !$0.isEmpty }.joined(separator: " · ")) }
        return .stat(label, SetText.short(best, type: d.blocks[c.block].type, u), ago)
    }

    static func lens() -> StageLens {
        let session = WorkoutSession.shared
        if let d = session.draft {
            let ex = d.current.map { d.blocks[$0.block].exercise } ?? d.blocks.last?.exercise
            // Con todo hecho, lo trabajado en este entreno.
            let heat = BodyData.shared.heat
            let paint = d.current == nil && !d.blocks.isEmpty ? heat.sets(blocks: d.finished()) : ex.flatMap { heat.shares($0) } ?? [:]
            let text = d.current == nil && !d.blocks.isEmpty ? "Lo de este entreno" : ex.map { "Ahora: \(Store.shared.name($0))" } ?? "Tocá un músculo para agregar un ejercicio"
            return StageLens(text: text, paint: .heat(Heat.normalize(paint)), selected: session.flash) { session.open(.zone($0)) }
        }
        let i = EntrenoHome.info
        return StageLens(text: i.title, paint: .heat(i.heat)) { StageState.shared.say(Heat.zoneText(i.totals, $0)) }
    }
}

struct EntrenarPanel: View {
    @ObservedObject private var session = WorkoutSession.shared
    var body: some View {
        if let d = session.draft { TrainingPanel(draft: d) } else { HomePanel() }
    }
}

// ---------- Sin entreno ----------
private struct HomePanel: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    var body: some View {
        let i = EntrenoHome.info
        VStack(alignment: .leading, spacing: 14) {
            TodayCard(info: i)
            ApneaTodayCard()
            Card {
                SectionTitle(i.title)
                Text(i.subtitle).font(.footnote).foregroundStyle(pal.muted)
                if i.totals.isEmpty { EmptyNote(i.empty.isEmpty ? "Sin músculos que mostrar." : i.empty) } else { MuscleList(totals: i.totals) }
            }
            WeekCard(week: i.week, units: store.units)
            if !store.db.workouts.isEmpty { LastWorkouts(list: Array(store.db.workouts.prefix(3)), units: store.units) }
        }
    }
}

private struct TodayCard: View {
    @Environment(\.pal) private var pal
    let info: EntrenoHome.Info
    var body: some View {
        Card {
            if !info.doneToday.isEmpty {
                eyebrow("HOY"); Text("Ya entrenaste hoy").font(.title3.bold())
                Text("Podés ver el historial o descansar. Mañana toca de nuevo.").font(.subheadline).foregroundStyle(pal.muted)
            } else if !info.today.isEmpty {
                eyebrow("HOY TOCA"); Text(info.today.map(\.name).joined(separator: " + ")).font(.title3.bold())
                Text(info.today.flatMap { WorkoutSession.shared.exercises($0) }.map { Store.shared.name($0) }.joined(separator: " · ")).font(.subheadline).foregroundStyle(pal.muted)
                Button { EntrenoHome.startToday() } label: { Label("Empezar rutina", systemImage: "play.fill") }.buttonStyle(.primary)
            } else {
                eyebrow("HOY"); Text("Día de descanso").font(.title3.bold())
                Text("No hay rutina programada para hoy. Podés hacer un entreno libre y agregar ejercicios sobre la marcha, o cargar una rutina.").font(.subheadline).foregroundStyle(pal.muted)
                HStack(spacing: 10) {
                    Button("Cargar rutina") { WorkoutSession.shared.open(.load) }.buttonStyle(.secondary)
                    Button("Entreno libre") { WorkoutSession.shared.startBlank() }.buttonStyle(.secondary)
                }
            }
        }
    }
    private func eyebrow(_ t: String) -> some View { Text(t).font(.caption.weight(.heavy)).tracking(1).foregroundStyle(pal.accent) }
}

private struct WeekCard: View {
    @Environment(\.pal) private var pal
    let week: Progression.Week
    let units: Units
    var body: some View {
        let c = week.current, p = week.previous
        Card {
            SectionTitle("Esta semana", note: "contra la pasada, a esta altura")
            HStack(alignment: .top) {
                cell("Entrenos", "\(c.count)", Double(c.count - p.count))
                cell("Series", "\(c.sets)", Double(c.sets - p.sets))
                cell("Volumen (\(units.label))", Num.grouped(units.display(c.volume)), units.display(c.volume) - units.display(p.volume))
            }
            if !week.records.isEmpty {
                Text("Récords").font(.caption).foregroundStyle(pal.muted).padding(.top, 2)
                ForEach(week.records.prefix(4), id: \.name) { r in
                    HStack(spacing: 8) {
                        Image(systemName: "trophy.fill").font(.footnote).foregroundStyle(pal.accent)
                        Text(Store.shared.index.find(r.name).map { Store.shared.name($0) } ?? r.name).font(.subheadline).lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(units.fine(r.w)) \(units.label) × \(r.reps)").font(.subheadline.bold().monospacedDigit())
                    }
                }
            }
        }
    }
    private func cell(_ label: String, _ value: String, _ delta: Double) -> some View {
        let n = delta.rounded()
        return StatCell(label: label, value: value, sub: n == 0 ? "igual" : (n > 0 ? "+" : "−") + Num.grouped(abs(n)), subColor: n > 0 ? pal.green : nil)
    }
}

private struct LastWorkouts: View {
    @Environment(\.pal) private var pal
    let list: [Workout]
    let units: Units
    var body: some View {
        Card {
            SectionTitle("Últimos entrenos")
            ForEach(list) { w in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(w.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            if w.pending { Text("por subir").font(.caption2.bold()).foregroundStyle(pal.orange) }
                        }
                        Text(detail(w)).font(.caption).foregroundStyle(pal.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button("Repetir") { WorkoutSession.shared.repeatWorkout(w) }.buttonStyle(SecondaryButton(wide: false))
                }
            }
            Button("Ver historial") { Router.shared.sheet = .historial }.buttonStyle(.secondary)
        }
    }
    private func detail(_ w: Workout) -> String {
        [Dates.ago(w.date), "\(w.workSetCount) series", w.durationMinutes.map { "\($0) min" } ?? "", w.volume > 0 ? "\(Num.grouped(units.display(w.volume))) \(units.label)" : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
