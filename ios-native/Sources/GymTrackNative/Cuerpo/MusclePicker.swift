// Elegir un ejercicio tocando un músculo del cuerpo, o solo elegir el músculo
// para filtrar una lista (muscle-sheet.js).
//   .sheet(...) { MusclePickerSheet { ejercicio in ... } }
//   .sheet(...) { MusclePickerSheet(zone: "chest") { ejercicio in ... } }   // directo a la lista
//   .sheet(...) { MuscleZonePickerSheet { zona in ... } }                   // y BodyData.shared.exercises(zone:).all
import GymTrackCore
import SwiftUI

struct MusclePickerSheet: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    let onPick: (Exercise) -> Void
    private let fixed: Bool
    @State private var zone: String?

    init(onPick: @escaping (Exercise) -> Void) { self.init(zone: nil, onPick: onPick) }
    init(zone: String?, onPick: @escaping (Exercise) -> Void) {
        self.onPick = onPick; fixed = zone != nil
        _zone = State(initialValue: zone)
    }

    var body: some View {
        SheetPage(zone.map { Zones.cardLabel($0) } ?? "Elegí un músculo") {
            if !fixed {
                // Al elegir, la silueta se achica y queda para cambiar de músculo.
                BodyFlip(height: zone == nil ? 470 : 210, selected: Set(zone.map(Zones.cardZones) ?? [])) { z in
                    withAnimation(.easeOut(duration: 0.25)) { zone = z }
                }
            }
            if let zone { list(zone) } else {
                Text("Tocá un músculo para ver sus ejercicios.").font(.subheadline).foregroundStyle(pal.muted).frame(maxWidth: .infinity)
            }
        }
    }
    @ViewBuilder private func list(_ zone: String) -> some View {
        let e = BodyData.shared.exercises(zone: zone)
        if e.all.isEmpty { EmptyNote("No hay ejercicios para esta zona todavía.") }
        LazyVStack(spacing: 0) { ForEach(e.direct) { row($0) } }
        if !e.also.isEmpty {
            Text("También trabajan esta zona").font(.headline)
            LazyVStack(spacing: 0) { ForEach(e.also) { row($0) } }
        }
    }
    private func row(_ ex: Exercise) -> some View {
        Button { Haptics.tap(); dismiss(); onPick(ex) } label: {
            HStack(spacing: 12) {
                ExerciseImage(guide: store.settings.guide(for: ex), animated: false)
                    .frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.name(ex)).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                    if !ex.muscleGroup.isEmpty { Text(ex.muscleGroup).font(.footnote).foregroundStyle(pal.muted) }
                }
                Spacer(minLength: 8)
                Image(systemName: "plus").font(.headline).foregroundStyle(pal.accent)
            }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(pal.line).frame(height: 1) }
    }
}

struct MuscleZonePickerSheet: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    let onZone: (String) -> Void
    var body: some View {
        SheetPage("Elegí un músculo") {
            BodyFlip(height: 500) { z in dismiss(); onZone(z) }
            Text("Tocá un músculo para ver solo sus ejercicios.").font(.subheadline).foregroundStyle(pal.muted).frame(maxWidth: .infinity)
        }
    }
}

// Silueta con los botones Frente / Espalda, aparte de la fija de la pantalla principal.
struct BodyFlip: View {
    var height: CGFloat = 460
    var paint: BodyPaint = .none
    var selected: Set<String> = []
    let onTap: (String) -> Void
    @State private var back = StageState.shared.back
    var body: some View {
        VStack(spacing: 10) {
            BodyView(back: back, paint: paint, selected: selected, onTap: onTap)
                .frame(height: height).frame(maxWidth: .infinity)
            Segments(options: [(false, "Frente"), (true, "Espalda")], selection: $back).frame(maxWidth: 240).frame(maxWidth: .infinity)
        }
    }
}
