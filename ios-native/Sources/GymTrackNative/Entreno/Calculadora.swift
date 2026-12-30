// Calculadora: convertir kg y lb, y qué discos poner en la barra.
// Las cuentas están en PlateCalculator (Core).
import GymTrackCore
import SwiftUI

struct CalculadoraSheet: View {
    @State private var tab = 0
    @State private var calc: PlateCalculator
    init() {
        // Si hay una serie pendiente con peso, sirve de punto de partida.
        let u = Store.shared.units, d = WorkoutSession.shared.draft
        let w = d.flatMap { d in d.current.flatMap { d.blocks[$0.block].sets[$0.set].w } }
        _calc = State(initialValue: PlateCalculator(unit: u.label, target: w.map(u.fineValue)))
        _tab = State(initialValue: w == nil && Demo.screen != "calculadora-discos" ? 0 : 1)
    }
    var body: some View {
        SheetPage("Calculadora") {
            Segments(options: [(0, "Conversión"), (1, "Discos")], selection: $tab)
            if tab == 0 { Conversion() } else { Plates(calc: $calc) }
        }
    }
}

private struct Conversion: View {
    @Environment(\.pal) private var pal
    @State private var kg: Double?
    @State private var lb: Double?
    var body: some View {
        VStack(spacing: 12) {
            row("kg", Binding(get: { kg }, set: { kg = $0; lb = $0.map(PlateCalculator.toLb) }))
            Image(systemName: "arrow.up.arrow.down").font(.title3).foregroundStyle(pal.accent)
            row("lb", Binding(get: { lb }, set: { lb = $0; kg = $0.map(PlateCalculator.toKg) }))
        }
        .padding(.top, 8)
    }
    private func row(_ unit: String, _ value: Binding<Double?>) -> some View {
        HStack(spacing: 12) {
            NumberField(placeholder: "0", value: value)
            Text(unit).font(.title3.bold()).foregroundStyle(pal.muted).frame(width: 36, alignment: .leading)
        }
    }
}

private struct Plates: View {
    @Environment(\.pal) private var pal
    @Binding var calc: PlateCalculator

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Segments(options: [(true, "Barra"), (false, "Máquina")], selection: Binding(get: { calc.isBar }, set: { calc.setMode(bar: $0) }))
                Segments(options: [("kg", "kg"), ("lb", "lb")], selection: Binding(get: { calc.unit }, set: { calc.setUnit($0) })).frame(width: 110)
            }
            HStack(spacing: 10) {
                step("minus", "Menos", -1)
                HStack(spacing: 6) {
                    NumberField(placeholder: "Peso total", value: Binding(get: { calc.target }, set: { calc.setTarget($0) }), limit: calc.maxWeight)
                    Text(calc.unit).font(.headline).foregroundStyle(pal.muted)
                }
                step("plus", "Más", 1)
            }
            if calc.isBar {
                HStack(spacing: 8) {
                    Text("Barra").font(.footnote).foregroundStyle(pal.muted)
                    ForEach(calc.bars, id: \.self) { b in barChip(b) }
                }
            }
            PlateDrawing(calc: $calc)
            status
            HStack {
                Text(calc.isBar ? "Tocá un disco para sumarlo a cada lado" : "Tocá un disco para sumarlo").font(.footnote).foregroundStyle(pal.muted)
                Spacer()
                Button("Borrar") { calc.clear(); Haptics.tap() }.font(.footnote.bold()).frame(minHeight: 44)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(Array(calc.plates.enumerated()), id: \.element) { i, p in
                    Button { calc.add(p); Haptics.tap() } label: {
                        Text(PlateCalculator.text(p)).font(.headline.monospacedDigit()).foregroundStyle(PlateLook.ink[i])
                            .frame(maxWidth: .infinity, minHeight: 50).background(PlateLook.colors[i], in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain).accessibilityLabel("Sumar disco de \(PlateCalculator.text(p))")
                }
            }
        }
    }
    private func step(_ symbol: String, _ say: String, _ dir: Int) -> some View {
        Button { Keyboard.close(); calc.step(dir); Haptics.tap() } label: {
            Image(systemName: symbol).font(.title3.bold()).frame(width: 54, height: 48).background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.line, lineWidth: 1))
        }
        .buttonStyle(.plain).accessibilityLabel(say)
    }
    private func barChip(_ b: Double) -> some View {
        let on = b == calc.bar
        return Button { calc.setBar(b); Haptics.tap() } label: {
            Text("\(PlateCalculator.text(b)) \(calc.unit)").font(.subheadline.weight(on ? .bold : .medium)).foregroundStyle(on ? pal.onAccent : pal.text)
                .frame(maxWidth: .infinity, minHeight: 40).background(on ? pal.accent : pal.panel2, in: Capsule())
        }
        .buttonStyle(.plain)
    }
    @ViewBuilder private var status: some View {
        VStack(spacing: 6) {
            if let e = calc.emptyText { Text(e).foregroundStyle(pal.muted) }
            if !calc.loaded.isEmpty {
                Text((calc.isBar ? "Por lado: " : "Discos: ") + calc.groups.map { ($0.count > 1 ? "\($0.count) × " : "") + PlateCalculator.text($0.plate) }.joined(separator: " · ")).bold()
            }
            if let l = calc.limitText { Text(l).bold().foregroundStyle(pal.orange) }
            if let n = calc.note { Text(n).foregroundStyle(n.hasPrefix("Exacto") ? pal.orange : pal.muted) }
        }
        .font(.subheadline).multilineTextAlignment(.center).frame(maxWidth: .infinity)
    }
}

