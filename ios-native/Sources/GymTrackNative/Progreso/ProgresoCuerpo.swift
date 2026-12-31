// Progreso → Cuerpo: peso, metas, ritmo, fotos, medidas y métricas.
import GymTrackCore
import SwiftUI

struct ProgresoCuerpo: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var nav = ProgresoNav.shared
    @ObservedObject private var router = Router.shared
    @Environment(\.pal) private var pal

    var body: some View {
        let s = ProgresoData.shared.summary
        VStack(alignment: .leading, spacing: 14) {
            // Las fotos de prueba no pueden bajar la pantalla: "progreso-abajo-panel" quita lo de arriba.
            if !(Demo.on && Demo.screen.contains("abajo")) { top(s) }
            FotosCard()
            MedidasCard()
            metrics
            history
        }
    }
    @ViewBuilder private func top(_ s: BodySummary) -> some View {
        PesoResumen(s: s)
        HStack(spacing: 10) {
            Button { router.sheet = .peso } label: { Label("Registrar peso", systemImage: "plus") }.buttonStyle(.secondary)
            Button { router.sheet = .metas } label: { Label("Metas", systemImage: "target") }.buttonStyle(.secondary)
        }
        Card {
            SectionTitle("Tu peso", note: store.units.label)
            PesoGrafica()
        }
    }

    private var metrics: some View {
        Card {
            DisclosureGroup(isExpanded: $nav.metricsOpen) {
                VStack(spacing: 12) {
                    MetricasGrid(profile: store.db.profile)
                    Button("Perfil") { router.sheet = .perfil }.buttonStyle(.secondary)
                }
                .padding(.top, 12)
            } label: { ProgresoRotulo(title: "Métricas del cuerpo", note: "IMC, TMB, TDEE, cintura") }
        }
    }
    private var history: some View {
        Card {
            DisclosureGroup(isExpanded: $nav.historyOpen) {
                VStack(spacing: 0) {
                    PesoLista(limit: 6)
                    if store.db.bodyweight.count > 6 { Button("Ver todo") { router.sheet = .peso }.buttonStyle(.secondary).padding(.top, 10) }
                }
                .padding(.top, 8)
            } label: { ProgresoRotulo(title: "Historial de peso", note: store.db.bodyweight.isEmpty ? "" : "\(store.db.bodyweight.count) registros") }
        }
    }
}

struct ProgresoRotulo: View {
    @Environment(\.pal) private var pal
    let title: String, note: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline).foregroundStyle(pal.text)
            if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(pal.muted) }
        }
        .frame(minHeight: 44, alignment: .leading)
    }
}

struct PesoGrafica: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    var body: some View {
        let u = store.units
        let points = store.db.bodyweight.compactMap { l in Dates.day(l.date).map { TrendPoint(date: $0, value: u.display(l.weight)) } }
        let goal = store.db.goals.targetWeightKg.flatMap { $0 > 0 ? u.display($0) : nil }
        TrendChart(lines: [TrendLine(id: "Peso", points: points, color: pal.accent)], target: goal,
                   targetText: goal.map { "Meta \(Num.text($0))" } ?? "", height: 240, empty: "Registrá tu peso 2 o más veces para ver la tendencia.",
                   format: { BodySummary.one($0) })
    }
}

