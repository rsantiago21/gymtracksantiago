// Tarjeta "Tu cuerpo": qué pinta la silueta y la lista de músculos de cada modo.
import GymTrackCore
import SwiftUI

struct InicioBodyCard: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    @ObservedObject private var state = InicioState.shared

    var body: some View {
        Card {
            SectionTitle("Tu cuerpo")
            Segments(options: InicioState.Mode.allCases.map { ($0, $0.label) }, selection: $state.mode)
            Text(sub).font(.footnote).foregroundStyle(pal.muted)
            switch state.mode {
            case .sets: SetsList()
            case .strength: StrengthList(score: BodyData.shared.strength)
            case .recovery: RecoveryList(rows: MuscleCard.recoveryList(BodyData.shared.recovery))
            }
        }
    }
    private var sub: String {
        switch state.mode {
        case .sets: return "Lo que trabajaste en los últimos 7 días"
        case .strength: return "Puntaje de fuerza · últimos \(StrengthScore.days) días"
        case .recovery: return "Qué músculos ya descansaron y cuáles no"
        }
    }
}

private struct SetsList: View {
    @Environment(\.pal) private var pal
    var body: some View {
        let totals = BodyData.shared.weekSets
        if totals.isEmpty {
            EmptyNote("Todavía no hay series en los últimos 7 días. Cuando entrenés, tus músculos se van a encender acá.")
        } else {
            HeatList(totals: totals) { InicioState.shared.open($0) }
            Text("Tocá un músculo para ver sus series, tu fuerza y tus ejercicios.").font(.footnote).foregroundStyle(pal.muted)
        }
    }
}

private struct StrengthList: View {
    @Environment(\.pal) private var pal
    let score: StrengthScore
    private var rows: [(info: StrengthScore.GroupInfo, s: StrengthScore.Group?)] {
        // De mayor a menor; los empates quedan en el orden de siempre.
        let known = StrengthScore.groupInfo.enumerated().sorted { a, b in
            let x: Int = score.groups[a.element.id]?.score ?? -1, y: Int = score.groups[b.element.id]?.score ?? -1
            return x != y ? x > y : a.offset < b.offset
        }
        return known.map { (info: $0.element, s: score.groups[$0.element.id]) }
    }
    var body: some View {
        if score.groups.isEmpty {
            EmptyNote("Todavía no hay ejercicios con peso en los últimos \(StrengthScore.days) días para calcular el puntaje.")
        } else {
            total
            VStack(spacing: 0) {
                ForEach(rows, id: \.info.id) { r in
                    Button { InicioState.shared.open(r.info.zones[0]) } label: {
                        row(r.info, r.s)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
    @ViewBuilder private func row(_ g: StrengthScore.GroupInfo, _ s: StrengthScore.Group?) -> some View {
        if let s { MuscleMeterRow(label: g.label, sub: s.label, value: String(s.score), fill: max(0.03, Double(s.score) / 100), color: pal.heat) }
        else { MuscleMeterRow(label: g.label, sub: "", value: "—", fill: 0).opacity(0.5) }
    }
    @ViewBuilder private var total: some View {
        if let overall = score.overall, let bw = score.bodyweight {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(overall)").font(.system(size: 40, weight: .heavy)).monospacedDigit()
                Text(score.overallLabel).font(.headline).foregroundStyle(pal.heat)
            }
            Text("Puntaje general de \(score.groups.count) de \(StrengthScore.groupInfo.count) grupos · 60 = intermedio. Aproximado: tu máximo estimado comparado con tu peso (\(Store.shared.units.full(bw))).")
                .font(.footnote).foregroundStyle(pal.muted)
        } else {
            Text("Registrá tu peso corporal en Progreso para ver tu nivel. Por ahora se comparan tus músculos entre sí.")
                .font(.footnote).foregroundStyle(pal.muted)
        }
    }
}

private struct RecoveryList: View {
    @Environment(\.pal) private var pal
    let rows: [(key: String, recovery: Recovery)]
    var body: some View {
        VStack(spacing: 4) {
            Capsule().fill(LinearGradient(colors: [Palette.recovery(0), Palette.recovery(0.5), Palette.recovery(1)], startPoint: .leading, endPoint: .trailing)).frame(height: 8)
            HStack { Text("Recién entrenado"); Spacer(); Text("Listo") }.font(.caption).foregroundStyle(pal.muted)
        }
        .accessibilityHidden(true)
        let ready = rows.filter { $0.recovery.isReady }.count
        if rows.isEmpty {
            EmptyNote("No entrenaste en los últimos 7 días, así que todo está listo.")
        } else {
            if ready > 0, ready < rows.count { Text("\(ready) de \(rows.count) ya están listos.").font(.subheadline) }
            VStack(spacing: 0) {
                ForEach(rows, id: \.key) { r in
                    let pct = Int((r.recovery.pct * 100).rounded())
                    Button { InicioState.shared.open(r.key) } label: {
                        MuscleMeterRow(label: Zones.cardLabel(r.key), sub: r.recovery.text, value: "\(pct)%",
                                 fill: max(0.03, r.recovery.pct), color: Palette.recovery(r.recovery.pct))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        Text("Los músculos grandes tardan unos \(Int(Recovery.bigHours / 24)) días y los demás unos \(Int(Recovery.smallHours / 24)). Si los trabajaste poco, se recuperan antes. Los que no entrenaste en 7 días quedan en gris.")
            .font(.footnote).foregroundStyle(pal.muted)
    }
}
