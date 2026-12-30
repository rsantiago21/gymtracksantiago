// Medidas del cuerpo: la tarjeta, el formulario con todas y el historial
// (js/features/progress/measurements.js). Una sola zona se ve y se anota en su
// ficha: router.sheet = .musculo("brazo") (MusculoSheet).
import GymTrackCore
import SwiftUI

// Tarjeta en Progreso → Cuerpo: la última de cada una y cuánto cambió.
struct MedidasCard: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    var body: some View {
        let list = store.db.measurements
        let keys = GymTrackCore.Measurement.fields.filter { BodyMeasures.last($0, in: list) != nil }
        Card {
            SectionTitle("Medidas", note: list.last.map { BodySummary.shortDate($0.date) })
            if keys.isEmpty {
                EmptyNote("Tocá una zona en la silueta, o anotalas todas juntas.")
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: 12) {
                    ForEach(keys, id: \.self) { k in cell(k, list) }
                }
            }
            HStack(spacing: 10) {
                Button { ProgresoNav.shared.sheet = .medidas } label: { Label("Registrar", systemImage: "ruler") }.buttonStyle(.secondary)
                if !list.isEmpty { Button("Historial") { ProgresoNav.shared.sheet = .historialMedidas }.buttonStyle(.secondary) }
            }
        }
    }
    private func cell(_ key: String, _ list: [GymTrackCore.Measurement]) -> some View {
        let s = BodyMeasures.series(key, in: list)
        var sub: String?
        if s.count > 1, let a = s.first, let b = s.last {
            let d = BodyMetrics.fixed(b.value - a.value, 1)
            sub = "\(d > 0 ? "+" : "")\(Num.text(d)) cm desde \(BodySummary.shortDate(a.date))"
        }
        return Button {
            if let z = GeneralZone.all.first(where: { BodyMeasures.fields($0).contains(key) }) { Router.shared.sheet = .musculo(z.id) }
        } label: {
            StatCell(label: BodyMeasures.label(key), value: BodyMeasures.text(s.last?.value), sub: sub).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// Formulario con todas las medidas de un día.
struct MedidasForm: View {
    var day: String?
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var before: [String: Double] = [:]      // lo guardado ese día al abrir
    @State private var values: [String: Double] = [:]
    @State private var typed: Set<String> = []
    @State private var error = ""
    @State private var ready = false

    private static let groups: [(String, [String])] = [
        ("Torso", ["neck", "shoulders", "chest", "abdomen", "waist", "hips"]),
        ("Brazos", ["biceps_r", "biceps_l", "forearm_r", "forearm_l"]),
        ("Piernas", ["thigh_r", "thigh_l", "calf_r", "calf_l"]),
    ]
    var body: some View {
        SheetPage("Medidas") {
            Card { DatePicker("Fecha", selection: $date, in: ...Date(), displayedComponents: .date).frame(minHeight: 44) }
            if ready {
                Text("En gris, la última que anotaste. Llená solo las que mediste.").font(.footnote).foregroundStyle(pal.muted)
                ForEach(Self.groups, id: \.0) { g in group(g.0, g.1) }
            }
            if !error.isEmpty { Text(error).font(.footnote.weight(.semibold)).foregroundStyle(pal.danger) }
            Button("Guardar", action: save).buttonStyle(.primary)
        }
        .onAppear {
            guard !ready else { return }
            if let d = day.flatMap(Dates.day) { date = d }
            load(); ready = true
        }
        .onChange(of: date) { _, _ in load() }
    }
    private func group(_ title: String, _ keys: [String]) -> some View {
        Card {
            Text(title).font(.headline)
            ForEach(keys, id: \.self) { k in
                HStack {
                    Text(BodyMeasures.label(k))
                    Spacer()
                    NumberField(placeholder: BodyMeasures.last(k, in: store.db.measurements).map { Num.text($0) } ?? "—", value: value(k), width: 110)
                    Text("cm").font(.footnote).foregroundStyle(pal.muted)
                }
            }
        }
    }
    private func value(_ k: String) -> Binding<Double?> {
        Binding(get: { values[k] }, set: { values[k] = $0; typed.insert(k); error = "" })
    }
    private func load() {
        before = store.db.measurements.last { $0.date == Dates.iso(date) }?.values ?? [:]
        var v = before
        for k in typed where values[k] != nil { v[k] = values[k] }   // lo escrito no se pierde al cambiar la fecha (ni un vacío borra lo de ese día)
        values = v
    }
    private func save() {
        if let bad = values.first(where: { !($0.value > 0 && $0.value < 400) }) { error = "Revisá \(BodyMeasures.label(bad.key).lowercased())."; return }
        guard values != before else { if values.isEmpty { error = "Anotá al menos una medida." } else { dismiss() }; return }
        store.saveMeasures(date: Dates.iso(date), before: before, after: values)
        Haptics.success()
        Router.shared.say("Medidas guardadas")
        dismiss()
    }
}

extension Store {
    // Guarda solo lo que cambió, encima de lo que haya ahora en ese día.
    func saveMeasures(date: String, before: [String: Double], after: [String: Double]) {
        let row = db.measurements.last { $0.date == date }
        let values = BodyMeasures.merge(row?.values ?? [:], from: before, to: after)
        if values.isEmpty, row == nil { return }
        if values.isEmpty, let row, row.notes.isEmpty { deleteMeasurement(row) } else { saveMeasurement(date: date, values: values, notes: row?.notes ?? "") }
    }
}

struct MedidasHistorialSheet: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    @State private var editing: Day?
    @State private var asking: GymTrackCore.Measurement?
    private struct Day: Identifiable { let id: String }

    var body: some View {
        SheetPage("Historial de medidas") {
            if store.db.measurements.isEmpty { EmptyNote("Sin medidas todavía.") }
            LazyVStack(spacing: 12) { ForEach(Array(store.db.measurements.reversed())) { card($0) } }
        }
        .sheet(item: $editing) { MedidasForm(day: $0.id) }
        .confirmationDialog(asking.map { "¿Borrar las medidas del \(BodySummary.longDate($0.date))?" } ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
                            titleVisibility: .visible, presenting: asking) { m in
            Button("Borrar", role: .destructive) { store.deleteMeasurement(m) }
            Button("Cancelar", role: .cancel) {}
        }
    }
    private func card(_ m: GymTrackCore.Measurement) -> some View {
        Card {
            HStack {
                Text(BodySummary.longDate(m.date)).font(.headline)
                Spacer()
                icon("pencil", "Cambiar") { editing = Day(id: m.date) }
                icon("trash", "Borrar") { asking = m }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 6) {
                ForEach(GymTrackCore.Measurement.fields.filter { m.values[$0] != nil }, id: \.self) { k in
                    HStack {
                        Text(BodyMeasures.label(k)).foregroundStyle(pal.muted)
                        Spacer(minLength: 4)
                        Text(Num.text(m.values[k] ?? 0)).bold().monospacedDigit()
                    }
                    .font(.footnote)
                }
            }
        }
    }
    private func icon(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(pal.muted).accessibilityLabel(label)
    }
}
