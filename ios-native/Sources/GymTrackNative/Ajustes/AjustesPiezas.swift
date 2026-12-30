// Piezas de Ajustes: grupo con título, interruptor y fila con botón.
import GymTrackCore
import SwiftUI

struct AjustesGroup<C: View>: View {
    let title: String
    @ViewBuilder var content: C
    init(_ title: String, @ViewBuilder content: () -> C) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Card { content }
        }
    }
}

// Nombre y, debajo, una explicación corta.
struct AjustesLabel: View {
    @Environment(\.pal) private var pal
    let title: String
    var note = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.semibold))
            if !note.isEmpty { Text(note).font(.caption).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

// Interruptor de una clave de los ajustes (sí/no).
struct AjustesSwitch: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    let title: String
    var note = ""
    let key: String
    let initial: Bool                      // lo que vale si nunca se tocó
    var changed: (@MainActor (Bool) -> Void)?
    var body: some View {
        let on = Binding<Bool>(get: { store.settings[key].bool ?? initial }, set: { v in
            store.setSettings { $0[key] = .bool(v) }
            changed?(v)
        })
        // El color de la silueta: con acento blanco, el botón blanco no se vería.
        Toggle(isOn: on) { AjustesLabel(title: title, note: note) }.tint(pal.heat).frame(minHeight: 44)
    }
}

// Fila con un número y botones de menos y más.
struct AjustesStepper: View {
    let title: String
    var note = ""
    let value: Int
    let range: ClosedRange<Int>
    var step = 1
    var text: (Int) -> String = { String($0) }
    let set: @MainActor (Int) -> Void
    var body: some View {
        let v = Binding<Int>(get: { min(max(value, range.lowerBound), range.upperBound) }, set: { n in set(n) })
        Stepper(value: v, in: range, step: step) {
            HStack {
                AjustesLabel(title: title, note: note)
                Spacer(minLength: 6)
                Text(text(value)).font(.subheadline.bold().monospacedDigit())
            }
        }
        .frame(minHeight: 44)
    }
}

struct AjustesLine: View {
    @Environment(\.pal) private var pal
    var body: some View { Rectangle().fill(pal.line).frame(height: 1) }
}
