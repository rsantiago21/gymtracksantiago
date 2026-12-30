// Ficha de un ejercicio: qué trabaja, cómo se hace y tu historial.
//   .sheet(item: $ejercicio) { ExerciseInfoSheet(exercise: $0) }
// Con manage: true trae además Editar, Archivar y Eliminar (catálogo).
import GymTrackCore
import SwiftUI

struct ExerciseInfoSheet: View {
    let exercise: Exercise
    var manage = false
    @ObservedObject private var store = Store.shared
    var body: some View {
        let ex = store.index.byId[exercise.id] ?? exercise
        SheetPage(store.name(ex)) { ExerciseInfoContent(exercise: ex, manage: manage) }
    }
}

private struct ExerciseInfoContent: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    let exercise: Exercise
    let manage: Bool
    @State private var back = false
    @State private var last: (date: Date, text: String)?
    @State private var best: String?
    @State private var editing = false
    @State private var customizing = false
    @State private var asking = false
    @State private var busy = false
    @State private var problem: String?

    private var guide: ExerciseGuide? { store.settings.guide(for: exercise) }
    private var archived: Bool { store.index.isArchived(exercise.id) }

    var body: some View {
        let g = guide, shares = BodyData.shared.heat.shares(exercise) ?? [:]
        let technical = store.settings.technicalName(exercise)
        if !technical.isEmpty { Text(technical).font(.footnote).foregroundStyle(pal.muted) }
        if let g, ExerciseImage.image(g, 0) != nil {
            ExerciseImage(guide: g).frame(maxWidth: .infinity).frame(height: 210).background(.white).clipShape(RoundedRectangle(cornerRadius: 16))
        }
        SectionTitle("Músculos que trabaja")
        if shares.isEmpty {
            Text(g?.muscles ?? (exercise.muscleGroup.isEmpty ? "No tengo los músculos de este ejercicio todavía." : exercise.muscleGroup)).font(.subheadline).foregroundStyle(pal.muted)
        } else { muscles(shares) }
        SectionTitle("Cómo se hace")
        if let g { steps(g) } else {
            Text("No reconocí este ejercicio. Abajo podés elegir la ilustración que más se parezca.").font(.subheadline).foregroundStyle(pal.muted)
        }
        if !exercise.notes.isEmpty {
            SectionTitle("Notas")
            Text(exercise.notes).font(.subheadline)
        }
        SectionTitle("Tu historial")
        history
        Button { customizing = true } label: { Label("Cambiar nombre corto o ilustración", systemImage: "pencil") }.buttonStyle(.secondary)
            .sheet(isPresented: $customizing) { ExerciseLookSheet(exercise: exercise) }
        if manage { actions }
        Text("Ilustraciones: Free Exercise DB (dominio público).").font(.caption2).foregroundStyle(pal.muted)
            .onAppear(perform: load)
            .onChange(of: store.version) { _, _ in load() }
            .notice($problem)
    }

    // ---------- Músculos ----------
    private func muscles(_ shares: [String: Double]) -> some View {
        let list = shares.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(6)
        return HStack(alignment: .center, spacing: 14) {
            BodyView(back: back, paint: .heat(Heat.normalize(shares)), animate: false, onTap: { _ in back.toggle() })
                .frame(width: 118, height: 221)
                .onAppear {
                    let b = shares.reduce(0) { $0 + (Zones.view($1.key) == "back" ? $1.value : -$1.value) }
                    back = b > 0
                }
                .accessibilityHint("Tocá para darle la vuelta")
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(list), id: \.key) { zone, v in muscle(zone, v) }
            }
        }
    }
    private func muscle(_ zone: String, _ v: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(Zones.label(zone)).font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Text("\(Int((v * 100).rounded()))%").font(.subheadline.monospacedDigit()).foregroundStyle(pal.muted)
            }
            if !Zones.detail(zone).isEmpty { Text(Zones.detail(zone)).font(.caption2).foregroundStyle(pal.muted) }
            Bar(value: v, color: pal.heat, height: 5)
        }
    }
    private func steps(_ g: ExerciseGuide) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(g.how.enumerated()), id: \.offset) { i, s in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(i + 1)").font(.footnote.bold().monospacedDigit()).foregroundStyle(pal.accent)
                    Text(s).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // ---------- Historial ----------
    @ViewBuilder private var history: some View {
        if let last {
            Card {
                line("Última vez · \(Dates.long(last.date))", last.text)
                if let best { line("Mejor marca", best) }
            }
        } else {
            Text("Todavía no lo has hecho.").font(.subheadline).foregroundStyle(pal.muted)
        }
    }
    private func line(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(pal.muted)
            Text(value).font(.subheadline.bold().monospacedDigit()).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func load() {
        let key = exercise.name.lowercased(), units = store.units
        last = nil; best = nil
        var top: SetRecord?
        for w in store.db.workouts {
            for b in w.ex where b.exerciseId == exercise.id || b.name.lowercased() == key {
                if last == nil, !b.sets.isEmpty {
                    let done = b.sets.filter { $0.reps > 0 || $0.w > 0 || ($0.durationSec ?? 0) > 0 }
                    let texts = (done.isEmpty ? b.sets : done).map { HistoryText.set($0, type: exercise.type, units: units) }
                    last = (w.date, texts.joined(separator: " · "))
                }
                for s in b.workSets where s.w > 0 && s.reps > 0 && (s.w, s.reps) > (top?.w ?? 0, top?.reps ?? 0) { top = s }
            }
        }
        best = top.map { HistoryText.set($0, type: "weight", units: units) }
    }

    // ---------- Catálogo ----------
    @ViewBuilder private var actions: some View {
        let used = store.db.historyCount(exercise)
        VStack(spacing: 8) {
            Button { editing = true } label: { Label(exercise.isMine ? "Editar" : "Duplicar y editar", systemImage: exercise.isMine ? "square.and.pencil" : "plus.square.on.square") }
                .buttonStyle(.primary)
            if archived {
                Button { archive(false) } label: { Label("Volver a mostrar en el catálogo", systemImage: "tray.and.arrow.up") }.buttonStyle(.secondary)
            } else if used > 0 || !exercise.isMine {
                Button { asking = true } label: { Label("Archivar", systemImage: "archivebox") }.buttonStyle(.secondary)
            } else {
                Button { asking = true } label: { Label("Eliminar", systemImage: "trash") }.buttonStyle(.danger)
            }
        }
        .disabled(busy)
        .sheet(isPresented: $editing) {
            ExerciseEditor(exercise: exercise) { id in if id != exercise.id { dismiss() } }     // la copia queda aparte
        }
        .alert(used > 0 || !exercise.isMine ? "¿Archivar «\(exercise.name)»?" : "¿Eliminar «\(exercise.name)»?", isPresented: $asking) {
            if used > 0 || !exercise.isMine { Button("Archivar") { archive(true) } }
            else { Button("Eliminar", role: .destructive, action: remove) }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(used > 0 ? "Tiene \(used) \(used == 1 ? "serie" : "series") en tu historial. Se quita del catálogo y de tus rutinas, pero tus series se quedan."
                 : exercise.isMine ? "Se quitará también de tus rutinas." : "Se quita del catálogo y de tus rutinas. Lo encontrás en Archivados.")
        }
        .task {
            guard Demo.on, ["ejercicios-editor", "ejercicios-musculos"].contains(Demo.screen) else { return }
            try? await Task.sleep(nanoseconds: 700_000_000)
            editing = true
        }
    }
    private func archive(_ on: Bool) {
        busy = true
        Task {
            do { try await store.archiveExercise(exercise.id, on); if on { dismiss() } }
            catch { problem = "No pude archivarlo. \(RutError.text(error))" }
            busy = false
        }
    }
    private func remove() {
        // Si está en el entreno abierto, al guardarlo ya no existiría y ese entreno no podría subir.
        if WorkoutSession.shared.draft?.blocks.contains(where: { $0.exercise.id == exercise.id }) == true {
            Task {
                try? await Task.sleep(nanoseconds: 400_000_000)     // que se cierre la pregunta antes del aviso
                problem = "Está en tu entreno en curso. Terminá el entreno o quitalo de ahí primero."
            }
            return
        }
        busy = true
        Task {
            do { try await store.deleteExercise(exercise.id); dismiss() }
            catch { problem = "No pude eliminarlo. \(RutError.text(error))" }
            busy = false
        }
    }
}

// Nombre corto e ilustración de un ejercicio (ajustes exerciseAliases y exerciseGuide).
private struct ExerciseLookSheet: View {
    let exercise: Exercise
    @ObservedObject private var store = Store.shared
    var body: some View { SheetPage("Nombre e ilustración", detents: [.medium, .large]) { ExerciseLookContent(exercise: exercise) } }
}
private struct ExerciseLookContent: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    let exercise: Exercise
    @State private var alias = ""
    @State private var chosen = ""
    private static let guides = ExerciseGuide.all.sorted { $0.name.compare($1.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedAscending }

    var body: some View {
        let auto = ExerciseGuide.match(exercise.name)
        Text("Cómo querés verlo (versión corta)").font(.footnote).foregroundStyle(pal.muted)
        TextField(auto?.name ?? exercise.name, text: $alias).autocorrectionDisabled().box()
            .onChange(of: alias) { _, t in if t.count > 40 { alias = String(t.prefix(40)) } }
        HStack {
            Text("Ilustración").font(.subheadline)
            Spacer()
            Picker("Ilustración", selection: $chosen) {
                Text(auto.map { "Automática (\($0.name))" } ?? "Automática").tag("")
                Text("Sin ilustración").tag("none")
                ForEach(Self.guides) { Text($0.name).tag($0.key) }
            }
            .pickerStyle(.menu)
        }
        .frame(minHeight: 44)
        if let g = chosen == "none" ? nil : (ExerciseGuide.guide(key: chosen) ?? auto) {
            ExerciseImage(guide: g).frame(maxWidth: .infinity).frame(height: 150).background(.white).clipShape(RoundedRectangle(cornerRadius: 14))
        }
        Button("Guardar", action: save).buttonStyle(.primary)
            .onAppear {
                alias = Store.shared.settings["exerciseAliases"][String(exercise.id)].string ?? ""
                chosen = Store.shared.settings["exerciseGuide"][String(exercise.id)].string ?? ""
            }
    }
    private func save() {
        let id = String(exercise.id), a = alias.trimmingCharacters(in: .whitespaces), c = chosen
        Store.shared.setSettings { s in
            if a != (s["exerciseAliases"][id].string ?? "") { s["exerciseAliases"][id] = a.isEmpty ? .null : .string(a) }
            if c != (s["exerciseGuide"][id].string ?? "") { s["exerciseGuide"][id] = c.isEmpty ? .null : .string(c) }
        }
        dismiss()
    }
}
