// Ventanas durante el entreno: agregar ejercicios, por músculo, ordenar,
// tiempo de descanso, terminar y el resumen del final.
import GymTrackCore
import SwiftUI

// Cambiar un ejercicio por otro (single). Para agregar se usa ExercisePickerSheet.
struct AddExerciseSheet: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    var single = false
    var like: Exercise?                                             // el que se cambia: sus parecidos van primero
    let onDone: ([Exercise]) -> Void
    @State private var query = ""
    @State private var picked: [Exercise] = []
    @State private var info: Exercise?

    var body: some View {
        let words = ExerciseGuide.norm(query).split(separator: " ").map(String.init)
        let list = store.db.exercises.filter { e in !store.index.isArchived(e.id) && words.allSatisfy { store.settings.searchText(e).contains($0) } }
            .sorted { store.name($0).localizedCompare(store.name($1)) == .orderedAscending }
        VStack(spacing: 0) {
            SheetPage(single ? "Cambiar ejercicio" : "Agregar ejercicios") {
                TextField("Buscar ejercicio", text: $query).autocorrectionDisabled().box()
                if query.isEmpty, let like {
                    let same = WorkoutSession.shared.similar(like)
                    if !same.isEmpty {
                        Text("Mismos músculos").font(.headline)
                        LazyVStack(spacing: 0) { ForEach(same) { row($0.exercise, percent: $0.percent) } }
                        Text("Todos").font(.headline).padding(.top, 10)
                    }
                }
                LazyVStack(spacing: 0) { ForEach(list) { row($0) } }
                if list.isEmpty { EmptyNote("Sin resultados") }
            }
            if !single {
                Button(picked.isEmpty ? "Elegí ejercicios" : "Agregar \(picked.count) \(picked.count == 1 ? "ejercicio" : "ejercicios")") { onDone(picked); dismiss() }
                    .buttonStyle(.primary).disabled(picked.isEmpty).padding(.horizontal, 18).padding(.vertical, 12)
            }
        }
        .background(pal.bg.ignoresSafeArea())
        .themed()
        .sheet(item: $info) { ExerciseInfoSheet(exercise: $0) }
    }
    private func row(_ e: Exercise, percent: Int? = nil) -> some View {
        let n = picked.firstIndex(of: e)
        return ExerciseRow(exercise: e, mark: single ? nil : n.map { "\($0 + 1)" }, percent: percent, info: { info = e }) {
            Haptics.tap()
            if single { onDone([e]); dismiss() } else if let n { picked.remove(at: n) } else { picked.append(e) }
        }
    }
}

