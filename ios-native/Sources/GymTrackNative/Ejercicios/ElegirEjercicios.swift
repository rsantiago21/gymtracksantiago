// Elegir uno o varios ejercicios: buscador, filtro por músculo y un botón
// grande que los agrega todos juntos, en el orden en que se tocaron.
//   .sheet(isPresented: $x) { ExercisePickerSheet(already: ids) { nuevos in ... } }
import GymTrackCore
import SwiftUI

struct ExercisePickerSheet: View {
    let already: [Int]
    let onDone: ([Exercise]) -> Void
    init(already: [Int], onDone: @escaping ([Exercise]) -> Void) { self.already = already; self.onDone = onDone }
    var body: some View {
        PickerBody(already: already, onDone: onDone)
            .themed()
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(26)
    }
}

private struct PickerBody: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    let already: [Int]
    let onDone: ([Exercise]) -> Void
    @State private var query = ""
    @State private var picked: [Int] = []                            // en orden de toque
    @State private var zone: (label: String, ids: Set<Int>)?
    @State private var choosingZone = false
    @State private var info: Exercise?
    @State private var finished = false                              // dos toques en «Agregar» no los agregan dos veces

    var body: some View {
        let shown = rows
        VStack(spacing: 0) {
            RutEditorBar(title: "Agregar ejercicios", action: picked.isEmpty ? "Listo" : "Listo (\(picked.count))", cancel: { dismiss() }, done: finish)
            VStack(alignment: .leading, spacing: 10) {
                RutSearch(placeholder: "Buscar ejercicio", text: $query)
                filters
                Text("Mantené presionado un ejercicio para ver qué trabaja y cómo se hace.").font(.caption).foregroundStyle(pal.muted)
            }
            .padding(.horizontal, 18).padding(.bottom, 8)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if shown.isEmpty { EmptyNote(emptyText) }
                    ForEach(shown) { r in row(r) }
                }
                .padding(.horizontal, 18).padding(.bottom, 12)
            }
            .closesKeyboard()
            Button(picked.isEmpty ? "Elegí ejercicios" : "Agregar \(picked.count) \(picked.count == 1 ? "ejercicio" : "ejercicios")", action: finish)
                .buttonStyle(.primary).disabled(picked.isEmpty)
                .padding(.horizontal, 18).padding(.vertical, 10)
        }
        .background(pal.bg.ignoresSafeArea())
        .interactiveDismissDisabled(!picked.isEmpty)
        .sheet(isPresented: $choosingZone) {
            ZonePickerSheet { z in zone = (Zones.label(z), store.db.exerciseIds(working: z)) }
        }
        .sheet(item: $info) { ExerciseInfoSheet(exercise: $0) }
    }

    // Los que ya están: por número o por nombre (la copia propia y la del catálogo son el mismo).
    private var have: Set<String> { Set(already.compactMap { store.index.byId[$0]?.name.lowercased() }) }
    private var rows: [RutinasData.Row] {
        let words = RutinasData.words(query)
        return RutinasData.shared.rows.filter { !$0.archived && (zone?.ids.contains($0.id) ?? true) && $0.matches(words) }
    }
    private var emptyText: String {
        "No encontré ejercicios" + (query.isEmpty ? "" : " con «\(query)»") + (zone.map { " para \($0.label)" } ?? "") + "."
    }
    private var filters: some View {
        HStack(spacing: 8) {
            Button { Keyboard.close(); choosingZone = true } label: { Label(zone == nil ? "Buscar por músculo" : "Otro músculo", systemImage: "figure.stand") }
                .buttonStyle(SecondaryButton(wide: false))
            if let zone {
                Button { self.zone = nil } label: {
                    HStack(spacing: 6) { Text(zone.label).lineLimit(1); Image(systemName: "xmark").font(.caption.bold()) }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(pal.onAccent)
                        .padding(.horizontal, 14).frame(minHeight: 44).background(pal.accent, in: Capsule()).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Quitar el filtro de \(zone.label)")
            }
            Spacer(minLength: 0)
        }
    }
    private func row(_ r: RutinasData.Row) -> some View {
        let here = have.contains(r.exercise.name.lowercased()), on = here || picked.contains(r.id)
        return HStack(spacing: 12) {
            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? pal.accent : pal.muted)
            ExerciseImage(guide: r.guide, animated: false).frame(width: 50, height: 38).clipShape(RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 2) {
                Text(r.name).font(.subheadline.weight(.semibold))
                if here { Text("Ya está en la rutina").font(.caption).foregroundStyle(pal.muted) }
                else if !r.technical.isEmpty { Text(r.technical).font(.caption).foregroundStyle(pal.muted).lineLimit(1) }
            }
            Spacer(minLength: 4)
            if !r.exercise.muscleGroup.isEmpty { Text(r.exercise.muscleGroup).font(.caption).foregroundStyle(pal.muted) }
        }
        .padding(.vertical, 9).frame(minHeight: 56)
        .overlay(alignment: .bottom) { pal.line.frame(height: 1) }
        .opacity(here ? 0.5 : 1)
        .contentShape(Rectangle())
        .onTapGesture { if !here { toggle(r.id) } }
        .onLongPressGesture(minimumDuration: 0.4) { Haptics.thump(); Keyboard.close(); info = r.exercise }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
    private func toggle(_ id: Int) {
        if let i = picked.firstIndex(of: id) { picked.remove(at: i) } else { picked.append(id) }
        Haptics.tap()
    }
    private func finish() {
        guard !finished else { return }
        finished = true
        let list = picked.compactMap { store.index.byId[$0] }
        dismiss()
        if !list.isEmpty { onDone(list) }
    }
}

// Tocar un músculo en el cuerpo para filtrar.
struct ZonePickerSheet: View {
    let onPick: (String) -> Void
    var body: some View { SheetPage("¿Qué músculo?") { ZonePickerContent(onPick: onPick) } }
}
private struct ZonePickerContent: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    let onPick: (String) -> Void
    @State private var back = false
    var body: some View {
        Segments(options: [(false, "Frente"), (true, "Espalda")], selection: $back)
        BodyView(back: back, animate: false, onTap: { z in onPick(z); dismiss() })
            .frame(maxWidth: .infinity).frame(height: 480)
        Text("Tocá un músculo para ver sus ejercicios.").font(.footnote).foregroundStyle(pal.muted).frame(maxWidth: .infinity)
    }
}
