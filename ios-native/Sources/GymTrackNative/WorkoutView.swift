// Pantalla del entreno en curso: ejercicios, series (kg × reps), marcar
// serie hecha (arranca el descanso), agregar/quitar series y ejercicios.
import SwiftUI
import UIKit

struct WorkoutView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var rest: RestTimer
    @Binding var isPresented: Bool
    @State private var picking = false
    @State private var confirmFinish = false
    @State private var confirmDiscard = false
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Group {
                if store.active != nil {
                    list
                } else {
                    ContentUnavailableView("Sin entreno", systemImage: "figure.strengthtraining.traditional")
                }
            }
            .navigationTitle(store.active?.name ?? "Entreno")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { isPresented = false } label: { Image(systemName: "chevron.down") }
                        .accessibilityLabel("Minimizar")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Terminar") { confirmFinish = true }
                        .bold()
                        .disabled(saving || store.active == nil)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Listo") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { RestBar() }
            .sheet(isPresented: $picking) {
                ExercisePicker { ex in
                    store.active?.blocks.append(store.makeBlock(for: ex))
                }
            }
            .confirmationDialog("¿Terminar y guardar el entreno?", isPresented: $confirmFinish, titleVisibility: .visible) {
                Button("Guardar") { Task { await finish() } }
                Button("Seguir entrenando", role: .cancel) {}
            } message: {
                Text("Solo se guardan las series marcadas como hechas (✓).")
            }
            .confirmationDialog("¿Descartar este entreno? No se guarda nada.", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Descartar", role: .destructive) {
                    rest.stop()
                    store.discardActive()
                    isPresented = false
                }
            }
            .onAppear {
                UIApplication.shared.isIdleTimerDisabled = AppSettings.keepAwake
                RestTimer.askPermissionOnce()
            }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
    }

    private var list: some View {
        List {
            if let start = store.active?.startedAt {
                HStack {
                    Label { Text(start, style: .timer).monospacedDigit() } icon: { Image(systemName: "stopwatch") }
                    Spacer()
                    Text("\(doneCount) series hechas").foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }

            ForEach(blockIDs, id: \.self) { id in
                if let bi = index(of: id) {
                    BlockSection(blockIndex: bi, onDone: { setDone(block: bi) })
                }
            }
            .onMove { from, to in store.active?.blocks.move(fromOffsets: from, toOffset: to) }

            Section {
                Button { picking = true } label: { Label("Agregar ejercicio", systemImage: "plus") }
                Button(role: .destructive) { confirmDiscard = true } label: { Label("Descartar entreno", systemImage: "trash") }
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
    }

    private var blockIDs: [UUID] { store.active?.blocks.map(\.id) ?? [] }
    private func index(of id: UUID) -> Int? { store.active?.blocks.firstIndex { $0.id == id } }
    private var doneCount: Int { store.active?.blocks.reduce(0) { $0 + $1.sets.filter(\.done).count } ?? 0 }

    // Al marcar una serie: arranca el descanso. Avisa el nombre de lo que sigue.
    private func setDone(block bi: Int) {
        guard let w = store.active, w.blocks.indices.contains(bi) else { return }
        let b = w.blocks[bi]
        let next: String
        if b.sets.contains(where: { !$0.done }) { next = b.name }
        else if w.blocks.indices.contains(bi + 1) { next = w.blocks[bi + 1].name }
        else { next = "" }
        rest.start(seconds: AppSettings.restSeconds, next: next)
    }

    private func finish() async {
        saving = true
        rest.stop()
        await store.finishActive()
        saving = false
        isPresented = false
    }
}

private struct BlockSection: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var rest: RestTimer
    let blockIndex: Int
    let onDone: () -> Void

    var body: some View {
        if let block = store.active?.blocks[safe: blockIndex] {
            Section {
                ForEach(Array(block.sets.enumerated()), id: \.element.id) { si, set in
                    SetRow(number: si + 1, set: binding(set: si)) { nowDone in
                        if nowDone { onDone() }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            store.active?.blocks[blockIndex].sets.remove(at: si)
                        } label: { Label("Borrar", systemImage: "trash") }
                    }
                }
                Button {
                    let last = block.sets.last
                    store.active?.blocks[blockIndex].sets.append(
                        .init(weight: last?.weight, reps: last?.reps, kind: last?.kind == .warmup ? .normal : (last?.kind ?? .normal))
                    )
                } label: {
                    Label("Serie", systemImage: "plus").font(.subheadline)
                }
            } header: {
                HStack {
                    Text(block.name).font(.headline).textCase(nil).foregroundStyle(.primary)
                    Spacer()
                    Menu {
                        Button(role: .destructive) {
                            store.active?.blocks.remove(at: blockIndex)
                        } label: { Label("Quitar ejercicio", systemImage: "minus.circle") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            } footer: {
                if let last = store.lastSets(for: block.exerciseId), !last.isEmpty {
                    Text("Última vez: " + last.filter { $0.kind != .warmup }.prefix(5)
                        .map { "\(formatKg($0.weight))×\($0.reps)" }.joined(separator: "  "))
                }
            }
        }
    }

    private func binding(set si: Int) -> Binding<ActiveWorkout.SetEntry> {
        Binding(
            get: { store.active?.blocks[safe: blockIndex]?.sets[safe: si] ?? .init() },
            set: { new in
                guard store.active?.blocks[safe: blockIndex]?.sets[safe: si] != nil else { return }
                store.active?.blocks[blockIndex].sets[si] = new
            }
        )
    }
}

private struct SetRow: View {
    let number: Int
    @Binding var set: ActiveWorkout.SetEntry
    let onToggle: (Bool) -> Void
    @State private var weightText = ""
    @State private var repsText = ""

    var body: some View {
        HStack(spacing: 10) {
            Button { set.kind = set.kind.next } label: {
                if set.kind == .normal {
                    Text("\(number)").font(.subheadline.monospacedDigit()).frame(width: 22, height: 22)
                        .foregroundStyle(.secondary)
                } else {
                    KindBadge(kind: set.kind)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tipo de serie: \(set.kind.label)")

            field("kg", text: $weightText, keyboard: .decimalPad)
                .onChange(of: weightText) { _, t in set.weight = parseNumber(t) }
            Text("×").foregroundStyle(.secondary)
            field("reps", text: $repsText, keyboard: .numberPad)
                .onChange(of: repsText) { _, t in set.reps = parseNumber(t).map { Int($0) } }

            Spacer(minLength: 4)

            Button {
                set.done.toggle()
                if set.done { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
                onToggle(set.done)
            } label: {
                Image(systemName: set.done ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(set.done ? Theme.accent : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(set.done ? "Serie hecha" : "Marcar serie hecha")
        }
        .opacity(set.done ? 0.75 : 1)
        .onAppear {
            weightText = set.weight.map(formatKg) ?? ""
            repsText = set.reps.map(String.init) ?? ""
        }
    }

    private func field(_ placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        TextField(placeholder, text: text)
            .keyboardType(keyboard)
            .multilineTextAlignment(.center)
            .font(.body.monospacedDigit())
            .frame(width: 64)
            .padding(.vertical, 6)
            .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 8))
    }
}

// Descanso: cuenta atrás con −15 / +15 / saltar.
private struct RestBar: View {
    @EnvironmentObject private var rest: RestTimer

    var body: some View {
        if let end = rest.endAt {
            TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                let left = max(0, end.timeIntervalSince(ctx.date))
                VStack(spacing: 8) {
                    ProgressView(value: rest.total > 0 ? 1 - left / rest.total : 1)
                    HStack {
                        Button { rest.add(-15) } label: { Text("−15").monospacedDigit() }
                        Spacer()
                        VStack(spacing: 0) {
                            Text(timeString(left)).font(.title.bold().monospacedDigit())
                            if !rest.label.isEmpty {
                                Text("Luego: \(rest.label)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer()
                        Button { rest.add(15) } label: { Text("+15").monospacedDigit() }
                    }
                    Button("Saltar descanso") { rest.stop() }.font(.footnote)
                }
                .buttonStyle(.bordered)
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
            }
        }
    }

    private func timeString(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct ExercisePicker: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    let onPick: (Exercise) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(grouped, id: \.0) { group, items in
                    Section(group) {
                        ForEach(items) { ex in
                            Button {
                                onPick(ex)
                                dismiss()
                            } label: {
                                HStack {
                                    Text(ex.name)
                                    Spacer()
                                    if ex.userId != nil { Image(systemName: "person.fill").font(.caption).foregroundStyle(.secondary) }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Buscar ejercicio")
            .navigationTitle("Agregar ejercicio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
            }
        }
    }

    private var grouped: [(String, [Exercise])] {
        let q = query.trimmingCharacters(in: .whitespaces).folding(options: .diacriticInsensitive, locale: nil).lowercased()
        let items = store.pickableExercises.filter {
            q.isEmpty || $0.name.folding(options: .diacriticInsensitive, locale: nil).lowercased().contains(q)
        }
        let dict = Dictionary(grouping: items) { ($0.muscleGroup?.isEmpty == false ? $0.muscleGroup! : "Otros") }
        return dict.keys.sorted().map { ($0, dict[$0]!) }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
