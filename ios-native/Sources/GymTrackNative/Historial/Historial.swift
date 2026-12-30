// Todos los entrenos, por fecha o por ejercicio.
import GymTrackCore
import SwiftUI

struct HistorialSheet: View {
    var body: some View { SheetPage("Historial") { HistorialContent() } }
}

private struct HistorialContent: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    @State private var byExercise = false
    @State private var query = ""
    @State private var months: [HistoryText.Month] = []
    @State private var sessions: [HistoryText.Sessions] = []
    @State private var open: Workout?
    @State private var openSessions: HistoryText.Sessions?
    @State private var ready = false

    private struct Key: Equatable { var version: Int; var query: String; var byExercise: Bool }

    var body: some View {
        if !store.pendingWorkouts.isEmpty { PendingCard() }
        Segments(options: [(false, "Entrenos"), (true, "Por ejercicio")], selection: $byExercise)
        RutSearch(placeholder: byExercise ? "Buscar ejercicio" : "Buscar rutina o ejercicio", text: $query)
        if ready, byExercise ? sessions.isEmpty : months.isEmpty { EmptyNote(emptyText) }
        LazyVStack(alignment: .leading, spacing: 10) {
            if byExercise { exerciseList } else { workoutList }
        }
        .onAppear(perform: load)
        .onChange(of: Key(version: store.version, query: query, byExercise: byExercise)) { _, _ in load() }
        .sheet(item: $open) { WorkoutDetailSheet(workout: $0) }
        .sheet(item: $openSessions) { ExerciseSessionsSheet(sessions: $0) }
        .task {
            guard Demo.on, Demo.screen == "historial-detalle" else { return }
            try? await Task.sleep(nanoseconds: 900_000_000)
            open = store.db.workouts.first
        }
    }
    private var emptyText: String {
        query.isEmpty ? (store.loading ? "Cargando tus entrenos…" : "No hay sesiones registradas.") : "No encontré nada con «\(query)»."
    }
    private func load() {
        if byExercise {
            let words = RutinasData.words(query)
            sessions = HistoryText.byExercise(store.db.workouts).filter { s in
                let ex = s.exerciseId.flatMap { store.index.byId[$0] }
                let text = ex.map(store.settings.searchText) ?? ExerciseGuide.norm(s.name)
                return words.allSatisfy(text.contains)
            }
        } else {
            months = HistoryText.byMonth(HistoryText.search(store.db.workouts, query, name: { store.name($0) }))
        }
        ready = true
    }

    private var workoutList: some View {
        ForEach(months) { m in
            HStack(alignment: .firstTextBaseline) {
                Text(m.title).font(.headline)
                Spacer()
                Text("\(m.workouts.count) \(m.workouts.count == 1 ? "entreno" : "entrenos")").font(.caption).foregroundStyle(pal.muted)
            }
            .padding(.top, 6)
            ForEach(m.workouts) { w in
                Button { Keyboard.close(); open = w } label: {
                    HistoryRow(title: w.name, sub: HistoryText.dateTime(w.date), detail: HistoryText.summary(w, units: store.units), pending: w.pending)
                }
                .buttonStyle(.plain)
            }
        }
    }
    private var exerciseList: some View {
        ForEach(sessions) { s in
            Button { Keyboard.close(); openSessions = s } label: {
                HistoryRow(title: s.items.first.map { store.name($0.block) } ?? s.name, sub: "\(s.items.count) \(s.items.count == 1 ? "sesión" : "sesiones")",
                           detail: s.items.first.map { "Última: \(Dates.ago($0.workout.date))" } ?? "", pending: false)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct HistoryRow: View {
    @Environment(\.pal) private var pal
    let title: String, sub: String, detail: String
    let pending: Bool
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title).font(.subheadline.bold()).lineLimit(2).multilineTextAlignment(.leading)
                    if pending { RutTag("por subir", color: pal.orange) }
                }
                Text(sub).font(.footnote).foregroundStyle(pal.accent)
                Text(detail).font(.footnote).foregroundStyle(pal.muted).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(pal.muted)
        }
        .padding(13)
        .background(pal.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(pal.line, lineWidth: 1))
        .contentShape(Rectangle())
    }
}

// Entrenos guardados en el teléfono que todavía no llegaron a la cuenta.
private struct PendingCard: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    @State private var busy = false
    var body: some View {
        let list = store.pendingWorkouts
        Card {
            Label(list.count == 1 ? "1 entreno por subir" : "\(list.count) entrenos por subir", systemImage: "icloud.and.arrow.up").font(.headline).foregroundStyle(pal.orange)
            Text(store.online ? "Están guardados en el teléfono." : "Sin señal. Están guardados en el teléfono y suben solos cuando vuelva.").font(.footnote).foregroundStyle(pal.muted)
            ForEach(list) { p in
                if let e = p.lastError {
                    Text("No pude subir «\(p.name)»: \(e)").font(.footnote).foregroundStyle(pal.danger).fixedSize(horizontal: false, vertical: true)
                }
            }
            Button(busy ? "Subiendo…" : "Subir ahora") {
                busy = true
                Task { await store.flush(); busy = false }
            }
            .buttonStyle(.secondary).disabled(busy || !store.online)
        }
    }
}
