import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: Store
    @Binding var showWorkout: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        stat("\(store.workoutsThisWeek)", "entrenos esta semana")
                        stat("\(store.history.count)", "en total")
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    if store.active != nil {
                        Button { showWorkout = true } label: {
                            Label("Volver al entreno en curso", systemImage: "play.circle.fill")
                        }
                    } else {
                        Button {
                            store.start(routine: nil)
                            showWorkout = true
                        } label: {
                            Label("Empezar entreno libre", systemImage: "plus.circle.fill")
                        }
                    }
                }

                if let last = store.history.first {
                    Section("Último entreno") {
                        NavigationLink(value: last.id) { WorkoutRowView(workout: last) }
                    }
                }

                if !store.pending.isEmpty {
                    Section {
                        Label("\(store.pending.count) entreno(s) esperando señal para subir", systemImage: "icloud.and.arrow.up")
                            .foregroundStyle(.orange)
                        Button("Reintentar ahora") { Task { await store.flushPending() } }
                    }
                }

                if let err = store.lastError {
                    Section { Text(err).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("GymTrack")
            .navigationDestination(for: Int.self) { id in WorkoutDetailView(workoutId: id) }
            .refreshable { await store.refresh() }
            .overlay { if store.loading && store.history.isEmpty { ProgressView() } }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(size: 34, weight: .bold, design: .rounded))
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct RoutinesView: View {
    @EnvironmentObject private var store: Store
    @Binding var showWorkout: Bool
    @State private var replacing: Routine?

    var body: some View {
        NavigationStack {
            List {
                if store.routines.isEmpty {
                    Text("Todavía no tenés rutinas. Por ahora se crean en la web.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.routines) { r in
                    let list = store.exerciseList(for: r)
                    Button {
                        if store.active != nil { replacing = r } else { start(r) }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(r.name).font(.headline)
                                if let day = r.scheduledDay, !day.isEmpty {
                                    Text(day).font(.caption).padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Theme.card, in: Capsule())
                                }
                                Spacer()
                                Image(systemName: "play.fill").foregroundStyle(Theme.accent)
                            }
                            Text(list.map(\.name).joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("Rutinas")
            .refreshable { await store.refresh() }
            .confirmationDialog("Ya tenés un entreno en curso",
                                isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } }),
                                titleVisibility: .visible) {
                Button("Descartarlo y empezar \(replacing?.name ?? "")", role: .destructive) {
                    if let r = replacing { start(r) }
                    replacing = nil
                }
                Button("Volver al que está en curso") { replacing = nil; showWorkout = true }
                Button("Cancelar", role: .cancel) { replacing = nil }
            }
        }
    }

    private func start(_ r: Routine) {
        store.start(routine: r)
        showWorkout = true
    }
}

struct HistoryView: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        NavigationStack {
            List {
                ForEach(groups, id: \.title) { g in
                    Section(g.title) {
                        ForEach(g.items) { w in
                            NavigationLink(value: w.id) { WorkoutRowView(workout: w) }
                        }
                    }
                }
            }
            .navigationTitle("Historial")
            .navigationDestination(for: Int.self) { id in WorkoutDetailView(workoutId: id) }
            .refreshable { await store.refresh() }
        }
    }

    private var groups: [(title: String, items: [WorkoutDetail])] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_CR")
        f.dateFormat = "LLLL yyyy"
        var out: [(title: String, items: [WorkoutDetail])] = []
        for w in store.history.prefix(300) {
            let t = f.string(from: w.date).capitalized
            if out.last?.title == t { out[out.count - 1].items.append(w) } else { out.append((t, [w])) }
        }
        return out
    }
}

struct WorkoutRowView: View {
    let workout: WorkoutDetail

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(workout.name).font(.headline)
            Text(workout.date.formatted(.dateTime.weekday(.wide).day().month().hour().minute()))
                .font(.caption).foregroundStyle(.secondary)
            Text("\(workout.blocks.count) ejercicios · \(workout.workSetCount) series · \(formatKg(workout.volume)) kg")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct WorkoutDetailView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let workoutId: Int
    @State private var confirmDelete = false

    var body: some View {
        if let w = store.history.first(where: { $0.id == workoutId }) {
            List {
                Section {
                    LabeledContent("Fecha", value: w.date.formatted(date: .complete, time: .shortened))
                    if let m = w.durationMinutes { LabeledContent("Duración", value: "\(m) min") }
                    LabeledContent("Volumen", value: "\(formatKg(w.volume)) kg")
                }
                ForEach(w.blocks) { b in
                    Section(b.name) {
                        ForEach(Array(b.sets.enumerated()), id: \.offset) { i, s in
                            HStack {
                                Text("\(i + 1)").foregroundStyle(.secondary).frame(width: 24, alignment: .leading)
                                if s.kind != .normal { KindBadge(kind: s.kind) }
                                Text("\(formatKg(s.weight)) kg × \(s.reps)")
                                Spacer()
                                if !s.note.isEmpty { Text(s.note).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                Section {
                    Button("Borrar este entreno", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle(w.name)
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("¿Borrar este entreno? No se puede deshacer.", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Borrar", role: .destructive) {
                    Task { await store.deleteWorkout(workoutId); dismiss() }
                }
            }
        } else {
            Text("Este entreno ya no está.").foregroundStyle(.secondary)
        }
    }
}

struct KindBadge: View {
    let kind: SetKind
    var body: some View {
        Text(kind.short)
            .font(.caption2.bold())
            .frame(width: 20, height: 20)
            .background(kind == .warmup ? Color.blue.opacity(0.35) : kind == .drop ? Color.purple.opacity(0.4) : Color.red.opacity(0.4),
                        in: RoundedRectangle(cornerRadius: 5))
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @State private var restSeconds = AppSettings.restSeconds
    @State private var voice = AppSettings.voiceCues
    @State private var keepAwake = AppSettings.keepAwake

    var body: some View {
        NavigationStack {
            Form {
                Section("Cuenta") {
                    LabeledContent("Correo", value: store.session?.email ?? "")
                    if let s = store.lastSync {
                        LabeledContent("Datos al día", value: s.formatted(date: .abbreviated, time: .shortened))
                    }
                    Button("Cerrar sesión", role: .destructive) { Task { await store.signOut() } }
                }
                Section {
                    Stepper("Descanso: \(restSeconds) s", value: $restSeconds, in: 15...600, step: 15)
                        .onChange(of: restSeconds) { _, v in AppSettings.restSeconds = v }
                    Toggle("Avisar con voz (si no, pitidos)", isOn: $voice)
                        .onChange(of: voice) { _, v in AppSettings.voiceCues = v }
                    Toggle("Pantalla encendida en el entreno", isOn: $keepAwake)
                        .onChange(of: keepAwake) { _, v in AppSettings.keepAwake = v }
                } header: {
                    Text("Entreno")
                } footer: {
                    Text("Los avisos bajan un momento el volumen de la música y lo vuelven a subir. Con la pantalla bloqueada llega una notificación.")
                }
                Section {
                    LabeledContent("Versión", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                } footer: {
                    Text("Rutinas, ejercicios nuevos, progreso, comida y el resto siguen en la web por ahora.")
                }
            }
            .navigationTitle("Ajustes")
        }
    }
}
