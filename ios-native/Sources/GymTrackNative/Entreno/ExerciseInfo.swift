// Ficha de un ejercicio: el dibujo en movimiento, qué músculos trabaja, cómo
// se hace, tu historial, y cambiarle el nombre corto o el dibujo.
//   .sheet(item: $exercise) { ExerciseInfoSheet(exercise: $0) }
// TODO(líder): nativa-rutinas trae otra ExerciseInfoSheet (Ejercicios/Ficha.swift) con lo
// mismo y además Editar y Archivar. Al unirlas, quedarse con esa y borrar este archivo.
import GymTrackCore
import SwiftUI

struct ExerciseInfoSheet: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    let exercise: Exercise
    init(exercise: Exercise) { self.exercise = exercise }

    var body: some View {
        let guide = store.settings.guide(for: exercise), tech = store.settings.technicalName(exercise)
        SheetPage(store.name(exercise)) {
            if !tech.isEmpty { Text(tech).font(.footnote).foregroundStyle(pal.muted) }
            if let guide, !guide.img.isEmpty {
                ExerciseImage(guide: guide).frame(maxWidth: .infinity).frame(height: 220).background(.white).clipShape(RoundedRectangle(cornerRadius: 16))
            }
            SectionTitle("Músculos que trabaja")
            InfoMuscles(exercise: exercise, guide: guide)
            SectionTitle("Cómo se hace")
            if let guide {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(guide.how.enumerated()), id: \.offset) { i, t in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(i + 1)").font(.subheadline.bold()).foregroundStyle(pal.accent)
                            Text(t).font(.subheadline)
                        }
                    }
                }
            } else {
                Text("No reconocí este ejercicio. Elegí abajo el dibujo que más se parezca para ver cómo se hace.").font(.subheadline).foregroundStyle(pal.muted)
            }
            SectionTitle("Tu historial")
            InfoHistory(exercise: exercise)
            GuideEditor(exercise: exercise, guide: guide)
            Text("Ilustraciones: Free Exercise DB (dominio público).").font(.caption2).foregroundStyle(pal.muted)
        }
    }
}

private struct InfoMuscles: View {
    @Environment(\.pal) private var pal
    let exercise: Exercise
    let guide: ExerciseGuide?
    private struct Row: Identifiable { let id: String; var detail: String; var part: Double }

    // Los músculos con el mismo nombre van juntos, de mayor a menor.
    private func rows(_ shares: [String: Double]) -> [Row] {
        var out: [Row] = []
        for (z, v) in shares.sorted(by: { $0.key < $1.key }) {
            let l = Zones.label(z)
            if let i = out.firstIndex(where: { $0.id == l }) { out[i].part += v } else { out.append(Row(id: l, detail: Zones.detail(z), part: v)) }
        }
        return Array(out.sorted { $0.part > $1.part }.prefix(6))
    }
    var body: some View {
        if let shares = BodyData.shared.heat.shares(exercise), !shares.isEmpty {
            let back = shares.filter { Zones.view($0.key) == "back" }.values.reduce(0, +)
            HStack(alignment: .top, spacing: 14) {
                TurnBody(paint: .heat(Heat.normalize(shares)), back: back > 0.5).frame(width: 130)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(rows(shares)) { r in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(r.id).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                Spacer(minLength: 4)
                                Text("\(Int((r.part * 100).rounded()))%").font(.subheadline.monospacedDigit())
                            }
                            if !r.detail.isEmpty { Text(r.detail).font(.caption2).foregroundStyle(pal.muted) }
                            Bar(value: max(0.06, r.part), color: pal.heat, height: 6)
                        }
                    }
                }
            }
        } else {
            let text = guide?.muscles ?? exercise.muscleGroup
            Text(text.isEmpty ? "No tengo los músculos de este ejercicio todavía." : text).font(.subheadline).foregroundStyle(pal.muted)
        }
    }
}

