// Crear o cambiar una rutina: nombre, días, ejercicios con sus series y reps,
// y el plan por ciclos.
import GymTrackCore
import SwiftUI

struct RoutineEditor: View {
    let routine: Routine?
    var body: some View {
        RoutineEditorBody(routine: routine)
            .themed()
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(26)
    }
}

private struct RoutineEditorBody: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    @State private var original: RoutineDraft
    @State private var draft: RoutineDraft
    @State private var picking = false
    @State private var asking = false
    @State private var saving = false
    @State private var problem: String?
    @State private var info: Exercise?
    @State private var maxes: [String: Double] = [:]     // máximo estimado con el historial, en kg

    init(routine: Routine?) {
        let s = Store.shared
        let d = routine.map { RoutineDraft($0, settings: s.settings, index: s.index, catalog: s.db.exercises) } ?? RoutineDraft()
        _original = State(initialValue: d)
        _draft = State(initialValue: d)
    }

    private var dirty: Bool { draft != original }

    var body: some View {
        VStack(spacing: 0) {
            RutEditorBar(title: draft.id == nil ? "Nueva rutina" : "Editar rutina", action: draft.id == nil ? "Crear" : "Guardar", busy: saving, cancel: cancel, done: save)
            List {
                nameAndDays
                exerciseRows
                planRows
                saveRow
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .environment(\.defaultMinListRowHeight, 10)
        }
        .background(pal.bg.ignoresSafeArea())
        .disabled(saving)
        // Con cambios sin guardar no se cierra deslizando: hay que decir si se descartan.
        .interactiveDismissDisabled(dirty || saving)
        .confirmationDialog("¿Descartar los cambios?", isPresented: $asking, titleVisibility: .visible) {
            Button("Descartar", role: .destructive) { dismiss() }
            Button("Seguir editando", role: .cancel) {}
        } message: { Text("Lo que cambiaste en esta rutina no se guardó.") }
        .notice($problem)
        .sheet(isPresented: $picking) {
            ExercisePickerSheet(already: draft.exercises.map(\.id)) { list in withAnimation { draft.add(list) } }
        }
        .sheet(item: $info) { ExerciseInfoSheet(exercise: $0) }
        .onAppear(perform: estimate)
        .task {
            guard Demo.on, Demo.screen == "rutinas-elegir" else { return }
            try? await Task.sleep(nanoseconds: 700_000_000)
            picking = true
        }
        .onChange(of: draft.exercises) { _, _ in estimate() }
    }

    private func estimate() {
        var out: [String: Double] = [:]
        for e in draft.exercises where e.type == "weight" { out[RoutinePlan.key(e.name)] = RoutinePlan.estimateMax(for: e, workouts: store.db.workouts) }
        maxes = out
    }
    private func cancel() {
        Keyboard.close()
        if dirty { asking = true } else { dismiss() }
    }
    private func save() {
        guard !saving else { return }
        Keyboard.close()
        if let p = draft.problem { problem = p; return }
        saving = true
        let d = draft
        Task {
            do {
                let id = try await store.saveRoutine(id: d.id, name: d.cleanName, scheduledDay: d.scheduledDay, exerciseIds: d.exercises.map(\.id))
                let workouts = store.db.workouts, units = store.units
                store.setSettings { d.write(to: &$0, routineId: id, workouts: workouts, units: units) }
                Haptics.success()
                Router.shared.say(d.id == nil ? "Rutina creada" : "Rutina guardada")
                dismiss()
            } catch {
                problem = "No pude guardar la rutina. \(RutError.text(error))"
            }
            saving = false
        }
    }

    // ---------- Nombre y días ----------
    private static let dayLetters = ["monday": "L", "tuesday": "M", "wednesday": "X", "thursday": "J", "friday": "V", "saturday": "S", "sunday": "D"]
    @ViewBuilder private var nameAndDays: some View {
        VStack(alignment: .leading, spacing: 6) {
            label("Título de la rutina")
            TextField("Ej. Upper A", text: $draft.name).autocorrectionDisabled().submitLabel(.done).box()
        }
        .editorRow()
        VStack(alignment: .leading, spacing: 6) {
            label("Qué días la hacés")
            HStack(spacing: 6) { ForEach(Dates.weekKeys, id: \.self) { day($0) } }
        }
        .editorRow()
    }
    private func label(_ t: String) -> some View { Text(t).font(.footnote).foregroundStyle(pal.muted) }
    private func day(_ k: String) -> some View {
        let on = draft.days.contains(k)
        return Button {
            if on { draft.days.remove(k) } else { draft.days.insert(k) }
            Haptics.tap()
        } label: {
            Text(Self.dayLetters[k] ?? "").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(on ? pal.onAccent : pal.text)
                .background(on ? pal.accent : pal.panel2, in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(on ? Color.clear : pal.line, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Dates.dayLabel(k)).accessibilityAddTraits(on ? .isSelected : [])
    }

    // ---------- Ejercicios ----------
    @ViewBuilder private var exerciseRows: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(draft.exercises.isEmpty ? "Ejercicios" : "Ejercicios (\(draft.exercises.count))").font(.headline)
            if draft.exercises.count > 1 { hint("Mantené presionado \(Image(systemName: "line.3.horizontal")) y arrastrá para cambiar el orden.") }
            if !draft.exercises.isEmpty { hint("Para un rango de reps escribí 8,10.") }
            if draft.exercises.isEmpty { hint("Todavía no hay ejercicios. Tocá «Agregar ejercicios» para elegirlos.") }
        }
        .padding(.top, 8).editorRow()
        ForEach(draft.exercises) { e in
            RoutineExerciseRow(number: (draft.exercises.firstIndex(of: e) ?? 0) + 1, name: store.name(e), type: e.type, byPlan: draft.planOn && e.type != "time" && draft.follows(e),
                               goal: Binding(get: { draft.goal(e) }, set: { draft.setGoal(e, $0) }),
                               open: { Keyboard.close(); info = e },
                               remove: { withAnimation { draft.exercises.removeAll { $0.id == e.id } } })
                .editorRow()
        }
        .onMove { from, to in
            if let i = from.first { draft.move(from: i, to: to); Haptics.tap() }
        }
        Button { Keyboard.close(); picking = true } label: { Label("Agregar ejercicios", systemImage: "plus") }
            .buttonStyle(.secondary).editorRow()
    }
    private func hint(_ t: LocalizedStringKey) -> some View { Text(t).font(.caption).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true) }

    // ---------- Plan por ciclos ----------
    @ViewBuilder private var planRows: some View {
        Toggle(isOn: $draft.planOn.animation()) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Planificar por ciclos").font(.headline)
                hint("Peso y reps de cada serie según el ciclo. Si lo dejás apagado, anotás el peso a mano como siempre.")
            }
        }
        .padding(.top, 10).editorRow()
        if draft.planOn {
            PlanEditor(draft: $draft, maxes: maxes, units: store.units, names: Dictionary(draft.exercises.map { ($0.id, store.name($0)) }, uniquingKeysWith: { a, _ in a })).editorRow()
        }
    }

    private var saveRow: some View {
        Button(draft.id == nil ? "Crear rutina" : "Guardar cambios", action: save).buttonStyle(.primary)
            .padding(.top, 10).padding(.bottom, 24).editorRow()
    }
}

