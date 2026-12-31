// "Tu entreno": todos los ejercicios con sus series, en el panel que sube.
import GymTrackCore
import SwiftUI

struct TrainingPanel: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var session = WorkoutSession.shared
    @ObservedObject private var keyboard = KeyboardWatch.shared
    let draft: WorkoutDraft

    var body: some View {
        let now = draft.current.map { draft.blocks[$0.block].sets[$0.set].id }
        VStack(alignment: .leading, spacing: 14) {
            TextField("Título del entreno", text: Binding(get: { session.draft?.name ?? "" }, set: { n in session.change { $0.name = n } }))
                .font(.headline).box()
            HStack {
                Text(summary).font(.footnote).foregroundStyle(pal.muted)
                Spacer(minLength: 8)
                WorkoutClock(draft: draft, size: 18)
            }
            ForEach(draft.blocks) { b in
                BlockCard(block: b, currentId: now, first: b.id == draft.blocks.first?.id, last: b.id == draft.blocks.last?.id)
            }
            if draft.blocks.isEmpty { EmptyNote("Todavía no agregaste ejercicios.") }
            actions
            if keyboard.height > 0 { Color.clear.frame(height: keyboard.height * 0.8) }
        }
    }
    private var summary: String {
        let s = draft.summary, u = Store.shared.units
        var p = ["\(s.exercises) \(s.exercises == 1 ? "ejercicio" : "ejercicios")", "\(s.sets) \(s.sets == 1 ? "serie" : "series")"]
        if s.volume > 0 { p.append("\(Num.grouped(u.display(s.volume))) \(u.label)") }
        if s.cardioMinutes > 0 { p.append("\(s.cardioMinutes) min cardio") }
        return p.joined(separator: " · ")
    }
    private var actions: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button { session.open(.add) } label: { Label("Ejercicio", systemImage: "plus") }.buttonStyle(.secondary)
                Button { session.open(.byMuscle) } label: { Label("Por músculo", systemImage: "figure.arms.open") }.buttonStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button { session.open(.load) } label: { Label("Cargar rutina", systemImage: "list.bullet") }.buttonStyle(.secondary)
                if draft.blocks.count > 1 { Button { session.open(.order) } label: { Label("Ordenar", systemImage: "arrow.up.arrow.down") }.buttonStyle(.secondary) }
            }
            Button { session.askFinish() } label: { Label("Terminar entreno", systemImage: "checkmark") }.buttonStyle(.primary).padding(.top, 6)
            Button { session.askDiscard = true } label: { Label("Descartar", systemImage: "xmark") }.buttonStyle(.danger)
        }
    }
}