// Fila de ejercicio: dibujo, nombre, grupo y botón de información.
struct ExerciseRow: View {
    @Environment(\.pal) private var pal
    let exercise: Exercise
    var mark: String?
    var percent: Int?                                               // cuánto se parece al que se cambia
    let info: () -> Void
    let tap: () -> Void
    var body: some View {
        let store = Store.shared, tech = store.settings.technicalName(exercise)
        HStack(spacing: 12) {
            Button(action: tap) {
                HStack(spacing: 12) {
                    ExerciseImage(guide: store.settings.guide(for: exercise), animated: false).frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.name(exercise)).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                        Text(tech.isEmpty ? exercise.muscleGroup : tech).font(.caption).foregroundStyle(pal.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let percent { Text("\(percent) %").font(.footnote.bold().monospacedDigit()).foregroundStyle(pal.accent).accessibilityLabel("\(percent) por ciento igual") }
                    if let mark { Text(mark).font(.footnote.bold()).foregroundStyle(pal.onAccent).frame(width: 26, height: 26).background(pal.accent, in: Circle()) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(mark != nil ? .isSelected : [])
            Button(action: info) { Image(systemName: "info.circle").foregroundStyle(pal.muted).frame(width: 40, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Cómo se hace")
        }
        .frame(minHeight: 58)
        .overlay(alignment: .bottom) { Rectangle().fill(pal.line).frame(height: 1) }
    }
}

// Ejercicios de un músculo, para agregar uno. Sin zona, primero se elige en la silueta.
struct ZoneExercisesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var zone: String?
    @State private var back = false
    @State private var info: Exercise?
    @State private var added = false                                 // un segundo toque mientras se cierra no lo agrega dos veces
    init(zone: String?) { _zone = State(initialValue: zone) }

    private static let sibling = ["biceps_long": "biceps_short", "biceps_short": "biceps_long", "triceps_long": "triceps_lateral", "triceps_lateral": "triceps_long",
                                  "forearm_flexors": "forearm_extensors", "forearm_extensors": "forearm_flexors"]
    // Del que más lo trabaja al que menos.
    private func exercises(_ zone: String) -> [Exercise] {
        let store = Store.shared, heat = BodyData.shared.heat
        func part(_ e: Exercise, _ z: String) -> Double { (heat.shares(e) ?? [:]).filter { $0.key == z || (z == "chest" && $0.key.hasPrefix("chest")) }.values.reduce(0, +) }
        let other = Self.sibling[zone]
        var found: [(ex: Exercise, main: Double, near: Double)] = []
        for e in store.db.exercises where !store.index.isArchived(e.id) {
            let main = part(e, zone), near = other.map { z in part(e, z) } ?? 0
            if main > 0.02 || near > 0.02 { found.append((e, main, near)) }
        }
        return found.sorted { ($0.main, $0.near) > ($1.main, $1.near) }.map(\.ex)
    }

    private func pick(_ e: Exercise) {
        guard !added else { return }
        added = true
        WorkoutSession.shared.add(exercise: e)
        dismiss()
    }

    var body: some View {
        SheetPage(zone.map(Zones.label) ?? "Elegí un músculo") {
            if let zone {
                let list = exercises(zone)
                if !Zones.detail(zone).isEmpty { Text(Zones.detail(zone)).font(.footnote).foregroundStyle(.secondary) }
                LazyVStack(spacing: 0) {
                    ForEach(list) { e in ExerciseRow(exercise: e, info: { info = e }) { pick(e) } }
                }
                if list.isEmpty { EmptyNote("No hay ejercicios para esta zona todavía.") }
                Button("Elegir otro músculo") { withAnimation { self.zone = nil } }.buttonStyle(.secondary)
            } else {
                Segments(options: [(false, "Frente"), (true, "Espalda")], selection: $back)
                BodyView(back: back, onTap: { z in withAnimation { zone = z } }).frame(height: 440).frame(maxWidth: .infinity)
            }
        }
        .sheet(item: $info) { ExerciseInfoSheet(exercise: $0) }
    }
}

struct OrderSheet: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var session = WorkoutSession.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Ordenar ejercicios").font(.title2.bold()).padding(.horizontal, 18).padding(.top, 26)
            Text("Arrastralos desde las rayitas para cambiar el orden.").font(.footnote).foregroundStyle(pal.muted).padding(.horizontal, 18).padding(.top, 4)
            List {
                ForEach(session.draft?.blocks ?? []) { b in
                    HStack {
                        Text(Store.shared.name(b.exercise)).font(.body.weight(.semibold))
                        Spacer()
                        Text("\(b.doneCount)/\(b.sets.count) series").font(.footnote).foregroundStyle(pal.muted)
                    }
                    .listRowBackground(pal.panel)
                }
                .onMove { from, to in session.change { $0.reorder(from: from, to: to) } }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            Button("Listo") { dismiss() }.buttonStyle(.primary).padding(18)
        }
        .background(pal.bg.ignoresSafeArea())
        .themed()
        .presentationDragIndicator(.visible).presentationCornerRadius(26)
    }
}

extension WorkoutDraft {
    mutating func reorder(from: IndexSet, to: Int) {
        if currentId == nil, let c = current { currentId = blocks[c.block].sets[c.set].id }     // la serie actual no cambia
        blocks.move(fromOffsets: from, toOffset: to)
    }
}

// Tiempo de descanso.
struct RestSheet: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    @ObservedObject private var rest = RestTimer.shared
    @State private var remember = true
    @State private var general = false
    private let presets = [30, 45, 60, 90, 120, 150, 180, 240]

    var body: some View {
        let ex = rest.state?.exerciseId.flatMap { store.index.byId[$0] }
        SheetPage("Tiempo de descanso", detents: [.medium, .large]) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(presets, id: \.self) { s in
                    let on = Int(rest.state?.total ?? 0) == s
                    Button { pick(s, ex) } label: {
                        Text(SetText.clock(Double(s))).font(.headline.monospacedDigit()).foregroundStyle(on ? pal.onAccent : pal.text)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(on ? pal.accent : pal.panel2, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            if let ex { Toggle("Usar siempre para \(store.name(ex))", isOn: $remember) }
            Toggle("Usar como descanso por defecto (\(SetText.clock(Double(store.settings.restSeconds(nil)))) ahora)", isOn: $general)
        }
    }
    private func pick(_ s: Int, _ ex: Exercise?) {
        rest.setTotal(s)
        if remember && ex != nil || general {
            store.setSettings { j in
                if remember, let ex { j["restByExercise"][String(ex.id)] = JSON(s) }
                if general { j["restDefault"] = JSON(s) }
            }
        }
        Haptics.tap(); dismiss()
    }
}

// Terminar: qué se guarda, y recién ahí el botón.
struct FinishSheet: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var session = WorkoutSession.shared
    var body: some View {
        SheetPage("Terminar entreno", detents: [.medium, .large]) {
            if let d = session.draft {
                let s = d.summary, left = d.totalSets - d.doneSets, u = Store.shared.units
                TextField("Nombre del entreno", text: Binding(get: { session.draft?.name ?? "" }, set: { n in session.change { $0.name = n } })).box()
                Card {
                    HStack {
                        StatCell(label: "Tiempo", value: SetText.clock(d.elapsed()))
                        StatCell(label: "Series", value: "\(s.sets)")
                        if s.volume > 0 { StatCell(label: "Volumen", value: Num.grouped(u.display(s.volume)), sub: u.label) }
                        if s.cardioMinutes > 0 { StatCell(label: "Cardio", value: "\(s.cardioMinutes)", sub: "min") }
                    }
                }
                if left > 0 {
                    Label("\(left) \(left == 1 ? "serie sin marcar no se guarda" : "series sin marcar no se guardan").", systemImage: "exclamationmark.circle")
                        .font(.footnote).foregroundStyle(pal.orange)
                }
                Button { session.finish() } label: { Label("Guardar entreno", systemImage: "checkmark") }.buttonStyle(.primary)
                Button("Seguir entrenando") { dismiss() }.buttonStyle(.secondary)
            }
        }
    }
}

// Al guardar: los músculos trabajados encendiéndose y un resumen corto.
struct RecapSheet: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    let recap: WorkoutRecap
    var body: some View {
        let totals = BodyData.shared.heat.sets(blocks: recap.blocks)
        let n = recap.blocks.count, sets = recap.blocks.reduce(0) { $0 + $1.workSets.count }
        SheetPage("Entreno terminado") {
            VStack(alignment: .leading, spacing: 3) {
                Text(recap.name).font(.headline)
                Text("\(n) \(n == 1 ? "ejercicio" : "ejercicios") · \(sets) \(sets == 1 ? "serie" : "series")" + (recap.minutes > 0 ? " · \(recap.minutes) min" : ""))
                    .font(.subheadline).foregroundStyle(pal.muted)
            }
            if recap.offline {
                Label("Sin señal: tu entreno quedó guardado en el teléfono y se sube solo cuando vuelva la conexión.", systemImage: "wifi.slash")
                    .font(.footnote).foregroundStyle(pal.orange)
            }
            if !recap.records.isEmpty {
                Card {
                    ForEach(recap.records) { r in
                        HStack(spacing: 10) {
                            Image(systemName: "trophy.fill").foregroundStyle(pal.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.name).font(.subheadline.weight(.semibold))
                                Text(r.title.trimmingCharacters(in: CharacterSet(charactersIn: "¡!"))).font(.caption).foregroundStyle(pal.muted)
                            }
                            Spacer(minLength: 4)
                            Text(r.detail).font(.subheadline.bold().monospacedDigit())
                        }
                    }
                }
            }
            if !totals.isEmpty {
                BodyPair(paint: .heat(Heat.normalize(totals))).frame(height: 300).frame(maxWidth: .infinity)
                MuscleList(totals: totals)
            }
            Button("Listo") { dismiss() }.buttonStyle(.primary)
        }
    }
}

// Los músculos más trabajados, con sus series.
struct MuscleList: View {
    @Environment(\.pal) private var pal
    let totals: [String: Double]
    var body: some View {
        VStack(spacing: 8) {
            ForEach(Heat.top(totals)) { m in
                HStack(spacing: 10) {
                    Circle().fill(pal.heatColor(m.heat)).frame(width: 11, height: 11)
                    Text(m.label).font(.subheadline)
                    if !m.detail.isEmpty { Text(m.detail).font(.caption).foregroundStyle(pal.muted).lineLimit(1) }
                    Spacer(minLength: 4)
                    Text(Heat.setsText(m.sets)).font(.subheadline.bold().monospacedDigit())
                }
            }
        }
    }
}
