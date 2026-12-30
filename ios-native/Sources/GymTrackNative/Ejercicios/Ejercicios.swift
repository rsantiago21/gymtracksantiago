// El catálogo: buscar, filtrar, ver la ficha, crear, cambiar y archivar.
import GymTrackCore
import SwiftUI

struct EjerciciosSheet: View {
    @ObservedObject private var store = Store.shared
    @State private var query = ""
    @State private var group = ""
    @State private var info: Exercise?
    @State private var creating = false
    private static let archivedKey = "#archivados"

    var body: some View {
        let rows = RutinasData.shared.rows
        let shown = filter(rows)
        SheetPage("Ejercicios") {
            Button { creating = true } label: { Label("Nuevo ejercicio", systemImage: "plus") }.buttonStyle(.secondary)
            RutSearch(placeholder: "Buscar ejercicio", text: $query)
            RutChips(options: chips(rows), selection: $group)
            if shown.isEmpty { EmptyNote(emptyText) }
            LazyVStack(spacing: 8) {
                ForEach(shown) { r in
                    Button { Keyboard.close(); info = r.exercise } label: { CatalogTile(row: r) }.buttonStyle(.plain)
                }
            }
            .sheet(item: $info) { ExerciseInfoSheet(exercise: $0, manage: true) }
            .sheet(isPresented: $creating) { ExerciseEditor(exercise: nil) }
        }
        .task { await openDemo() }
    }

    private func filter(_ rows: [RutinasData.Row]) -> [RutinasData.Row] {
        let words = RutinasData.words(query), archived = group == Self.archivedKey
        return rows.filter { $0.archived == archived && (group.isEmpty || archived || $0.group == group) && $0.matches(words) }
    }
    private func chips(_ rows: [RutinasData.Row]) -> [(key: String, label: String)] {
        let active = rows.filter { !$0.archived }
        let counts = Dictionary(grouping: active, by: \.group).mapValues(\.count)
        let known = ExerciseDraft.groups.filter { counts[$0] != nil }
        let others = counts.keys.filter { !ExerciseDraft.groups.contains($0) }.sorted()
        var out: [(key: String, label: String)] = [("", "Todos (\(active.count))")]
        for g in known + others { out.append((g, "\(g) (\(counts[g] ?? 0))")) }
        let hidden = rows.count - active.count
        if hidden > 0 || group == Self.archivedKey { out.append((Self.archivedKey, "Archivados (\(hidden))")) }
        return out
    }
    private var emptyText: String {
        if query.isEmpty { return group == Self.archivedKey ? "No hay ejercicios archivados." : store.loading ? "Cargando ejercicios…" : "No hay ejercicios." }
        return "Sin resultados para «\(query)»" + (group.isEmpty || group == Self.archivedKey ? "" : " en \(group)")
    }

    private func openDemo() async {
        guard Demo.on, ["ejercicios-editor", "ejercicios-ficha", "ejercicios-musculos"].contains(Demo.screen) else { return }
        try? await Task.sleep(nanoseconds: 900_000_000)
        info = store.db.exercises.first
    }
}

private struct CatalogTile: View {
    @Environment(\.pal) private var pal
    let row: RutinasData.Row
    var body: some View {
        HStack(spacing: 12) {
            ExerciseImage(guide: row.guide, animated: false).frame(width: 62, height: 48).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text(row.name).font(.subheadline.bold()).multilineTextAlignment(.leading)
                if !row.technical.isEmpty { Text(row.technical).font(.caption).foregroundStyle(pal.muted).lineLimit(1) }
                HStack(spacing: 5) {
                    if !row.exercise.muscleGroup.isEmpty { RutTag(row.exercise.muscleGroup, color: pal.accent) }
                    RutTag(ExerciseDraft.typeLabel(row.exercise.type), color: pal.blue)
                    if row.exercise.isMine { RutTag("Propio", color: pal.orange) }
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(pal.muted)
        }
        .padding(10)
        .background(pal.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(pal.line, lineWidth: 1))
        .contentShape(Rectangle())
    }
}