private extension View {
    // Fila de la lista sin nada propio de iOS. Tocar un lugar vacío cierra el teclado.
    func editorRow() -> some View {
        listRowBackground(Color.black.opacity(0.0001).onTapGesture { Keyboard.close() })
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
    }
}

// Un ejercicio con sus cuadros de series y reps.
private struct RoutineExerciseRow: View {
    @Environment(\.pal) private var pal
    @Environment(\.dynamicTypeSize) private var typeSize
    let number: Int
    let name: String, type: String
    let byPlan: Bool
    @Binding var goal: RoutineSets.Entry
    let open: () -> Void
    let remove: () -> Void

    var body: some View {
        Group {
            if typeSize >= .xxLarge {
                VStack(alignment: .leading, spacing: 4) { HStack(spacing: 8) { title; close }; boxes }
            } else {
                HStack(spacing: 8) { title; boxes; close }
            }
        }
        .padding(.leading, 10).padding(.trailing, 2).padding(.vertical, 7)
        .background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.line, lineWidth: 1))
        .contentShape(.dragPreview, RoundedRectangle(cornerRadius: 12))
    }
    private var title: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal").foregroundStyle(pal.muted).frame(width: 22, height: 44).accessibilityHidden(true)
            Text("\(number)").font(.caption.bold().monospacedDigit()).foregroundStyle(pal.muted)
            Text(name).font(.subheadline.weight(.semibold)).lineLimit(3).minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle()).onTapGesture(perform: open)
                .accessibilityAddTraits(.isButton).accessibilityHint("Ver qué trabaja y cómo se hace")
        }
    }
    @ViewBuilder private var boxes: some View {
        if type == "cardio" {
            Text("Cardio").font(.caption).foregroundStyle(pal.muted)
        } else if byPlan {
            Text("Por ciclo").font(.caption.weight(.semibold)).foregroundStyle(pal.muted)
        } else {
            HStack(alignment: .bottom, spacing: 5) {
                GoalBox(label: "Series", spoken: "Series de \(name)", isSets: true, text: $goal.sets)
                Text("×").foregroundStyle(pal.muted).frame(height: 44).accessibilityHidden(true)
                if type == "time" { GoalBox(label: "Seg", spoken: "Segundos de \(name)", isSets: false, text: $goal.sec) }
                else { GoalBox(label: "Reps", spoken: "Reps de \(name)", isSets: false, text: $goal.reps) }
            }
        }
    }
    private var close: some View {
        Button(action: remove) {
            Image(systemName: "xmark").font(.footnote.bold()).foregroundStyle(pal.danger).frame(width: 36, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Quitar \(name)")
    }
}

// Cuadro con el nombre arriba. En reps se puede escribir un rango: la coma del
// teclado de números se vuelve guion.
private struct GoalBox: View {
    @Environment(\.pal) private var pal
    let label: String, spoken: String
    let isSets: Bool
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 2) {
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(pal.muted).accessibilityHidden(true)
            TextField("–", text: $text)
                .keyboardType(isSets ? .numberPad : .decimalPad)
                .multilineTextAlignment(.center).font(.body.weight(.semibold).monospacedDigit())
                .minimumScaleFactor(0.7)
                .focused($focused)
                .frame(width: isSets ? 44 : 62, height: 44)
                .background(pal.bg, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(focused ? pal.accent : pal.line, lineWidth: 1))
                .accessibilityLabel(spoken)
        }
        .onChange(of: text) { _, t in
            let clean = isSets ? String(t.filter { $0.isASCII && $0.isNumber }.prefix(2)) : RoutineSets.typeRange(t)
            if clean != t { text = clean }
        }
        .onChange(of: focused) { _, on in
            guard !on else { return }
            let done = isSets ? RoutineSets.cleanSets(text).map(String.init) ?? "" : RoutineSets.rangeText(text)
            if done != text { text = done }
        }
    }
}

