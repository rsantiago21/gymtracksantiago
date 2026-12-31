// Corregir un entreno guardado: un peso, unas reps, el tipo de una serie,
// quitarla o agregar otra. Los récords y los gráficos salen del historial, así
// que se corrigen solos. Las cuentas están en WorkoutFix.
import GymTrackCore
import SwiftUI

struct CorregirSheet: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    let workout: Workout
    @State private var fix: WorkoutFix
    @State private var busy = false
    @State private var problem: String?
    init(workout: Workout) { self.workout = workout; _fix = State(initialValue: WorkoutFix(workout)) }

    var body: some View {
        SheetPage("Corregir entreno") {
            Text("\(workout.name) · \(HistoryText.dateTime(workout.date))").font(.subheadline).foregroundStyle(pal.muted)
            ForEach(fix.blocks) { b in
                Card {
                    Text(Store.shared.name(b.was)).font(.headline)
                    ForEach(Array(b.rows.enumerated()), id: \.element.id) { i, r in
                        FixRow(row: r, label: b.labels[i], type: b.type, change: { f in fix.update(r.id, f) }) { withAnimation { fix.remove(r.id) } }
                    }
                    if b.was.exerciseId != nil {
                        Button { withAnimation { fix.add(to: b.id) }; Haptics.tap() } label: { Label("Serie", systemImage: "plus") }.buttonStyle(.secondary)
                    }
                }
            }
            Button(action: save) { if busy { ProgressView() } else { Text("Guardar cambios") } }
                .buttonStyle(.primary).disabled(busy || !fix.changed)
        }
        .interactiveDismissDisabled(fix.changed)
        .notice($problem)
    }
    private func save() {
        Keyboard.close()
        guard !fix.result.isEmpty else { problem = "El entreno quedaría vacío. Para borrarlo usá Eliminar."; return }
        busy = true
        Task {
            do { try await Store.shared.fixWorkout(workout, fix); Haptics.success(); dismiss() }
            catch {
                problem = error is URLError ? "Para corregir un entreno ya subido hace falta señal. Tus cambios siguen acá: probá de nuevo cuando vuelva."
                    : "No se pudo guardar. \(error.localizedDescription)"
            }
            busy = false
        }
    }
}

private struct FixRow: View {
    @Environment(\.pal) private var pal
    let row: WorkoutFix.Row
    let label: String, type: String
    let change: ((inout SetRecord) -> Void) -> Void
    let remove: () -> Void
    private var units: Units { Store.shared.units }

    var body: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(SetKind.allCases) { k in
                    Button { change { $0.kind = k } } label: { Text(k.label); Text(k.hint); if row.set.kind == k { Image(systemName: "checkmark") } }
                }
            } label: {
                Text(label).font(.subheadline.bold().monospacedDigit()).foregroundStyle(color).frame(width: 38, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Serie \(label), \(row.set.kind.label). Cambiar tipo")
            fields
            Button(action: remove) { Image(systemName: "xmark").font(.footnote.bold()).foregroundStyle(pal.muted).frame(width: 40, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Quitar serie \(label)")
        }
        .frame(minHeight: 48)
    }
    private var color: Color {
        switch row.set.kind { case .normal: return pal.muted; case .warmup: return pal.orange; case .drop: return pal.blue; case .failure: return pal.danger }
    }
    @ViewBuilder private var fields: some View {
        let s = row.set
        switch type {
        case "cardio":
            DraftField(value: s.durationSec.map { Double($0) / 60 }, hint: "", name: "Minutos", unit: "min", integer: true, setId: row.id) { v in change { $0.durationSec = v.map { Int(($0 * 60).rounded()) } } }
            DraftField(value: s.distanceKm, hint: "", name: "Kilómetros", unit: "km", setId: row.id) { v in change { $0.distanceKm = v } }
        case "time":
            DraftField(value: s.durationSec.map(Double.init), hint: "", name: "Segundos", unit: "seg", integer: true, setId: row.id) { v in change { $0.durationSec = v.map { Int($0) } } }
        default:
            DraftField(value: units.fineValue(s.w), hint: "", name: "Peso", unit: units.label, setId: row.id) { v in change { $0.w = v.map(units.toKg) ?? 0 } }
            Text("×").font(.footnote).foregroundStyle(pal.muted)
            DraftField(value: Double(s.reps), hint: "", name: "Reps", unit: "reps", integer: true, setId: row.id) { v in change { $0.reps = v.map { Int($0) } ?? 0 } }
        }
    }
}
