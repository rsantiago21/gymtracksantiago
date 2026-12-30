// Piezas chicas que comparten Rutinas, Ejercicios e Historial.
import GymTrackCore
import SwiftUI

// Etiqueta: "Lun · Jue", "Pecho", "por subir".
struct RutTag: View {
    @Environment(\.pal) private var pal
    let text: String
    var color: Color?
    init(_ text: String, color: Color? = nil) { self.text = text; self.color = color }
    var body: some View {
        Text(text).font(.caption2.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .foregroundStyle(color ?? pal.muted)
            .background((color ?? pal.muted).opacity(0.14), in: Capsule())
    }
}

// Buscador con la X para borrar.
struct RutSearch: View {
    @Environment(\.pal) private var pal
    let placeholder: String
    @Binding var text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(pal.muted)
            TextField(placeholder, text: $text)
                .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(pal.muted).frame(width: 32, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Borrar búsqueda")
            }
        }
        .padding(.leading, 12).padding(.trailing, 6).frame(minHeight: 48)
        .background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.line, lineWidth: 1))
    }
}

// Filtros en una fila que se desliza.
struct RutChips: View {
    @Environment(\.pal) private var pal
    let options: [(key: String, label: String)]
    @Binding var selection: String
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.key) { o in chip(o.key, o.label) }
            }
            .padding(.horizontal, 18)
        }
        .padding(.horizontal, -18)
    }
    private func chip(_ key: String, _ label: String) -> some View {
        let on = key == selection
        return Button { selection = key; Haptics.tap() } label: {
            Text(label).font(.footnote.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 40)
                .foregroundStyle(on ? pal.onAccent : pal.text)
                .background(on ? pal.accent : pal.panel2, in: Capsule())
                .overlay(Capsule().stroke(on ? Color.clear : pal.line, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

// Encabezado de un editor: Cancelar, título y la acción.
struct RutEditorBar: View {
    @Environment(\.pal) private var pal
    let title: String, action: String
    var busy = false
    var enabled = true
    let cancel: () -> Void
    let done: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Button("Cancelar", action: cancel).foregroundStyle(pal.muted).frame(minWidth: 84, minHeight: 44, alignment: .leading)
            Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
            Group {
                if busy { ProgressView() } else {
                    Button(action, action: done).fontWeight(.bold).foregroundStyle(enabled ? pal.accent : pal.muted).disabled(!enabled)
                }
            }
            .frame(minWidth: 84, minHeight: 44, alignment: .trailing)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 6)
    }
}

enum RutError {
    // Un error en una línea clara.
    static func text(_ e: Error) -> String {
        if e is URLError { return "No hay señal. Lo que escribiste sigue acá: probá otra vez cuando tengas internet." }
        return e.localizedDescription
    }
}

extension View {
    // Aviso con un solo botón. Se cierra poniendo nil.
    func notice(_ text: Binding<String?>) -> some View {
        alert(text.wrappedValue ?? "", isPresented: Binding(get: { text.wrappedValue != nil }, set: { if !$0 { text.wrappedValue = nil } })) {
            Button("Entendido", role: .cancel) {}
        }
    }
}

// Cuentas del catálogo y de las rutinas, una sola vez por cambio de datos.
@MainActor
final class RutinasData {
    static let shared = RutinasData()

    struct Row: Identifiable {
        let exercise: Exercise
        let name: String, technical: String, group: String, search: String
        let guide: ExerciseGuide?
        let archived: Bool
        let muscles: Int
        var id: Int { exercise.id }
        func matches(_ words: [String]) -> Bool { words.allSatisfy(search.contains) }
    }
    struct Info {
        let exercises: [(exercise: Exercise, name: String, goal: String)]
        let heat: [String: Double]                  // zona → 0...1
        let muscles: [String]
    }
    private var key = ""
    private var _rows: [Row]?
    private var _totals: [String: Double]?
    private var infos: [Int: Info] = [:]

    private func check() {
        let k = "\(Store.shared.version) \(Dates.iso())"     // el día cuenta: cambia el ciclo del plan
        if k != key { key = k; _rows = nil; _totals = nil; infos = [:] }
    }

    // Todo el catálogo, por nombre.
    var rows: [Row] {
        check()
        if let r = _rows { return r }
        let store = Store.shared, s = store.settings
        let count = Dictionary(grouping: store.db.anatomy, by: \.exerciseId).mapValues(\.count)
        let list = store.db.exercises.map { e in
            Row(exercise: e, name: s.displayName(e), technical: s.technicalName(e), group: e.muscleGroup.isEmpty ? "Otro" : e.muscleGroup, search: s.searchText(e),
                guide: s.guide(for: e), archived: store.index.isArchived(e.id), muscles: count[e.id] ?? 0)
        }
        let sorted = list.sorted { $0.name.compare($1.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedAscending }
        _rows = sorted
        return sorted
    }
    static func words(_ query: String) -> [String] { ExerciseGuide.norm(query).split(separator: " ").map(String.init) }

    // Series por zona de todas las rutinas juntas.
    var totals: [String: Double] {
        check()
        if let t = _totals { return t }
        let t = sets(Store.shared.db.routines)
        _totals = t
        return t
    }
    private func sets(_ list: [Routine]) -> [String: Double] {
        let store = Store.shared
        return BodyData.shared.heat.sets(blocks: store.db.plannedBlocks(list, settings: store.settings, index: store.index))
    }
    func info(_ r: Routine) -> Info {
        check()
        if let i = infos[r.id] { return i }
        let store = Store.shared, t = sets([r])
        let ex = store.index.exercises(of: r).map { e in
            (exercise: e, name: store.name(e), goal: RoutineSets.label(for: e, in: r, settings: store.settings, exercises: store.db.exercises))
        }
        // El pecho viene partido en alto, medio y bajo: en la tarjeta va junto.
        var whole: [String: Double] = [:]
        for (z, v) in t { whole[z.hasPrefix("chest") ? "chest" : z, default: 0] += v }
        let i = Info(exercises: ex, heat: Heat.normalize(t), muscles: Heat.top(whole, limit: 3).map(\.label))
        infos[r.id] = i
        return i
    }
}
