import GymTrackCore
import SwiftUI

// Qué rutina se está editando.
@MainActor
final class RutinasState: ObservableObject {
    static let shared = RutinasState()
    enum Editing: Identifiable {
        case new, edit(Routine)
        var id: Int { if case .edit(let r) = self { return r.id }; return -1 }
        var routine: Routine? { if case .edit(let r) = self { return r }; return nil }
    }
    @Published var editing: Editing?

    // Abre la rutina en Entrenar: ahí se ve primero y se empieza con el botón grande.
    func use(_ r: Routine) {
        guard !r.exerciseIds.isEmpty else { Router.shared.say("Esa rutina no tiene ejercicios."); return }
        WorkoutLinks.preview(r)
    }
}

enum RutinasStage: SectionStage {
    static func widgets() -> [StageSlot: StageWidget] {
        let routines = Store.shared.db.routines
        let count = Set(routines.flatMap(\.exerciseIds)).count
        let today = routines.filter { $0.isScheduled() }
        return [
            .tl: .stat("Rutinas", "\(routines.count)", "\(count) \(count == 1 ? "ejercicio" : "ejercicios")"),
            .tr: .stat("Hoy", today.isEmpty ? "Descanso" : today.map(\.name).joined(separator: " + "), today.isEmpty ? "sin rutina" : "toca"),
            .bl: .button("plus", "Nueva rutina", primary: true) { RutinasState.shared.editing = .new },
        ]
    }
    static func lens() -> StageLens {
        let totals = RutinasData.shared.totals
        return StageLens(text: Store.shared.db.routines.isEmpty ? "Creá una rutina para ver qué trabaja" : "Lo que trabajan tus rutinas",
                         paint: .heat(Heat.normalize(totals)),
                         onTap: { zone in StageState.shared.say(Heat.zoneText(totals, zone)) })
    }
}

struct RutinasPanel: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var state = RutinasState.shared
    @State private var deleting: Routine?
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 12) {
            if store.db.routines.isEmpty {
                EmptyNote(store.loading ? "Cargando tus rutinas…" : "No hay rutinas. Creá la primera y elegí sus ejercicios.")
            }
            ForEach(store.db.routines) { r in
                RoutineCard(routine: r, info: RutinasData.shared.info(r)) { deleting = r }
            }
            Button { state.editing = .new } label: { Label("Nueva rutina", systemImage: "plus") }.buttonStyle(.secondary)
        }
        .sheet(item: $state.editing) { e in RoutineEditor(routine: e.routine) }
        .alert("¿Eliminar la rutina «\(deleting?.name ?? "")»?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { r in
            Button("Eliminar", role: .destructive) { remove(r) }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in Text("Tus entrenos guardados no se tocan.") }
        .notice($problem)
        .task { await RutinasDemo.openEditor() }
    }

    private func remove(_ r: Routine) {
        Task {
            do {
                try await store.deleteRoutine(r.id)
                store.setSettings { RoutineDraft.forget(r.id, in: &$0) }
                Router.shared.say("Rutina eliminada")
            } catch { problem = "No pude eliminarla. \(RutError.text(error))" }
        }
    }
}

