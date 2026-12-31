// Una serie: número (toca para el tipo), peso y reps que se escriben ahí
// mismo, y el ✓. La usan el cuadro de abajo y la lista completa.
import GymTrackCore
import SwiftUI
import UIKit

struct SetRow: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var session = WorkoutSession.shared
    @ObservedObject private var hold = HoldRunner.shared
    let block: DraftBlock
    let index: Int
    let label: String
    let hints: BlockHints
    var showPrev = false                   // columna "anterior" (lista completa)
    var isCurrent = false

    private var units: Units { Store.shared.units }
    private var row: DraftSet { block.sets[index] }
    private var prev: SetRecord? { hints.prev(index) }

    var body: some View {
        HStack(spacing: 6) {
            kindMenu
            if showPrev { prevText.frame(maxWidth: .infinity, alignment: .leading) }
            fields
            if block.type == "time", isCurrent, !row.done, !showPrev, hold.state?.setId != row.id { play }
            check
        }
        .frame(minHeight: 48)
        .padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 12).fill(isCurrent ? pal.accent.opacity(0.12) : .clear))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(isCurrent ? pal.accent.opacity(0.55) : .clear, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { Keyboard.close(); session.change { $0.select(set: row.id) } }
    }

    // ---------- Tipo ----------
    private var kindMenu: some View {
        Menu {
            ForEach(SetKind.allCases) { k in
                Button { session.change { $0.update(row.id) { $0.kind = k } }; Haptics.tap() } label: {
                    Text(k.label)
                    Text(k.hint)
                    if row.kind == k { Image(systemName: "checkmark") }
                }
            }
            if block.sets.count > 1 {
                Button(role: .destructive) { withAnimation { session.change { $0.removeSet(row.id) } } } label: { Label("Quitar serie", systemImage: "trash") }
            }
        } label: {
            Text(label).font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(kindColor ?? (isCurrent ? pal.accent : pal.muted))
                .frame(width: 38, height: 44)
                .background(RoundedRectangle(cornerRadius: 10).fill((kindColor ?? .clear).opacity(0.16)).padding(.vertical, 4))
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Serie \(label), \(row.kind.label). Cambiar tipo")
    }
    private var kindColor: Color? {
        switch row.kind { case .normal: return nil; case .warmup: return pal.orange; case .drop: return pal.blue; case .failure: return pal.danger }
    }

    // ---------- Anterior o lo que toca ----------
    private var goal: String { block.type == "cardio" ? "" : row.target?.text(units) ?? "" }
    private var prevText: some View {
        let p = prev.map { SetText.short($0, type: block.type, units) } ?? ""
        return VStack(alignment: .leading, spacing: 1) {
            if !goal.isEmpty {
                Text(goal).font(.footnote.weight(.semibold))
                if !p.isEmpty { Text("ant. \(p)").font(.caption2).foregroundStyle(pal.muted) }
            } else {
                Text(p.isEmpty ? "—" : p).font(.footnote).foregroundStyle(pal.muted)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }

    // ---------- Campos ----------
    @ViewBuilder private var fields: some View {
        let id = row.id
        switch block.type {
        case "cardio":
            DraftField(value: row.sec.map { Double($0) / 60 }, hint: prev?.durationSec.map { Num.text(Double($0) / 60, max: 0) } ?? "", name: "Minutos", unit: showPrev ? "" : "min", integer: true, setId: id) { v in
                session.change { $0.update(id) { $0.sec = v.map { Int(($0 * 60).rounded()) } } }
            }
            DraftField(value: row.km, hint: (prev?.distanceKm).flatMap { $0 > 0 ? Num.text($0, max: 2) : nil } ?? "", name: "Kilómetros", unit: showPrev ? "" : "km", setId: id) { v in
                session.change { $0.update(id) { $0.km = v } }
            }
        case "time":
            DraftField(value: row.sec.map(Double.init), hint: row.target?.sec != nil ? row.target!.secText : prev?.durationSec.map(String.init) ?? "", name: "Segundos", unit: showPrev ? "" : "seg", integer: true, setId: id) { v in
                session.change { $0.update(id) { $0.sec = v.map { Int($0) } } }
            }
        default:
            DraftField(value: row.w.map(units.fineValue), hint: weightHint, name: "Peso", unit: showPrev ? "" : units.label, setId: id) { v in
                session.change { $0.update(id) { $0.w = v.map(units.toKg) } }
            }
            Text("×").font(.footnote).foregroundStyle(pal.muted)
            DraftField(value: row.reps.map(Double.init), hint: row.target?.reps != nil ? row.target!.repsText : prev.flatMap { $0.reps > 0 ? String($0.reps) : nil } ?? "", name: "Reps", unit: showPrev ? "" : "reps", integer: true, setId: id) { v in
                session.change { $0.update(id) { $0.reps = v.map { Int($0) } } }
            }
        }
    }
    private var weightHint: String {
        let w = (row.target?.w).flatMap { $0 > 0 ? $0 : nil } ?? prev.flatMap { $0.w > 0 ? $0.w : nil }
        return w.map(units.fine) ?? ""
    }

    // ---------- ▶ Contar los segundos ----------
    private var play: some View {
        Button { withAnimation(.easeOut(duration: 0.2)) { session.startHold(row.id) } } label: {
            Image(systemName: "play.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(pal.accent)
                .frame(width: 44, height: 38)
                .background(pal.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(pal.accent, lineWidth: 1))
                .frame(width: 48, height: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Contar los segundos de la serie \(label)")
    }

    // ---------- ✓ ----------
    private var check: some View {
        Button { Keyboard.close(); withAnimation(.easeOut(duration: 0.2)) { _ = session.toggle(row.id) } } label: {
            Image(systemName: "checkmark").font(.system(size: 17, weight: .bold))
                .foregroundStyle(row.done ? pal.onAccent : isCurrent ? pal.accent : pal.muted)
                .frame(width: 44, height: 38)
                .background(RoundedRectangle(cornerRadius: 11).fill(row.done ? pal.accent : pal.panel2))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(row.done ? .clear : isCurrent ? pal.accent : pal.line, lineWidth: isCurrent ? 1.5 : 1))
                .frame(width: 48, height: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(row.done ? "Desmarcar serie \(label)" : "Marcar serie \(label) como hecha")
    }
}

// Número dentro de la fila. En gris, lo que toca o lo de la vez anterior.
struct DraftField: View {
    @Environment(\.pal) private var pal
    let value: Double?
    let hint: String
    let name: String
    let unit: String                       // "" en la lista completa: ya está en el encabezado
    var integer = false
    let setId: UUID
    let save: (Double?) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 3) {
            TextField("", text: $text, prompt: Text(hint.isEmpty ? "–" : hint).foregroundStyle(pal.muted.opacity(0.75)))
                .keyboardType(integer ? .numberPad : .decimalPad)
                .multilineTextAlignment(unit.isEmpty ? .center : .trailing)
                .font(.system(size: 17, weight: .semibold)).monospacedDigit()
                .focused($focused)
            if !unit.isEmpty { Text(unit).font(.caption2).foregroundStyle(pal.muted).fixedSize() }
        }
        .padding(.horizontal, 7)
        .frame(minWidth: 56, maxWidth: unit.isEmpty ? 64 : .infinity, minHeight: 38)
        .background(pal.panel2, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(focused ? pal.accent : pal.line, lineWidth: focused ? 1.5 : 1))
        .frame(minHeight: 46)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onAppear { text = show(value) }
        .onChange(of: value) { _, v in if !focused { text = show(v) } }
        .onChange(of: text) { _, t in
            guard focused else { return }
            let clean = SetText.typed(t, integer: integer)
            if clean != t { text = clean; return }
            let v = Num.parse(clean).flatMap { $0 > 0 ? $0 : nil }
            if v != value { save(v) }
        }
        .onChange(of: focused) { _, on in
            if on {
                WorkoutSession.shared.change { $0.select(set: setId) }
                KeyboardWatch.shared.reveal()
                // Escribir reemplaza lo que había, sin tener que borrar.
                DispatchQueue.main.async {
                    if let f = UIResponder.focused as? UITextField { f.selectedTextRange = f.textRange(from: f.beginningOfDocument, to: f.endOfDocument) }
                }
            } else { text = show(value) }
        }
        .accessibilityLabel(name).accessibilityValue(text.isEmpty ? hint : text)
    }
    private func show(_ v: Double?) -> String { v.flatMap { $0 > 0 ? Num.text($0, max: integer ? 0 : 2) : nil } ?? "" }
}
