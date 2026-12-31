// Antes de empezar: la lista de rutinas, lo que trae la elegida y un botón
// grande Empezar. Nada empieza hasta tocarlo. Sin X: "Volver" alcanza.
import GymTrackCore
import SwiftUI

struct StartSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var plan: StartPlan?
    @State private var fromList = false
    init(plan: StartPlan?) { _plan = State(initialValue: plan) }

    var body: some View {
        Group {
            if let plan {
                ReadyView(plan: plan) { if fromList { withAnimation { self.plan = nil } } else { dismiss() } }
            } else {
                RoutineList(pick: { r in fromList = true; withAnimation { plan = .routines([r]) } }, back: { dismiss() })
            }
        }
        .themed()
        .presentationDetents(plan == .blank ? [.medium] : [.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(26)
    }
}

private struct RoutineList: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    let pick: (Routine) -> Void
    let back: () -> Void
    var body: some View {
        let today = Set(EntrenoHome.routines(store.db.routines, on: Date()).map(\.id))
        let list = store.db.routines.filter { today.contains($0.id) } + store.db.routines.filter { !today.contains($0.id) }
        VStack(spacing: 0) {
            Text("Cargar rutina").font(.title2.bold()).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.top, 26).padding(.bottom, 10)
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(list) { r in row(r, today: today.contains(r.id)) }
                    if list.isEmpty {
                        EmptyNote("No tenés rutinas guardadas.")
                        Button("Crear una rutina") { back(); Router.shared.go(.rutinas, panel: false) }.buttonStyle(.secondary)
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 16)
            }
            Button("Volver", action: back).buttonStyle(.secondary).padding(.horizontal, 18).padding(.vertical, 12)
        }
        .background(pal.bg.ignoresSafeArea())
    }
    private func row(_ r: Routine, today: Bool) -> some View {
        let n = WorkoutSession.shared.exercises(r).count
        let days = (r.scheduledDay ?? "").split(separator: ",").map { Dates.dayLabel($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }.joined(separator: ", ")
        return Button { Haptics.tap(); pick(r) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.name).font(.headline).multilineTextAlignment(.leading)
                    Text([days, "\(n) \(n == 1 ? "ejercicio" : "ejercicios")"].filter { !$0.isEmpty }.joined(separator: " · ")).font(.footnote).foregroundStyle(pal.muted)
                }
                Spacer(minLength: 6)
                if today { Text("Hoy").font(.caption.bold()).foregroundStyle(pal.onAccent).padding(.horizontal, 9).padding(.vertical, 4).background(pal.accent, in: Capsule()) }
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(pal.muted)
            }
            .padding(14).frame(minHeight: 60)
            .background(pal.panel, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(today ? pal.accent.opacity(0.6) : pal.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct ReadyView: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var session = WorkoutSession.shared
    @ObservedObject private var store = Store.shared
    let plan: StartPlan
    let back: () -> Void
    @State private var prefill = true
    @State private var info: Exercise?
    @State private var askReplace = false

    var body: some View {
        let list = session.blocks(plan, prefill: prefill)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(plan.title).font(.title.bold())
                        Text(subtitle(list)).font(.subheadline).foregroundStyle(pal.muted)
                    }
                    if !list.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.offset) { i, b in
                                if i > 0 { Divider().overlay(pal.line) }
                                row(i, b)
                            }
                        }
                        .padding(.horizontal, 12)
                        .background(pal.panel, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(pal.line, lineWidth: 1))
                    } else if plan != .blank {
                        EmptyNote("Esa rutina no tiene ejercicios.")
                    }
                    if case .routines = plan, !list.isEmpty {
                        Toggle("Usar la última sesión de cada ejercicio", isOn: $prefill).font(.subheadline)
                    }
                    if case .workout(let w) = plan, list.count < w.ex.count {
                        Text("Faltan ejercicios que ya no están en tu catálogo.").font(.footnote).foregroundStyle(pal.orange)
                    }
                    if session.isActive {
                        Text("Ya tenés un entreno abierto: podés agregarle esto o reemplazarlo.").font(.footnote).foregroundStyle(pal.muted)
                    }
                }
                .padding(18).padding(.top, 14)
            }
            buttons(list)
        }
        .background(pal.bg.ignoresSafeArea())
        .sheet(item: $info) { ExerciseInfoSheet(exercise: $0) }
        .alert("¿Reemplazar el entreno actual?", isPresented: $askReplace) {
            Button("Reemplazar", role: .destructive) { session.begin(plan, prefill: prefill, replace: true) }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Se pierden las series que no guardaste.") }
    }
    private func subtitle(_ list: [DraftBlock]) -> String {
        if plan == .blank { return "Empezás sin rutina y vas agregando ejercicios. El reloj arranca al tocar Empezar." }
        let n = list.count, s = list.reduce(0) { $0 + $1.sets.count }
        return "\(n) \(n == 1 ? "ejercicio" : "ejercicios") · \(s) \(s == 1 ? "serie" : "series")"
    }
    private func buttons(_ list: [DraftBlock]) -> some View {
        VStack(spacing: 10) {
            if session.isActive {
                if plan == .blank {
                    Button("Seguir con el entreno abierto") { back(); Router.shared.go(.entrenar, panel: false) }.buttonStyle(.primary)
                } else {
                    Button { session.begin(plan, prefill: prefill, replace: false) } label: { Label("Agregar a mi entreno", systemImage: "plus") }
                        .buttonStyle(.primary).disabled(list.isEmpty)
                }
                Button("Reemplazar el entreno actual") { askReplace = true }.buttonStyle(.danger).disabled(list.isEmpty && plan != .blank)
            } else {
                Button { session.begin(plan, prefill: prefill, replace: true) } label: {
                    Label("Empezar", systemImage: "play.fill").font(.title3.bold()).frame(minHeight: 60)
                }
                .buttonStyle(.primary).disabled(list.isEmpty && plan != .blank)
            }
            Button("Volver", action: back).buttonStyle(.secondary)
        }
        .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 14)
    }
    private func row(_ i: Int, _ b: DraftBlock) -> some View {
        Button { info = b.exercise } label: {
            HStack(spacing: 12) {
                ExerciseImage(guide: store.settings.guide(for: b.exercise), animated: false)
                    .frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.name(b.exercise)).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    if let p = b.planInfo { Text(p).font(.caption2).foregroundStyle(pal.muted).lineLimit(2).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 6)
                Text(goal(b)).font(.subheadline.bold().monospacedDigit()).foregroundStyle(pal.accent).multilineTextAlignment(.trailing)
            }
            .padding(.vertical, 9).frame(minHeight: 60).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint("Ver cómo se hace")
    }
    // "4 × 8-10" si la rutina lo dice; si no, cuántas series y con qué.
    private func goal(_ b: DraftBlock) -> String {
        if case .routines(let rs) = plan {
            for r in rs where r.exerciseIds.contains(b.exercise.id) || rs.count == 1 {
                if let p = RoutineReader.planned(b.exercise, in: r, db: store.db, settings: store.settings), !p.label.isEmpty { return p.label }
            }
        }
        let work = b.sets.filter { $0.kind != .warmup }, n = work.count
        let reps = work.compactMap(\.reps)
        if reps.count == n, let lo = reps.min(), let hi = reps.max() { return "\(n) × " + (lo == hi ? "\(lo)" : "\(lo)-\(hi)") }
        return "\(n) \(n == 1 ? "serie" : "series")"
    }
}