// Del más pesado al más liviano: azul, amarillo, verde, blanco, rojo y plateado.
private enum PlateLook {
    static let colors = ["#2f6fdf", "#f2c230", "#2fa35c", "#f4f4f4", "#d9423b", "#b9bec6"].map { Color(hex: $0) }
    static let ink: [Color] = [.white, .black, .white, .black, .white, .black]
    static let height: [CGFloat] = [1, 0.9, 0.78, 0.62, 0.5, 0.42]
    static let width: [CGFloat] = [17, 15, 13, 11, 9, 8]
}

private struct PlateDrawing: View {
    @Environment(\.pal) private var pal
    @Binding var calc: PlateCalculator
    // El dibujo se acomoda al ancho que hay: los discos nunca ensanchan la pantalla.
    var body: some View {
        GeometryReader { g in
            rig(room: calc.isBar ? (g.size.width - 110) / 2 : g.size.width - 60)
                .frame(width: g.size.width, height: 120).clipped()
        }
        .frame(height: 120)
        .animation(.easeOut(duration: 0.18), value: calc.loaded)
    }
    private func rig(room: CGFloat) -> some View {
        HStack(spacing: 2) {
            if calc.isBar {
                sleeve
                side(reversed: true, room: room)
                Rectangle().fill(pal.muted).frame(width: 5, height: 26)
                Rectangle().fill(pal.muted.opacity(0.7)).frame(height: 9).frame(maxWidth: .infinity)
                    .overlay(alignment: .top) { Text("\(PlateCalculator.text(calc.bar)) \(calc.unit)").font(.caption2.bold()).foregroundStyle(pal.muted).fixedSize().offset(y: -18) }
                Rectangle().fill(pal.muted).frame(width: 5, height: 26)
                side(reversed: false, room: room)
                sleeve
            } else {
                Rectangle().fill(pal.muted).frame(width: 7, height: 60)
                side(reversed: false, room: room)
                Rectangle().fill(pal.muted.opacity(0.7)).frame(width: 40, height: 9)
            }
        }
    }
    private var sleeve: some View { Rectangle().fill(pal.muted.opacity(0.7)).frame(width: 14, height: 9) }
    // Muchos discos: se ven más finos para que entren.
    private func side(reversed: Bool, room: CGFloat) -> some View {
        let all = Array(calc.loaded.enumerated()), list = reversed ? all.reversed() : all
        let gaps: CGFloat = 1.5 * CGFloat(max(0, all.count - 1))
        let wide: CGFloat = calc.loaded.reduce(CGFloat(0)) { $0 + PlateLook.width[calc.plates.firstIndex(of: $1) ?? 0] }
        let k: CGFloat = min(1, max(0.05, (room - gaps) / max(1, wide)))
        return HStack(spacing: 1.5) {
            ForEach(list, id: \.offset) { i, p in
                let n = calc.plates.firstIndex(of: p) ?? 0
                Button { calc.remove(at: i); Haptics.tap() } label: {
                    RoundedRectangle(cornerRadius: 3).fill(PlateLook.colors[n]).frame(width: PlateLook.width[n] * k, height: 112 * PlateLook.height[n])
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(.black.opacity(0.35), lineWidth: 1))
                        .frame(height: 116).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Quitar disco de \(PlateCalculator.text(p))")
            }
        }
    }
}
