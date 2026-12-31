// La pregunta al terminar un ciclo: subir la referencia, empezar el que sigue o
// repetir. Sale en la tarjeta de la rutina y antes de empezarla. Nada cambia sin tocar.
import GymTrackCore
import SwiftUI

struct FinDeCiclo: View {
    @Environment(\.pal) private var pal
    let routine: Routine
    let question: CycleQuestion
    @State private var raise = true
    @State private var maxes: [String: Double] = [:]        // en la unidad que se ve
    @State private var busy = false
    @State private var problem: String?

    // nil si esa rutina no tiene nada que preguntar.
    static func question(_ r: Routine) -> CycleQuestion? {
        let s = Store.shared
        return CycleQuestion.pending(for: r, settings: s.settings, index: s.index)
    }

    private var units: Units { Store.shared.units }
    private var cycle: String { question.cycleName.isEmpty ? "el ciclo" : "«\(question.cycleName)»" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if question.kind == .newMax { newMax } else { end }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(pal.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(pal.accent.opacity(0.5), lineWidth: 1))
        .disabled(busy)
        .notice($problem)
    }
    private func small(_ t: String) -> some View { Text(t).font(.footnote).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true) }
    private func name(_ i: CycleQuestion.Item) -> String { Store.shared.index.find(i.name).map { Store.shared.name($0) } ?? i.name }

    @ViewBuilder private var newMax: some View {
        Text("\(cycle): poné tu máximo de ahora").font(.headline).fixedSize(horizontal: false, vertical: true)
        small("Los pesos de estas semanas salen de ahí. Se aconseja poner un 10 % menos de lo que levantás.")
        ForEach(question.items, id: \.key) { i in
            HStack(spacing: 8) {
                Text("\(name(i)) (\(units.label))").font(.subheadline)
                Spacer(minLength: 8)
                NumberField(placeholder: units.label, value: Binding(get: { maxes[i.key] ?? i.from.map(units.fineValue) }, set: { maxes[i.key] = $0 }), width: 92)
                    .accessibilityLabel("Máximo de \(name(i))")
            }
        }
        Button("Guardar") { answer(nil) }.buttonStyle(.primary)
    }

    @ViewBuilder private var end: some View {
        Text("Terminaste \(cycle)").font(.headline).fixedSize(horizontal: false, vertical: true)
        ForEach(question.next) { c in
            VStack(alignment: .leading, spacing: 3) {
                Text("Sigue «\(c.name)»").font(.subheadline.weight(.semibold))
                small("\(c.level), \(c.phases.count) semanas. \(c.fullText)\(moves(c))")
            }
        }
        if !question.items.isEmpty {
            Toggle(isOn: $raise) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Subir la referencia").font(.subheadline)
                    ForEach(question.items, id: \.key) { i in small("\(name(i)): \(units.text(i.from ?? 0)) → \(units.full(i.to ?? 0))") }
                }
            }
        }
        ForEach(question.next) { c in Button("Empezar \(c.name)") { answer(c) }.buttonStyle(.primary) }
        if question.next.isEmpty { Button("Listo") { answer(nil) }.buttonStyle(.primary) }
        else { Button(question.done ? "Ahora no" : "Repetir este") { answer(nil) }.buttonStyle(.secondary) }
    }
    private func moves(_ c: ReadyCycle) -> String {
        CycleQuestion.days(for: c, routine).map { " La rutina pasa a \(CycleQuestion.daysText($0))." } ?? ""
    }

    private func answer(_ next: ReadyCycle?) {
        guard !busy else { return }
        Keyboard.close()
        busy = true
        let store = Store.shared, u = units
        let refs = maxes.compactMapValues { $0 > 0 ? u.toKg($0) : nil }
        Task {
            do {
                // Primero los días: si falla la red, el ciclo no queda a medias.
                if let next, let days = CycleQuestion.days(for: next, routine) { try await store.setRoutineDays(routine, days) }
                store.setSettings { question.answer(for: routine, raise: raise, next: next, refs: refs, in: &$0) }
                Haptics.success()
                Router.shared.say(next.map { "Empezaste \($0.name)" } ?? "Guardado")
            } catch { problem = "No pude guardarlo. \(RutError.text(error))" }
            busy = false
        }
    }
}
