// Listas de músculos y piezas chicas que usan Inicio, la ficha y los resúmenes.
import GymTrackCore
import SwiftUI

// "Dorsales (dorsal ancho)": el nombre y, más chico, la parte entre paréntesis.
struct MuscleName: View {
    @Environment(\.pal) private var pal
    let label: String, detail: String
    private var text: Text {
        let name: Text = Text(verbatim: label).fontWeight(.semibold)
        if detail.isEmpty { return name }
        let part: Text = Text(verbatim: " (" + detail + ")").font(.footnote).foregroundColor(pal.muted)
        return name + part
    }
    var body: some View {
        text.font(.subheadline).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }
}

// Los músculos que más se trabajan, con sus series. onTap recibe la zona.
struct HeatList: View {
    @Environment(\.pal) private var pal
    let totals: [String: Double]
    var onTap: ((String) -> Void)?
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Heat.top(totals)) { m in
                if let onTap {
                    Button { onTap(m.zone) } label: { row(m, arrow: true) }.buttonStyle(.plain)
                } else {
                    row(m, arrow: false).accessibilityElement(children: .combine)
                }
            }
        }
    }
    private func row(_ m: Heat.Top, arrow: Bool) -> some View {
        HStack(spacing: 10) {
            Circle().fill(pal.heatColor(m.heat)).frame(width: 11, height: 11)
            MuscleName(label: m.label, detail: m.detail)
            Spacer(minLength: 8)
            Text(Heat.setsText(m.sets)).font(.subheadline.bold().monospacedDigit())
            if arrow { MuscleChevron() }
        }
        .frame(minHeight: arrow ? 44 : 34).contentShape(Rectangle())
    }
}

struct MuscleChevron: View {
    @Environment(\.pal) private var pal
    var body: some View { Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(pal.muted).accessibilityHidden(true) }
}

// Nombre, barra y número (fuerza, recuperación).
struct MuscleMeterRow: View {
    @Environment(\.pal) private var pal
    let label: String, sub: String, value: String
    let fill: Double                       // 0...1
    var color: Color?
    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label).font(.subheadline.weight(.semibold))
                Text(sub).font(.footnote).foregroundStyle(pal.muted).lineLimit(1)
                Spacer(minLength: 8)
                Text(value).font(.subheadline.bold().monospacedDigit())
                MuscleChevron()
            }
            Bar(value: fill, color: color, height: 6)
        }
        .padding(.vertical, 7).frame(minHeight: 44).contentShape(Rectangle())
    }
}

// Tres o cuatro datos en fila, cada uno en su caja.
struct MuscleStatRow: View {
    @Environment(\.pal) private var pal
    struct Item: Identifiable {
        let label: String, value: String, sub: String?, color: Color?
        var id: String { label }
        init(_ label: String, _ value: String, _ sub: String? = nil, _ color: Color? = nil) { self.label = label; self.value = value; self.sub = sub; self.color = color }
    }
    let items: [Item]
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(items) { i in
                StatCell(label: i.label, value: i.value, sub: i.sub, subColor: i.color)
                    .padding(10).frame(maxHeight: .infinity, alignment: .top)
                    .background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

enum MuscleText {
    static func series(_ n: Int) -> String { "\(n) \(n == 1 ? "serie" : "series")" }
    static func exercises(_ n: Int) -> String { "\(n) \(n == 1 ? "ejercicio" : "ejercicios")" }
    static func workouts(_ n: Int) -> String { "\(n) \(n == 1 ? "entreno" : "entrenos")" }
    static func sessions(_ n: Int) -> String { "\(n) \(n == 1 ? "sesión" : "sesiones")" }
}
