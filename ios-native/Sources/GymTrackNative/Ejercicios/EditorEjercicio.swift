// Crear o cambiar un ejercicio, con los músculos que trabaja elegidos en el cuerpo.
import GymTrackCore
import SwiftUI

struct ExerciseEditor: View {
    let exercise: Exercise?
    var onSaved: (Int) -> Void = { _ in }
    var body: some View {
        ExerciseEditorBody(exercise: exercise, onSaved: onSaved)
            .themed()
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(26)
    }
}

private struct ExerciseEditorBody: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    let onSaved: (Int) -> Void
    @State private var original: ExerciseDraft
    @State private var draft: ExerciseDraft
    @State private var back = false
    @State private var asking = false
    @State private var saving = false
    @State private var problem: String?

    init(exercise: Exercise?, onSaved: @escaping (Int) -> Void) {
        let d = exercise.map { ExerciseDraft($0, db: Store.shared.db) } ?? ExerciseDraft()
        self.onSaved = onSaved
        _original = State(initialValue: d)
        _draft = State(initialValue: d)
        // De una vez el lado del cuerpo donde está el músculo principal.
        let main = d.muscles.max { ($0.percent ?? 0) < ($1.percent ?? 0) }
        _back = State(initialValue: main.map { Zones.view($0.zone) == "back" } ?? false)
    }

    private var dirty: Bool { draft != original }
    private var title: String { draft.id == nil ? "Nuevo ejercicio" : draft.isCopy ? "Duplicar ejercicio" : "Editar ejercicio" }

    var body: some View {
        VStack(spacing: 0) {
            RutEditorBar(title: title, action: draft.id == nil ? "Crear" : "Guardar", busy: saving, cancel: cancel, done: save)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if draft.isCopy { note("Este viene del catálogo general. Se guarda una copia tuya con los cambios.") }
                    basics
                    muscles
                    extras
                    Button(draft.id == nil ? "Crear ejercicio" : "Guardar cambios", action: save).buttonStyle(.primary)
                }
                .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 28)
            }
            .defaultScrollAnchor(Demo.screen == "ejercicios-musculos" ? .center : .top)
            .closesKeyboard()
        }
        .background(pal.bg.ignoresSafeArea())
        .disabled(saving)
        .interactiveDismissDisabled(dirty || saving)
        .confirmationDialog("¿Descartar los cambios?", isPresented: $asking, titleVisibility: .visible) {
            Button("Descartar", role: .destructive) { dismiss() }
            Button("Seguir editando", role: .cancel) {}
        } message: { Text("Lo que cambiaste en este ejercicio no se guardó.") }
        .notice($problem)
    }

    private func note(_ t: String) -> some View { Text(t).font(.footnote).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true) }
    private func field<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) { note(label); content() }
    }

    // ---------- Datos ----------
    private var basics: some View {
        VStack(alignment: .leading, spacing: 14) {
            field("Ejercicio") { TextField("Ej. Press banca", text: $draft.name).autocorrectionDisabled().box() }
            field("Grupo muscular") { suggestions("Ej. Pecho", $draft.group, ExerciseDraft.groups) }
            field("Tipo de registro") {
                Segments(options: ExerciseDraft.types.map { ($0.0, ["time": "Tiempo", "cardio": "Cardio"][$0.0] ?? $0.1) }, selection: $draft.type)
            }
        }
    }
    // Texto libre con un menú de los más usados.
    private func suggestions(_ placeholder: String, _ text: Binding<String>, _ list: [String]) -> some View {
        HStack(spacing: 8) {
            TextField(placeholder, text: text).autocorrectionDisabled()
            Menu {
                ForEach(list, id: \.self) { o in Button(o) { text.wrappedValue = o } }
            } label: { Image(systemName: "chevron.down").font(.footnote.bold()).foregroundStyle(pal.accent).frame(width: 40, height: 28).contentShape(Rectangle()) }
            .accessibilityLabel("Elegir de la lista")
        }
        .box()
    }

    // ---------- Músculos ----------
    private var muscles: some View {
        Card {
            Text("Músculos que trabaja").font(.headline)
            note("Tocá en el cuerpo los que trabaja y poné el % de cada serie que se lleva cada uno.")
            Segments(options: [(false, "Frente"), (true, "Espalda")], selection: $back)
            BodyView(back: back, paint: .picked(draft.muscles.map(\.zone)), animate: false, onTap: tapped)
                .frame(maxWidth: .infinity).frame(height: 330)
            ForEach(draft.muscles) { m in
                MuscleRow(muscle: binding(m)) { withAnimation { draft.muscles.removeAll { $0.id == m.id } } }
            }
            HStack(spacing: 8) {
                addMenu
                if !draft.muscles.isEmpty, Int(draft.total.rounded()) != 100, draft.total > 0 {
                    Button("Ajustar a 100%") { Keyboard.close(); draft.balance() }.buttonStyle(.secondary)
                }
            }
            if !draft.muscles.isEmpty {
                let t = Int(draft.total.rounded())
                Text("Suma: \(t)%" + (t == 100 ? "" : " (lo ideal es 100%)")).font(.footnote.weight(.semibold)).foregroundStyle(t == 100 ? pal.muted : pal.orange)
            }
        }
    }
    private func tapped(_ zone: String) {
        Keyboard.close()
        withAnimation { draft.toggle(zone) }
    }
    private func binding(_ m: ExerciseDraft.Muscle) -> Binding<ExerciseDraft.Muscle> {
        Binding(get: { draft.muscles.first { $0.id == m.id } ?? m },
                set: { v in if let i = draft.muscles.firstIndex(where: { $0.id == m.id }) { draft.muscles[i] = v } })
    }
    private var addMenu: some View {
        let mine = Zones.zones(forGroup: draft.group.trimmingCharacters(in: .whitespaces))
        let others = Zones.order.filter { !mine.contains($0) }
        return Menu {
            if !mine.isEmpty { Section("Del grupo") { ForEach(mine, id: \.self) { zoneButton($0) } } }
            Section(mine.isEmpty ? "Músculos" : "Otros músculos") { ForEach(others, id: \.self) { zoneButton($0) } }
        } label: { Label("Músculo", systemImage: "plus") }
        .menuStyle(.button).buttonStyle(.secondary)
    }
    private func zoneButton(_ z: String) -> some View {
        Button(Zones.label(z)) { draft.add(z); back = Zones.view(z) == "back" }.disabled(draft.muscles.contains { $0.zone == z })
    }

    // ---------- Lo demás ----------
    private var extras: some View {
        VStack(alignment: .leading, spacing: 14) {
            field("Equipamiento (opcional)") { suggestions("Ej. Barra", $draft.equipment, used(\.equipment, ["Barra", "Mancuernas", "Máquina", "Polea", "Peso corporal", "Banda"])) }
            field("Tipo de movimiento (opcional)") { suggestions("Ej. Empuje Horizontal", $draft.pattern, used(\.movementPattern, ["Empuje Horizontal", "Empuje Vertical", "Tracción Horizontal", "Tracción Vertical"])) }
            field("Enfoque general (opcional)") { TextField("Ej. Dominante Pecho", text: $draft.focus).box() }
            HStack {
                Text("Grupo para el radar").font(.subheadline)
                Spacer()
                Picker("Grupo para el radar", selection: $draft.radar) {
                    ForEach(ExerciseDraft.radars, id: \.0) { Text($0.1).tag($0.0) }
                }
                .pickerStyle(.menu)
            }
            .frame(minHeight: 44)
            field("Notas (opcional)") { TextField("Técnica, tempo, etc.", text: $draft.notes, axis: .vertical).lineLimit(1...5).box() }
        }
    }
    // Los que ya usa el catálogo; si no hay, unos de ejemplo.
    private func used(_ key: KeyPath<ExerciseMeta, String>, _ examples: [String]) -> [String] {
        let all = Dictionary(grouping: store.db.meta.map { $0[keyPath: key] }.filter { !$0.isEmpty }, by: { $0 }).mapValues(\.count)
        return all.isEmpty ? examples : all.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(20).map(\.key)
    }

    // ---------- Guardar ----------
    private func cancel() {
        Keyboard.close()
        if dirty { asking = true } else { dismiss() }
    }
    private func save() {
        guard !saving else { return }
        Keyboard.close()
        let d = draft, name = d.cleanName
        if name.isEmpty { problem = "Ponele un nombre al ejercicio."; return }
        if let other = store.index.find(name), other.id != d.id, d.id == nil || other.isMine {
            problem = store.index.isArchived(other.id) ? "Ya tenés «\(other.name)» archivado. Buscalo en Archivados y volvé a mostrarlo, o usá otro nombre."
                : "Ya hay un ejercicio que se llama «\(other.name)». Usá otro nombre o editá ese."
            return
        }
        saving = true
        Task {
            do {
                let id = try await store.saveExercise(id: d.id, name: name, muscleGroup: d.group.trimmingCharacters(in: .whitespaces), radarGroup: d.radarGroup, type: d.type,
                                                      notes: d.notes.trimmingCharacters(in: .whitespacesAndNewlines), anatomy: d.anatomy(d.id ?? 0), meta: d.meta(d.id ?? 0))
                if id == d.id { store.setSettings { RoutineDraft.rename(original.name, name, in: &$0) } }
                Haptics.success()
                Router.shared.say(d.id == nil ? "Ejercicio creado" : "Ejercicio guardado")
                dismiss()
                onSaved(id)
            } catch {
                problem = "No pude guardar el ejercicio. \(RutError.text(error))"
            }
            saving = false
        }
    }
}

private struct MuscleRow: View {
    @Environment(\.pal) private var pal
    @Binding var muscle: ExerciseDraft.Muscle
    let remove: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(Zones.label(muscle.zone)).font(.subheadline.weight(.semibold)).lineLimit(2)
                if !muscle.detail.isEmpty { Text(muscle.detail).font(.caption2).foregroundStyle(pal.muted).lineLimit(1) }
                Menu {
                    ForEach(Zones.roles, id: \.id) { r in Button(r.label) { muscle.role = r.id } }
                } label: {
                    HStack(spacing: 4) {
                        Text(Zones.roles.first { $0.id == muscle.role }?.label ?? "Principal")
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .font(.footnote).foregroundStyle(pal.accent).frame(minHeight: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("Papel de \(Zones.label(muscle.zone))")
            }
            Spacer(minLength: 4)
            NumberField(placeholder: "0", value: $muscle.percent, width: 62).accessibilityLabel("Porcentaje de \(Zones.label(muscle.zone))")
            Text("%").foregroundStyle(pal.muted)
            Button(action: remove) {
                Image(systemName: "xmark").font(.footnote.bold()).foregroundStyle(pal.danger).frame(width: 36, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Quitar \(Zones.label(muscle.zone))")
        }
    }
}