// Silueta chica que se da vuelta al tocarla.
private struct TurnBody: View {
    @Environment(\.pal) private var pal
    let paint: BodyPaint
    @State private var back: Bool
    init(paint: BodyPaint, back: Bool) { self.paint = paint; _back = State(initialValue: back) }
    var body: some View {
        Button { back.toggle(); Haptics.tap() } label: {
            VStack(spacing: 4) {
                BodyView(back: back, paint: paint)
                Label(back ? "Espalda" : "Frente", systemImage: "arrow.triangle.2.circlepath").font(.caption2).foregroundStyle(pal.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Dar vuelta la silueta")
    }
}

private struct InfoHistory: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    let exercise: Exercise
    var body: some View {
        if let last = Progression.previous(exercise.name, store.db.workouts) {
            let u = store.units
            let best = Records.workSets(store.db.workouts, name: exercise.name).filter { $0.w > 0 }.max { ($0.w, $0.reps) < ($1.w, $1.reps) }
            Card {
                line("Última vez · \(Dates.long(last.date))", sets(last.sets, u))
                if let best { line("Mejor marca", "\(u.fine(best.w)) \(u.label) × \(best.reps)") }
            }
        } else {
            Text("Todavía no lo has hecho.").font(.subheadline).foregroundStyle(pal.muted)
        }
    }
    private func sets(_ list: [SetRecord], _ u: Units) -> String {
        if exercise.type == "time" || exercise.type == "cardio" { return list.map { SetText.short($0, type: exercise.type, u) }.joined(separator: " · ") }
        let s = list.filter { $0.reps > 0 || $0.w > 0 }
        if s.isEmpty { return "\(list.count) series" }
        return s.map { $0.w > 0 ? "\(u.fine($0.w))×\($0.reps)" : "\($0.reps) reps" }.joined(separator: " · ") + (s.contains { $0.w > 0 } ? " \(u.label)" : "")
    }
    private func line(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(pal.muted)
            Text(value).font(.subheadline.bold().monospacedDigit())
        }
    }
}

private struct GuideEditor: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    let exercise: Exercise
    let guide: ExerciseGuide?
    @State private var open = false
    @State private var alias = ""
    @State private var pick = ""
    private static let all = ExerciseGuide.all.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }

    var body: some View {
        DisclosureGroup("Cambiar nombre corto o dibujo", isExpanded: $open) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Cómo querés verlo (versión corta)").font(.footnote).foregroundStyle(pal.muted)
                TextField(guide?.name ?? exercise.name, text: $alias).autocorrectionDisabled().box()
                Text("Dibujo").font(.footnote).foregroundStyle(pal.muted)
                Picker("Dibujo", selection: $pick) {
                    Text("Automático" + (ExerciseGuide.match(exercise.name).map { " (\($0.name))" } ?? "")).tag("")
                    Text("Sin dibujo").tag("none")
                    ForEach(Self.all) { g in Text(g.name).tag(g.key) }
                }
                .pickerStyle(.menu).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).padding(.horizontal, 6)
                .background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
                if let g = ExerciseGuide.guide(key: pick), !g.img.isEmpty { ExerciseImage(guide: g).frame(height: 120).clipShape(RoundedRectangle(cornerRadius: 12)) }
                Button("Guardar", action: save).buttonStyle(.primary)
            }
            .padding(.top, 12)
        }
        .font(.subheadline.weight(.semibold)).tint(pal.accent)
        .padding(14).background(pal.panel, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(pal.line, lineWidth: 1))
        .onAppear {
            alias = store.settings["exerciseAliases"][String(exercise.id)].string ?? ""
            pick = store.settings["exerciseGuide"][String(exercise.id)].string ?? ""
        }
    }
    private func save() {
        let a = String(alias.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)), id = String(exercise.id)
        store.setSettings {
            $0["exerciseAliases"][id] = a.isEmpty ? .null : .string(a)
            $0["exerciseGuide"][id] = pick.isEmpty ? .null : .string(pick)
        }
        Keyboard.close(); Haptics.success()
        withAnimation { open = false }
    }
}