private struct RoutineCard: View {
    @Environment(\.pal) private var pal
    let routine: Routine
    let info: RutinasData.Info
    let delete: () -> Void

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(routine.name).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                    tags
                    if !info.muscles.isEmpty { Text(info.muscles.joined(separator: ", ")).font(.footnote).foregroundStyle(pal.muted) }
                }
                Spacer(minLength: 0)
                if !info.heat.isEmpty {
                    HStack(spacing: 2) {
                        BodyView(back: false, paint: .heat(info.heat), animate: false)
                        BodyView(back: true, paint: .heat(info.heat), animate: false)
                    }
                    .frame(width: 92, height: 86).accessibilityHidden(true)
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                ForEach(info.exercises, id: \.exercise.id) { e in
                    HStack(alignment: .firstTextBaseline) {
                        Text(e.name).font(.subheadline).lineLimit(1)
                        Spacer(minLength: 8)
                        if !e.goal.isEmpty { Text(e.goal).font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(pal.muted).lineLimit(1) }
                    }
                }
                if info.exercises.isEmpty { Text("Sin ejercicios").font(.subheadline).foregroundStyle(pal.muted) }
            }
            let how = RoutineSets.note(routine, settings: Store.shared.settings)
            if !how.isEmpty { Text(how).font(.footnote).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true) }
            let after = RoutinePlan.active(for: routine, settings: Store.shared.settings)?.nextText ?? ""
            if !after.isEmpty { Text(after).font(.footnote).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true) }
            if let q = FinDeCiclo.question(routine) { FinDeCiclo(routine: routine, question: q).id(q) }
            HStack(spacing: 8) {
                Button("Usar") { Haptics.tap(); RutinasState.shared.use(routine) }.buttonStyle(.primary)
                Button("Editar") { RutinasState.shared.editing = .edit(routine) }.buttonStyle(.secondary)
                Button(role: .destructive, action: delete) {
                    Image(systemName: "trash").foregroundStyle(pal.danger).frame(width: 46, height: 46).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Eliminar \(routine.name)")
            }
            .padding(.top, 2)
        }
    }

    @ViewBuilder private var tags: some View {
        let plan = RoutinePlan.active(for: routine, settings: Store.shared.settings)
        if !routine.days.isEmpty || plan != nil {
            HStack(spacing: 6) {
                if !routine.days.isEmpty { RutTag(routine.daysText, color: routine.isScheduled() ? pal.accent : pal.blue) }
                if let plan { RutTag(plan.short(), color: pal.orange) }
            }
        }
    }
}

// Fotos de prueba: "rutinas-editor", "rutinas-plan", "rutinas-ciclo", "rutinas-fin" y "rutinas-elegir".
@MainActor
enum RutinasDemo {
    static func openEditor() async {
        guard Demo.on, ["rutinas-panel", "rutinas-editor", "rutinas-plan", "rutinas-elegir", "rutinas-ciclo", "rutinas-fin"].contains(Demo.screen), RutinasState.shared.editing == nil else { return }
        let store = Store.shared
        guard var r = store.db.routines.first else { return }
        if Demo.screen == "rutinas-plan" { r.exerciseIds = Array(r.exerciseIds.prefix(1)) }     // para que el plan se vea en la foto
        if Demo.screen == "rutinas-fin" { putCycle(on: r, end: true); return }
        if Demo.screen == "rutinas-ciclo" {
            guard var leg = store.db.routines.first(where: { $0.name == "Pierna" }) else { return }
            leg.exerciseIds = [11, 13]
            putCycle(on: leg, end: false)
            try? await Task.sleep(nanoseconds: 700_000_000)
            RutinasState.shared.editing = .edit(leg)
            return
        }
        store.setSettings { s in
            s["routineSets"]["1"] = ["ex": ["1": ["sets": 4, "reps": "8-10", "n": "press de banca"], "2": ["sets": 3, "reps": "10-12", "n": "press inclinado con mancuernas"],
                                            "4": ["sets": 3, "reps": "15", "n": "elevaciones laterales"]]]
            s["routinePlans"][Demo.screen == "rutinas-plan" ? "1" : "3"] = RoutinePlan(enabled: true, refs: ["press de banca": 100]).json
        }
        guard Demo.screen != "rutinas-panel" else { return }
        try? await Task.sleep(nanoseconds: 700_000_000)
        RutinasState.shared.editing = .edit(r)
    }
    // Pone un ciclo listo en una rutina: en la semana 2, o recién terminado.
    static func putCycle(on r: Routine, end: Bool) {
        let store = Store.shared
        var d = RoutineDraft(r, settings: store.settings, index: store.index, catalog: store.db.exercises)
        d.planOn = true; d.use(ReadyCycle.find("volver")!, settings: store.settings)
        d.refs["sentadilla"] = 100; d.refs["press de banca"] = 100
        d.planStart = Dates.iso(Dates.addDays(Date(), end ? -43 : -8))
        store.setSettings { s in
            d.write(to: &s, routineId: r.id, workouts: store.db.workouts, units: store.units)
            s["routinePlans"][String(r.id)]["next"] = end ? [["smolovjr", "smolov"]] : ["sube"]
        }
    }
}