private struct BlockCard: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var session = WorkoutSession.shared
    let block: DraftBlock
    let currentId: UUID?
    let first: Bool, last: Bool
    @State private var askRemove = false

    var body: some View {
        let store = Store.shared, h = session.hints(block), labels = block.labels
        let isNow = block.sets.contains { $0.id == currentId }
        VStack(alignment: .leading, spacing: 8) {
            head(store, h)
            TextField("Notas", text: Binding(get: { block.notes }, set: { t in edit { $0.notes = String(t.prefix(80)) } })).font(.footnote)
                .padding(.horizontal, 10).frame(minHeight: 38).background(pal.panel2, in: RoundedRectangle(cornerRadius: 10))
            if let p = block.planInfo { Text(p).font(.caption).foregroundStyle(pal.accent) }
            bump(h, store.units)
            columns(store.units)
            VStack(spacing: 2) {
                ForEach(Array(block.sets.enumerated()), id: \.element.id) { i, s in
                    SetRow(block: block, index: i, label: labels[i], hints: h, showPrev: true, isCurrent: s.id == currentId)
                }
            }
            Button { withAnimation { session.change { $0.addSet(to: block.id) } } } label: { Label("Agregar serie", systemImage: "plus") }.buttonStyle(.secondary)
        }
        .padding(12)
        .background(pal.panel.opacity(0.9), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(isNow ? pal.accent.opacity(0.6) : pal.line, lineWidth: isNow ? 1.5 : 1))
        .contentShape(Rectangle())
        .onTapGesture { Keyboard.close(); session.change { $0.select(block: block.id) } }
        .alert("¿Quitar \(store.name(block.exercise))?", isPresented: $askRemove) {
            Button("Quitar", role: .destructive) { withAnimation { session.change { $0.removeBlock(block.id) } } }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Tiene \(block.doneCount) \(block.doneCount == 1 ? "serie marcada" : "series marcadas").") }
    }
    private func edit(_ f: (inout DraftBlock) -> Void) {
        session.change { d in if let i = d.blocks.firstIndex(where: { $0.id == block.id }) { f(&d.blocks[i]) } }
    }

    private func head(_ store: Store, _ h: BlockHints) -> some View {
        HStack(spacing: 10) {
            Button { session.open(.info(block.exercise)) } label: {
                HStack(spacing: 10) {
                    ExerciseImage(guide: store.settings.guide(for: block.exercise), animated: false).frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.name(block.exercise)).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                        Text([block.exercise.muscleGroup, h.date.map { "anterior: \(Dates.ago($0))" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(pal.muted).lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint("Cómo se hace")
            Spacer(minLength: 0)
            Menu {
                Button { session.open(.replace(block.id)) } label: { Label("Cambiar ejercicio", systemImage: "arrow.left.arrow.right") }
                if !session.warmup(block).isEmpty { Button { withAnimation { session.addWarmup(block) } } label: { Label("Agregar calentamiento", systemImage: "flame") } }
                if block.sets.contains(where: { $0.kind == .warmup && !$0.done }) {
                    Button { withAnimation { session.change { $0.removeWarmup(from: block.id) } } } label: { Label("Quitar calentamiento", systemImage: "flame") }
                }
                if !first { Button { withAnimation { session.change { $0.move(block.id, by: -1) } } } label: { Label("Subir", systemImage: "arrow.up") } }
                if !last { Button { withAnimation { session.change { $0.move(block.id, by: 1) } } } label: { Label("Bajar", systemImage: "arrow.down") } }
                Button(role: .destructive) {
                    if block.doneCount > 0 { askRemove = true } else { withAnimation { session.change { $0.removeBlock(block.id) } } }
                } label: { Label("Quitar del entreno", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").font(.headline).foregroundStyle(pal.muted).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Opciones de \(store.name(block.exercise))")
        }
    }

    // Sugerencia de subir el peso: es solo una ayuda, nunca cambia nada sola.
    @ViewBuilder private func bump(_ h: BlockHints, _ u: Units) -> some View {
        if let b = h.bump, let on = session.draft?.bumpApplied(block.id, b) {
            HStack(spacing: 10) {
                Text(on ? "Subiste a \(Num.text(b.to, max: 2)) \(u.label)."
                     : "Probá \(Num.text(b.to, max: 2)) \(u.label) · la vez pasada hiciste todas las reps (\(b.sets) × \(b.reps) con \(Num.text(b.from, max: 2)) \(u.label)).")
                    .font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                Button(on ? "Volver a \(Num.text(b.from, max: 2))" : "Usar") { session.change { $0.apply(b, to: block.id, on: !on) }; Haptics.tap() }
                    .buttonStyle(SecondaryButton(wide: false))
            }
            .padding(10).background(pal.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func columns(_ u: Units) -> some View {
        let goal = block.type != "cardio" && block.sets.contains { !($0.target?.text(u) ?? "").isEmpty }
        let names = block.type == "cardio" ? ["MIN", "KM"] : block.type == "time" ? ["SEG"] : [u.label.uppercased(), "REPS"]
        return HStack(spacing: 6) {
            Text("SERIE").frame(width: 38)
            Text(goal ? "TOCA" : "ANTERIOR").frame(maxWidth: .infinity, alignment: .leading)
            ForEach(names, id: \.self) { n in
                Text(n).frame(width: 64)
                if n != names.last, block.type != "cardio" { Color.clear.frame(width: 8, height: 1) }
            }
            Color.clear.frame(width: 48, height: 1)
        }
        .font(.system(size: 10, weight: .bold)).foregroundStyle(pal.muted).padding(.horizontal, 4)
        .accessibilityHidden(true)
    }
}
