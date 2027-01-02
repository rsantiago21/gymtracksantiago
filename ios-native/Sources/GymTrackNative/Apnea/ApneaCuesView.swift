// Avisos de apnea: qué suena y cuándo. Todo se guarda al tocar, y al encender
// uno se oye cómo suena. Los tiempos los calcula Apnea.cues.
import GymTrackCore
import SwiftUI

// Botones para elegir un número entre pocos.
struct ApneaChips: View {
    @Environment(\.pal) private var pal
    let options: [Int], value: Int
    let label: (Int) -> String
    let pick: (Int) -> Void

    static let relax = [0, 60, 120, 180, 300]
    nonisolated static func minutes(_ s: Int) -> String { s == 0 ? "No" : s % 60 == 0 ? "\(s / 60) min" : Apnea.time(s) }
    nonisolated static func seconds(_ s: Int) -> String { s == 0 ? "No" : "\(s) s" }

    var body: some View {
        // Un valor guardado en la web que no está en la lista también se muestra.
        let all = options.contains(value) ? options : (options + [value]).sorted()
        HStack(spacing: 6) {
            ForEach(all, id: \.self) { v in
                let on = v == value
                Button { Haptics.tap(); pick(v) } label: {
                    Text(label(v)).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundStyle(on ? pal.onAccent : pal.text)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? pal.accent : pal.text.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct ApneaCuesButton: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = ApneaStore.shared
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "bell").font(.title3).foregroundStyle(pal.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Avisos").font(.headline)
                    Text(ApneaTexts.cues(store.data.prefs)).font(.footnote).foregroundStyle(pal.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(pal.muted)
            }
            .padding(14).frame(maxWidth: .infinity, minHeight: 58)
            .glass(RoundedRectangle(cornerRadius: 18), interactive: true).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $open) { ApneaCuesSheet() }
    }
}

struct ApneaCuesSheet: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = ApneaStore.shared
    @State private var minutes = 0
    @State private var seconds = 45

    var body: some View {
        let p = store.data.prefs
        SheetPage("Avisos") {
            Card {
                chips("Antes de aguantar", [0, 5, 10, 15, 30], \.cueBefore, .before)
                toggle("A la mitad de la apnea", \.cueHalf, .half)
                chips("Antes de respirar", [0, 10, 15, 30], \.cueLeft, .left)
                chips("En las tablas, cada", [0, 15, 30, 60], \.cueEvery, .every)
                toggle("Últimos 3 segundos", \.cueTicks, .tick)
            }
            Card {
                Text("Prueba de récord").font(.headline)
                toggle("Cada minuto", \.cueMinute, .every)
                toggle("Al pasar tu récord", \.cueBest, .best)
            }
            Card {
                Text("Tus avisos").font(.headline)
                Text("Contando desde que aguantás.").font(.footnote).foregroundStyle(pal.muted)
                ForEach(p.cueMarks, id: \.self) { m in
                    HStack {
                        Text(Apnea.time(m)).font(.title3.bold().monospacedDigit())
                        Spacer()
                        Button("Quitar") { store.update { $0.prefs.cueMarks.removeAll { $0 == m } } }
                            .foregroundStyle(pal.danger).frame(minHeight: 44).accessibilityLabel("Quitar el aviso de \(Apnea.time(m))")
                    }
                }
                if p.cueMarks.count < ApneaPrefs.maxMarks {
                    HStack(spacing: 0) {
                        wheel("min", Array(0...14), $minutes)
                        wheel("s", Array(stride(from: 0, through: 55, by: 5)), $seconds)
                    }
                    Button("Agregar \(Apnea.time(new))") {
                        let sec = new
                        store.update { $0.prefs.cueMarks.append(sec); $0.prefs = $0.prefs.normalized }
                        ApneaRunner.preview(.mark)
                    }
                    .buttonStyle(.secondary).disabled(new < 5 || p.cueMarks.contains(new)).opacity(new < 5 || p.cueMarks.contains(new) ? 0.4 : 1)
                }
            }
            Card {
                Toggle("Avisos de voz", isOn: Binding(get: { Voice.apnea }, set: { v in
                    if v { Voice.setApnea(true) } else { store.update { $0.prefs.voice = false } }
                }))
                .tint(pal.accent).frame(minHeight: 44)
            }
            Text("También suenan con la pantalla bloqueada, sin pausar tu música.")
                .font(.footnote).foregroundStyle(pal.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        }
    }
    private var new: Int { minutes * 60 + seconds }

    private func chips(_ title: String, _ options: [Int], _ key: WritableKeyPath<ApneaPrefs, Int>, _ sound: ApneaCue.Kind) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.body.weight(.medium))
            ApneaChips(options: options, value: store.data.prefs[keyPath: key], label: ApneaChips.seconds) { v in
                store.update { $0.prefs[keyPath: key] = v }
                if v > 0 { ApneaRunner.preview(sound) }
            }
        }
        .padding(.vertical, 2)
    }
    private func toggle(_ title: String, _ key: WritableKeyPath<ApneaPrefs, Bool>, _ sound: ApneaCue.Kind?) -> some View {
        Toggle(title, isOn: Binding(get: { store.data.prefs[keyPath: key] }, set: { v in
            store.update { $0.prefs[keyPath: key] = v }
            if v, let sound { ApneaRunner.preview(sound) }
        }))
        .tint(pal.accent).frame(minHeight: 44)
    }
    private func wheel(_ unit: String, _ values: [Int], _ value: Binding<Int>) -> some View {
        Picker(unit, selection: value) {
            ForEach(values, id: \.self) { Text("\($0) \(unit)").tag($0) }
        }
        .pickerStyle(.wheel).frame(maxWidth: .infinity).frame(height: 110).clipped()
    }
}
