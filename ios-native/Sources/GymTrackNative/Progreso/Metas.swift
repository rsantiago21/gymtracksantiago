// Metas del cuerpo: peso y % de grasa, cada una opcional. Lo que falta se dice
// solo con la flecha y el número ("↓ 5,9 kg").
import GymTrackCore
import SwiftUI

struct MetasSheet: View { var body: some View { SheetPage("Metas", detents: [.medium, .large]) { MetasForm() } } }

// Hoy, y lo que falta para una meta. (BodyGoals de Core hace la misma cuenta.)
@MainActor
private enum GoalsNow {
    static var weight: Double? { Store.shared.db.bodyweight.last.map { Store.shared.units.display($0.weight) } }
    // El más nuevo entre el anotado con el peso y el de las medidas (US Navy).
    static var fat: Double? {
        let db = Store.shared.db
        let scale = db.bodyweight.last { $0.bodyFat != nil }.map { ($0.date, $0.bodyFat!) }
        var navy: (String, Double)?
        if let m = db.measurements.last(where: { ($0.values["waist"] ?? 0) > 0 && ($0.values["neck"] ?? 0) > 0 }), let h = db.profile.heightCm, h > 0, let sex = db.profile.sex {
            let waist = m.values["waist"]!, neck = m.values["neck"]!, hips = m.values["hips"] ?? 0
            let v = sex == "m" ? 86.010 * log10(waist - neck) - 70.041 * log10(h) + 36.76
                : hips > 0 ? 163.205 * log10(waist + hips - neck) - 97.684 * log10(h) - 78.387 : 0
            if v.isFinite, v > 0 { navy = (m.date, (v * 10).rounded() / 10) }
        }
        guard let s = scale else { return navy?.1 }
        guard let n = navy else { return s.1 }
        return s.0 >= n.0 ? s.1 : n.1
    }
    static func left(_ goal: Double?, _ now: Double?, _ unit: String, fat: Bool) -> (text: String, say: String, done: Bool)? {
        guard let goal, goal > 0, let now else { return nil }
        let d = (abs(goal - now) * 10).rounded() / 10
        // El peso se da por cumplido a menos de 0,3 kg; la grasa, al llegar o bajar de ahí.
        if d == 0 || (fat ? now <= goal : abs(goal - now) < 0.3 * (Store.shared.units.isLb ? Units.lbPerKg : 1)) { return ("¡meta cumplida!", "meta cumplida", true) }
        let down = goal < now, amount = "\(Num.text(d)) \(unit)"
        return ("\(down ? "↓" : "↑") \(amount)", "\(down ? "bajar" : "subir") \(amount)", false)
    }
}

private struct MetasForm: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    @State private var weight: Double?
    @State private var fat: Double?
    @State private var shownWeight: Double?                // lo que se veía al abrir
    @State private var ready = false
    @State private var error = ""

    var body: some View {
        let u = store.units.label
        let w = GoalsNow.weight, f = GoalsNow.fat
        if ready {
            row("Peso", "scalemass.fill", w.map { "hoy \(Num.text($0)) \(u)" } ?? "sin peso anotado", u, $weight, GoalsNow.left(weight, w, u, fat: false))
            row("Grasa", "percent", f.map { "hoy \(Num.text($0)) %" } ?? "sin medir todavía", "%", $fat, GoalsNow.left(fat, f, "%", fat: true))
        }
        Text("Podés poner solo una. Vacía = sin meta.").font(.footnote).foregroundStyle(pal.muted)
        if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(pal.danger) }
        Button("Guardar") { save() }.buttonStyle(.primary)
            .onAppear {
                guard !ready else { return }
                shownWeight = store.db.goals.targetWeightKg.map(store.units.display)
                weight = shownWeight; fat = store.db.goals.targetBodyFatPct; ready = true
            }
    }
    private func row(_ name: String, _ symbol: String, _ today: String, _ unit: String, _ value: Binding<Double?>, _ left: (text: String, say: String, done: Bool)?) -> some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title3).foregroundStyle(pal.accent).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.headline)
                    Text(today).font(.footnote).foregroundStyle(pal.muted)
                    if let l = left {
                        Text(l.text).font(.title3.bold().monospacedDigit()).foregroundStyle(l.done ? pal.green : pal.accent)
                            .lineLimit(1).minimumScaleFactor(0.7).accessibilityLabel(l.say)
                    }
                }
                Spacer(minLength: 8)
                NumberField(placeholder: "—", value: value, width: 92).accessibilityLabel("Meta de \(name.lowercased())")
                Text(unit).font(.subheadline).foregroundStyle(pal.muted).frame(minWidth: 20, alignment: .leading)
            }
        }
    }
    private func save() {
        Keyboard.close()
        if let w = weight, w <= 0 { error = "Revisá el peso."; return }
        if let f = fat, f <= 0 || f >= 70 { error = "Revisá el % de grasa."; return }
        var g = store.db.goals
        // Sin cambios queda el valor exacto que ya estaba (sin redondeos).
        if weight != shownWeight { g.targetWeightKg = weight.map(store.units.toKg) }
        g.targetBodyFatPct = fat
        store.saveGoals(g)
        Haptics.success()
        dismiss()
    }
}