// Ciclos, fechas y pesos de referencia.
private struct PlanEditor: View {
    @Environment(\.pal) private var pal
    @Binding var draft: RoutineDraft
    let maxes: [String: Double]
    let units: Units
    let names: [Int: String]
    @State private var showCycles = false

    var body: some View {
        Card {
            cycles
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    small("Empieza")
                    DatePicker("Empieza", selection: start, displayedComponents: .date).labelsHidden().frame(minHeight: 44)
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 4) {
                    small("Días por ciclo")
                    PlanBox(text: $draft.planDays, spoken: "Días por ciclo", integer: true).frame(width: 96)
                }
            }
            // Si ningún ejercicio sigue los ciclos, el plan solo mueve las series o los minutos.
            if draft.only == nil || draft.exercises.contains(where: draft.follows) {
                phases
                Button { add() } label: { Label("Ciclo", systemImage: "plus") }.buttonStyle(.secondary)
                small("Podés poner 10/8/6 en reps o 70/75/80 en % para que cambie en cada serie. Al terminar el último ciclo vuelve al primero.")
            }
            refs
            if let now { Text(now).font(.footnote.weight(.semibold)).foregroundStyle(pal.accent).fixedSize(horizontal: false, vertical: true) }
        }
    }
    private func small(_ t: String) -> some View { Text(t).font(.caption).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true) }
    private var start: Binding<Date> {
        Binding(get: { Dates.day(draft.planStart) ?? Date() }, set: { draft.planStart = Dates.iso($0) })
    }
    private var now: String? {
        let p = draft.plan(workouts: [], units: units)
        return p.phases.isEmpty ? nil : "Hoy: " + p.label(units: units)
    }
    private func add() {
        withAnimation { draft.phases.append(draft.phases.last?.copy ?? .init(sets: "3", reps: "12", pct: "65")) }
    }

    // ---------- Ciclos listos ----------
    @ViewBuilder private var cycles: some View {
        Button { Keyboard.close(); withAnimation { showCycles.toggle() } } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Elegir un ciclo listo").font(.subheadline.weight(.semibold))
                    if !draft.cycleName.isEmpty { Text(draft.cycleName).font(.caption).foregroundStyle(pal.accent) }
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.down").font(.footnote.bold()).foregroundStyle(pal.muted).rotationEffect(.degrees(showCycles ? 180 : 0))
            }
            .padding(.horizontal, 12).frame(minHeight: 48)
            .background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint(showCycles ? "Cerrar la lista" : "Abrir la lista")
        if showCycles { ForEach(ReadyCycle.all) { cycleRow($0) } }
    }
    private func cycleRow(_ c: ReadyCycle) -> some View {
        Button {
            withAnimation { draft.use(c, settings: Store.shared.settings); showCycles = false }
            Haptics.tap()
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(c.name).font(.subheadline.weight(.semibold))
                    RutTag(c.level, color: pal.orange)
                }
                small(c.length); small(c.fullText)
                Text("Fuente: \(c.source)").font(.caption2).foregroundStyle(pal.muted)
            }
            .multilineTextAlignment(.leading)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(c.name == draft.cycleName ? pal.accent : pal.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var phases: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                head("Ciclo").frame(width: 38); head("Series").frame(width: 56); head("Reps").frame(maxWidth: .infinity); head("% peso").frame(maxWidth: .infinity)
                Color.clear.frame(width: 34, height: 1)
            }
            ForEach(Array(draft.phases.enumerated()), id: \.element.id) { i, p in
                phaseRow(i, p)
                // Los otros días de esa semana: 1·2, 1·3
                ForEach(Array(p.more.enumerated()), id: \.element.id) { d, m in phaseRow(i, m, day: d + 1) }
                if p.add != 0 { small("Ciclo \(i + 1): \(units.full(p.add)) más en cada serie.").frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
    }
    private func head(_ t: String) -> some View { Text(t).font(.caption2.weight(.semibold)).foregroundStyle(pal.muted).lineLimit(1).minimumScaleFactor(0.7) }
    private func field(_ p: RoutineDraft.PhaseText, _ k: WritableKeyPath<RoutineDraft.PhaseText, String>) -> Binding<String> {
        Binding(get: {
            for q in draft.phases {
                if q.id == p.id { return q[keyPath: k] }
                if let m = q.more.first(where: { $0.id == p.id }) { return m[keyPath: k] }
            }
            return ""
        }, set: { v in
            for i in draft.phases.indices {
                if draft.phases[i].id == p.id { draft.phases[i][keyPath: k] = v; return }
                if let j = draft.phases[i].more.firstIndex(where: { $0.id == p.id }) { draft.phases[i].more[j][keyPath: k] = v; return }
            }
        })
    }
    // day: 0 es el primer día de la semana.
    private func phaseRow(_ i: Int, _ p: RoutineDraft.PhaseText, day: Int = 0) -> some View {
        let which = "ciclo \(i + 1)" + (day > 0 ? ", día \(day + 1)" : "")
        return HStack(spacing: 6) {
            Text(day > 0 || !p.more.isEmpty ? "\(i + 1)·\(day + 1)" : "\(i + 1)").font(.subheadline.bold()).foregroundStyle(pal.muted).frame(width: 38)
            PlanBox(text: field(p, \.sets), spoken: "Series del \(which)", integer: true).frame(width: 56)
            PlanBox(text: field(p, \.reps), spoken: "Reps del \(which)", integer: false)
            PlanBox(text: field(p, \.pct), spoken: "Porcentaje del \(which)", integer: false)
            if day > 0 { Color.clear.frame(width: 34, height: 1) } else { remove(i, p) }
        }
    }
    private func remove(_ i: Int, _ p: RoutineDraft.PhaseText) -> some View {
        Button { withAnimation { draft.phases.removeAll { $0.id == p.id } } } label: {
            Image(systemName: "xmark").font(.footnote.bold()).foregroundStyle(draft.phases.count < 2 ? pal.line : pal.danger)
                .frame(width: 34, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(draft.phases.count < 2).accessibilityLabel("Quitar ciclo \(i + 1)")
    }

    @ViewBuilder private var refs: some View {
        let list = draft.canFollow
        Text("Qué ejercicios siguen el ciclo").font(.headline).padding(.top, 4)
        small("Al lado va su peso de referencia: el 100% de cada ejercicio, normalmente tu máximo de 1 repetición (\(units.label)). Si está vacío uso el que se ve en gris, con tu historial.")
        if list.isEmpty { small("Agregá ejercicios con peso para ponerles referencia.") }
        ForEach(list) { refRow($0) }
        if draft.only != nil {
            Toggle(isOn: Binding(get: { draft.others != nil }, set: { draft.setOthers($0) })) {
                small("Los demás: una serie más antes del final y una menos la última semana")
            }
            .frame(minHeight: 44)
        }
    }
    private func refRow(_ e: Exercise) -> some View {
        let k = RoutinePlan.key(e.name), on = draft.follows(e), name = names[e.id] ?? e.name
        return HStack(spacing: 8) {
            Button { withAnimation { draft.setFollows(e, !on) }; Haptics.tap() } label: {
                HStack(spacing: 8) {
                    Image(systemName: on ? "checkmark.square.fill" : "square").font(.title3).foregroundStyle(on ? pal.accent : pal.muted)
                    Text(name).font(.subheadline).lineLimit(2).multilineTextAlignment(.leading)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("\(name) sigue el ciclo").accessibilityAddTraits(on ? .isSelected : [])
            Spacer(minLength: 8)
            if e.type == "reps" {
                Text("solo reps").font(.caption).foregroundStyle(pal.muted)
            } else {
                NumberField(placeholder: !on ? "–" : maxes[k].map { units.text(RoutinePlan.roundToPlates($0, units)) } ?? units.label, value: ref(k), width: 92)
                    .disabled(!on).opacity(on ? 1 : 0.4)
                    .accessibilityLabel("Peso de referencia de \(name)")
            }
        }
    }
    private func ref(_ k: String) -> Binding<Double?> {
        Binding(get: { draft.refs[k].map(units.fineValue) }, set: { v in
            if let v, v > 0 { draft.refs[k] = units.toKg(v) } else { draft.refs[k] = nil }
        })
    }
}

private struct PlanBox: View {
    @Environment(\.pal) private var pal
    @Binding var text: String
    let spoken: String
    let integer: Bool
    @FocusState private var focused: Bool
    var body: some View {
        TextField("–", text: $text)
            .keyboardType(integer ? .numberPad : .numbersAndPunctuation).submitLabel(.done)
            .multilineTextAlignment(.center).font(.body.weight(.semibold).monospacedDigit()).minimumScaleFactor(0.6)
            .focused($focused)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(pal.panel2, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(focused ? pal.accent : pal.line, lineWidth: 1))
            .accessibilityLabel(spoken)
            .onChange(of: text) { _, t in
                guard integer else { return }
                let c = String(t.filter { $0.isASCII && $0.isNumber }.prefix(4))
                if c != t { text = c }
            }
    }
}