// Peso de hoy, las dos metas y el ritmo.
private struct PesoResumen: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var router = Router.shared
    let s: BodySummary
    var body: some View {
        Card {
            if let w = s.weight {
                Button { router.sheet = .peso } label: { main(w) }.buttonStyle(.plain)
                HStack(alignment: .top, spacing: 10) {
                    goal("Meta de peso", s.weightGoal, none: "sin peso anotado", note: "")
                    goal("Meta de grasa", s.fatGoal, none: "sin medir todavía", note: s.fatNote)
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ritmo").font(.caption).foregroundStyle(pal.muted)
                    Text(s.pace).font(.title3.bold().monospacedDigit())
                    Text(s.paceHint).font(.caption).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                EmptyNote("Registrá tu peso para ver tu resumen")
                Button("Registrar peso") { router.sheet = .peso }.buttonStyle(.primary)
            }
        }
    }
    private func main(_ w: Double) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Text("Peso actual").font(.subheadline).foregroundStyle(pal.muted)
                    Image(systemName: "plus").font(.caption.bold()).foregroundStyle(pal.accent)
                }
                (Text(BodySummary.one(w)).font(.system(size: 40, weight: .heavy)) + Text(" \(s.weightGoal.unit)").font(.headline).foregroundStyle(pal.muted))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(s.change).font(.subheadline.weight(.semibold)).multilineTextAlignment(.trailing)
                if let d = s.date { Text(BodySummary.shortDate(d)).font(.caption).foregroundStyle(pal.muted) }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine).accessibilityHint("Registrar peso de hoy")
    }
    private func goal(_ label: String, _ g: BodySummary.Goal, none: String, note: String) -> some View {
        Button { router.sheet = .metas } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.caption).foregroundStyle(pal.muted)
                if g.goal != nil {
                    Text(g.goalText).font(.title3.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                    if g.now != nil { Text(g.arrow).font(.subheadline.weight(.semibold)).foregroundStyle(g.done ? pal.green : pal.accent) }
                } else {
                    Text("Poner meta").font(.subheadline.bold()).foregroundStyle(pal.accent)
                }
                Text((g.now != nil ? "hoy \(g.nowText)" : none) + (note.isEmpty ? "" : " · \(note)"))
                    .font(.caption2).foregroundStyle(pal.muted).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .padding(10).frame(maxWidth: .infinity, minHeight: 92, maxHeight: .infinity, alignment: .topLeading)
            .background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label): \(g.goalText) \(g.spoken)")
    }
}

// IMC, TMI, kcal, grasa y cintura con el último peso y las últimas medidas.
struct MetricasGrid: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    let profile: UserProfile
    var body: some View {
        let kg = store.db.bodyweight.last?.weight, m = store.db.measurements.last?.values ?? [:]
        let h = profile.heightCm, sex = profile.sex, act = profile.activityLevel
        let bmi = BodyMetrics.bmi(kg: kg, heightCm: h), tmi = BodyMetrics.tmi(kg: kg, heightCm: h)
        let bmr = BodyMetrics.bmr(kg: kg, heightCm: h, age: BodyMetrics.age(profile.birthdate), sex: sex)
        let tdee = BodyMetrics.tdee(bmr: bmr, activity: act)
        let fat = BodyMetrics.navyFat(sex: sex, heightCm: h, neck: m["neck"], waist: m["waist"], hips: m["hips"])
        let risk = BodyMetrics.waistRisk(m["waist"], sex: sex)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: 14) {
            StatCell(label: "IMC", value: bmi.map { Num.text($0) } ?? "—", sub: bmi == nil ? "Índice de masa corporal" : BodyMetrics.bmiCategory(bmi, activity: act))
            StatCell(label: "TMI", value: tmi.map { Num.text($0, max: 2) } ?? "—", sub: tmi == nil ? "Índice de masa triponderal" : BodyMetrics.tmiCategory(tmi))
            StatCell(label: "TMB", value: bmr.map { "\(Int($0)) kcal" } ?? "—", sub: "en reposo (Mifflin)")
            StatCell(label: "TDEE", value: tdee.map { "\(Int($0)) kcal" } ?? "—", sub: "con actividad")
            StatCell(label: "% grasa (US Navy)", value: fat.map { "\(Num.text($0)) %" } ?? "—", sub: "Calculado con tus medidas")
            StatCell(label: "Riesgo cintura", value: risk == nil ? "—" : BodyMetrics.waistRiskLabel(risk), sub: m["waist"].map { "cintura \(BodyMeasures.text($0))" },
                     subColor: riskColor(risk))
        }
        if let need = missing(kg: kg, m: m) { Text(need).font(.footnote).foregroundStyle(pal.muted) }
    }
    private func riskColor(_ r: String?) -> Color? {
        switch r {
        case "high": return pal.danger
        case "moderate": return pal.orange
        case "low": return pal.green
        default: return nil
        }
    }
    private func missing(kg: Double?, m: [String: Double]) -> String? {
        var out: [String] = []
        if kg == nil { out.append("tu peso") }
        if profile.heightCm == nil { out.append("altura") }
        if profile.birthdate == nil { out.append("fecha de nacimiento") }
        if (profile.sex ?? "").isEmpty { out.append("sexo") }
        if (profile.activityLevel ?? "").isEmpty { out.append("nivel de actividad") }
        if m["waist"] == nil || m["neck"] == nil { out.append("medidas de cintura y cuello") }
        return out.isEmpty ? nil : "Falta: \(out.joined(separator: ", "))."
    }
}
