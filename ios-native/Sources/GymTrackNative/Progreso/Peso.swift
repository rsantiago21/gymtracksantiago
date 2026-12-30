// Registrar el peso (con % de grasa y fecha) y ver o borrar los anteriores.
import GymTrackCore
import SwiftUI

struct PesoSheet: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var weight: Double?
    @State private var fat: Double?
    @State private var original: BodyweightLog?   // lo que ya había ese día
    @State private var typed = false              // no pisar lo escrito al cambiar la fecha
    @State private var error = ""

    var body: some View {
        SheetPage("Peso") {
            Card {
                DatePicker("Fecha", selection: $date, in: ...Date(), displayedComponents: .date).frame(minHeight: 44)
                row("Peso (\(store.units.label))", $weight)
                row("% grasa (opcional)", $fat)
                if original != nil { Text("Ese día ya tiene un peso: al guardar se cambia.").font(.footnote).foregroundStyle(pal.muted) }
                if !error.isEmpty { Text(error).font(.footnote.weight(.semibold)).foregroundStyle(pal.danger) }
                Button("Guardar", action: save).buttonStyle(.primary)
            }
            if store.db.bodyweight.count > 1 { Card { PesoGrafica() } }
            SectionTitle("Historial", note: store.db.bodyweight.isEmpty ? nil : "\(store.db.bodyweight.count) registros")
            Card { PesoLista(edit: edit) }
        }
        .onAppear { load() }
        .onChange(of: date) { _, _ in load() }
    }

    private func row(_ label: String, _ value: Binding<Double?>) -> some View {
        HStack {
            Text(label)
            Spacer()
            NumberField(placeholder: "—", value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; typed = true; error = "" }), width: 120)
        }
    }
    private func load() {
        original = store.db.bodyweight.last { $0.date == Dates.iso(date) }
        guard !typed else { return }
        weight = original.map { store.units.display($0.weight) }
        fat = original?.bodyFat
    }
    private func edit(_ l: BodyweightLog) {
        typed = false; error = ""
        if let d = Dates.day(l.date), Dates.iso(date) != l.date { date = d } else { load() }
    }
    private func save() {
        guard let w = weight, w > 0, store.units.toKg(w) < 700 else { error = "Revisá el peso."; return }
        if let f = fat, !(f > 0 && f < 70) { error = "Revisá el % de grasa."; return }
        // Sin cambios se guarda el valor exacto que ya estaba (sin redondeos).
        let same = original.map { store.units.display($0.weight) == w } ?? false
        store.saveBodyweight(weight: same ? original!.weight : store.units.toKg(w), date: Dates.iso(date), bodyFat: fat, note: original?.note ?? "")
        Haptics.success()
        Router.shared.say("Peso guardado")
        dismiss()
    }
}

// Pesos del más nuevo al más viejo. Tocar uno lo cambia; el basurero lo borra.
struct PesoLista: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    var limit = Int.max
    var edit: ((BodyweightLog) -> Void)?
    @State private var asking: BodyweightLog?
    var body: some View {
        let logs = Array(store.db.bodyweight.reversed().prefix(limit))
        if logs.isEmpty { EmptyNote("Sin registros todavía.") }
        LazyVStack(spacing: 0) {
            ForEach(logs) { l in
                HStack(spacing: 10) {
                    if let edit { Button { edit(l) } label: { text(l) }.buttonStyle(.plain).accessibilityHint("Cambiar") } else { text(l) }
                    Button { asking = l } label: { Image(systemName: "trash").frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .buttonStyle(.plain).foregroundStyle(pal.muted).accessibilityLabel("Borrar el del \(BodySummary.longDate(l.date))")
                }
                Divider().overlay(pal.line)
            }
        }
        .confirmationDialog(asking.map { "¿Borrar \(store.units.full($0.weight)) del \(BodySummary.longDate($0.date))?" } ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
                            titleVisibility: .visible, presenting: asking) { l in
            Button("Borrar", role: .destructive) { store.deleteBodyweight(l) }
            Button("Cancelar", role: .cancel) {}
        }
    }
    private func text(_ l: BodyweightLog) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(store.units.full(l.weight)).font(.body.bold().monospacedDigit())
            if let f = l.bodyFat, f > 0 { Text("\(Num.text(f)) % grasa").font(.footnote).foregroundStyle(pal.muted) }
            Spacer(minLength: 4)
            Text(BodySummary.longDate(l.date)).font(.footnote).foregroundStyle(pal.muted)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
    }
}
