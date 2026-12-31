// Un entreno por dentro, y las sesiones de un ejercicio.
import GymTrackCore
import SwiftUI

struct WorkoutDetailSheet: View {
    let workout: Workout
    @ObservedObject private var store = Store.shared
    // Si se subió con la ventana abierta, ya tiene otro id: vale el de la cuenta.
    private var current: Workout {
        store.db.workouts.first { $0.id == workout.id }
            ?? (workout.pending ? store.db.workouts.first { $0.name == workout.name && abs($0.date.timeIntervalSince(workout.date)) < 1 } : nil) ?? workout
    }
    var body: some View { SheetPage(workout.name) { WorkoutDetailContent(workout: current) } }
}

private struct WorkoutDetailContent: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    let workout: Workout
    @State private var asking = false
    @State private var fixing = false
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        Text(HistoryText.dateTime(workout.date)).font(.subheadline).foregroundStyle(pal.muted)
        if workout.pending { pendingNote }
        summary
        ForEach(Array(workout.ex.enumerated()), id: \.offset) { _, b in
            SetsCard(title: store.name(b), tag: b.muscleGroup, block: b)
        }
        if workout.ex.isEmpty { EmptyNote("Este entreno no tiene series guardadas.") }
        if !workout.notes.isEmpty { Text(workout.notes).font(.footnote).foregroundStyle(pal.muted) }
        VStack(spacing: 8) {
            Button { dismiss(); WorkoutLinks.repeatWorkout(workout) } label: { Label("Repetir", systemImage: "arrow.counterclockwise") }
                .buttonStyle(.primary).disabled(workout.ex.isEmpty)
            Button { fixing = true } label: { Label("Corregir", systemImage: "pencil") }.buttonStyle(.secondary).disabled(workout.ex.isEmpty)
            Button { asking = true } label: { Label("Eliminar", systemImage: "trash") }.buttonStyle(.danger)
        }
        .padding(.top, 6).disabled(busy)
        .alert("¿Eliminar este entrenamiento?", isPresented: $asking) {
            Button("Eliminar", role: .destructive, action: remove)
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(workout.pending ? "Todavía no se subió a tu cuenta: si lo eliminás se pierde." : "Se borra de tu cuenta y de tu progreso. No se puede deshacer.")
        }
        .notice($problem)
        .sheet(isPresented: $fixing) { CorregirSheet(workout: workout) }
    }

    private var summary: some View {
        let heat = Heat.normalize(BodyData.shared.heat.sets(blocks: workout.ex)), volume = store.units.display(workout.volume)
        return Card {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        StatCell(label: "Duración", value: workout.durationMinutes.map { "\($0) min" } ?? "—")
                        StatCell(label: "Series", value: "\(workout.workSetCount)")
                    }
                    HStack {
                        StatCell(label: "Volumen", value: volume > 0 ? "\(Num.grouped(volume)) \(store.units.label)" : "—")
                        StatCell(label: "Ejercicios", value: "\(workout.ex.count)")
                    }
                }
                if !heat.isEmpty { BodyPair(paint: .heat(heat)).frame(width: 118, height: 108).accessibilityHidden(true) }
            }
        }
    }
    private var pendingNote: some View {
        let error = store.pendingWorkouts.first { "pending-\($0.id)" == workout.id }?.lastError
        return VStack(alignment: .leading, spacing: 6) {
            RutTag("por subir", color: pal.orange)
            Text(error.map { "No pude subirlo: \($0) Sigue guardado en el teléfono." } ?? "Está guardado en el teléfono y sube solo cuando haya señal.")
                .font(.footnote).foregroundStyle(error == nil ? pal.muted : pal.danger).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func remove() {
        busy = true
        Task {
            do { try await store.deleteWorkout(workout); dismiss() }
            catch { problem = error is URLError ? "Sin señal no se puede eliminar. Probá otra vez cuando tengas internet." : "No pude eliminarlo. \(error.localizedDescription)" }
            busy = false
        }
    }
}

// Todas las veces que se hizo un ejercicio.
struct ExerciseSessionsSheet: View {
    let sessions: HistoryText.Sessions
    @ObservedObject private var store = Store.shared
    var body: some View {
        SheetPage(sessions.items.first.map { store.name($0.block) } ?? sessions.name) {
            LazyVStack(spacing: 10) {
                ForEach(Array(sessions.items.enumerated()), id: \.offset) { _, s in
                    SetsCard(title: s.workout.name, tag: HistoryText.dateTime(s.workout.date), block: s.block)
                }
            }
        }
    }
}

// Las series de un ejercicio.
private struct SetsCard: View {
    @Environment(\.pal) private var pal
    let title: String, tag: String
    let block: WorkoutBlock
    var body: some View {
        let labels = HistoryText.labels(block.sets)
        Card {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if !tag.isEmpty { RutTag(tag) }
            }
            if !block.notes.isEmpty { Text(block.notes).font(.footnote).foregroundStyle(pal.muted) }
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(block.sets.enumerated()), id: \.offset) { i, s in SetLine(label: labels[safe: i] ?? "", set: s, type: block.type) }
            }
        }
    }
}
private struct SetLine: View {
    @Environment(\.pal) private var pal
    let label: String
    let set: SetRecord
    let type: String
    private var color: Color {
        switch set.kind { case .normal: return pal.muted; case .warmup: return pal.orange; case .drop: return pal.blue; case .failure: return pal.danger }
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).font(.caption.bold().monospacedDigit()).foregroundStyle(color)
                .frame(width: 26, height: 24).background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8) {
                    Text(HistoryText.set(set, type: type, units: Store.shared.units)).font(.subheadline.monospacedDigit())
                    if set.kind != .normal { Text(set.kind.label).font(.caption).foregroundStyle(color) }
                }
                if !set.note.isEmpty { Text(set.note).font(.caption).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
