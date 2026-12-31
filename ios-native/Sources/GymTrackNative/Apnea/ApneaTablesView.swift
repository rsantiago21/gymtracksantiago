// Tablas: la de hoy, CO2 y O2, los días de la semana y los ajustes.
import GymTrackCore
import SwiftUI

struct ApneaTables: View {
    @Environment(\.pal) private var pal
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.scenePhase) private var phase           // al volver otro día, "hoy" se pone al día
    @ObservedObject private var store = ApneaStore.shared
    @Binding var path: [ApneaPage]

    var body: some View {
        ApneaPageFrame(title: "Tablas") {
            today
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            layout {
                ApneaTile(type: .co2) { open(.co2) }
                ApneaTile(type: .o2) { open(.o2) }
            }
            ApneaDays()
            ApneaPrefsCard()
        }
    }

    // Sin récord no hay tiempos: tocar una tabla lleva a medirlo.
    private func open(_ t: ApneaType) { path.append(store.current == nil ? .record : .preview(t)) }

    @ViewBuilder private var today: some View {
        let plan = ApneaToday(store.data)
        if store.current == nil {
            ApneaDoButton(title: "Hacer la prueba de récord", note: "Tus tablas salen de tu récord") { path.append(.record) }
            Button("Ya sé mi récord") { path.append(.manual) }
                .font(.subheadline.weight(.semibold)).foregroundStyle(pal.accent).frame(minHeight: 44)
        } else if let plan, plan.state == .done {
            Card {
                Label(plan.title, systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(pal.text, pal.accent)
                Text(plan.sub).font(.footnote).foregroundStyle(pal.muted)
            }
        } else {
            let t = plan?.type ?? store.data.nextTable
            ApneaDoButton(title: plan?.state == .today ? "Hacer la tabla de hoy" : "Hacer una tabla",
                          note: "\(t.label) · \(ApneaTexts.meta(store.rounds(t), relax: store.data.prefs.relaxSec))") { open(t) }
            if let plan, plan.state == .next {
                Text("Tu próximo día: \(plan.when)").font(.footnote).foregroundStyle(pal.muted)
            }
        }
    }
}

// Botón grande de arriba. Abre la vista previa; ahí se empieza.
private struct ApneaDoButton: View {
    let title: String, note: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Label(title, systemImage: "play.fill").font(.title3.weight(.heavy))
                Text(note).font(.footnote.weight(.semibold)).opacity(0.8)
            }
            .padding(.vertical, 14)
        }
        .buttonStyle(.primary)
    }
}

private struct ApneaTile: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = ApneaStore.shared
    let type: ApneaType
    let action: () -> Void
    var body: some View {
        let rounds = store.rounds(type)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Text(type.label).font(.headline)
                Text(ApneaTexts.difference(type, record: store.current?.sec, prefs: store.data.prefs)).font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(ApneaTexts.purpose(type)).font(.footnote).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text(rounds.isEmpty ? "Falta tu récord" : ApneaTexts.meta(rounds, relax: store.data.prefs.relaxSec)).font(.footnote.weight(.semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(rounds.isEmpty ? "Medir récord" : "Hacer").font(.subheadline.weight(.heavy)).foregroundStyle(pal.accent)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(pal.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(14).frame(maxWidth: .infinity, minHeight: 210, alignment: .leading)
            .glass(RoundedRectangle(cornerRadius: 20), interactive: true).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// Él elige cuántas veces por semana, la app reparte los días y cada día se
// puede cambiar tocándolo.
private struct ApneaDays: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = ApneaStore.shared
    private let short = ["L", "M", "X", "J", "V", "S", "D"]
    var body: some View {
        let days = store.data.plan.days
        Card {
            HStack {
                Text("Veces por semana").font(.headline)
                Spacer()
                if !days.isEmpty {
                    Button("Quitar") { store.setDays([]) }.font(.footnote).foregroundStyle(pal.muted).frame(minHeight: 32)
                }
            }
            HStack(spacing: 6) {
                ForEach(1..<8) { n in
                    cell("\(n)", on: n == days.count, label: "\(n) \(n == 1 ? "vez" : "veces") por semana") { store.setDays(ApneaPlan.spread(n)) }
                }
            }
            if !days.isEmpty {
                Text("Días").font(.headline).padding(.top, 4)
                HStack(spacing: 6) {
                    ForEach(Array(Dates.weekKeys.enumerated()), id: \.element) { i, d in
                        cell(short[i], on: days.contains(d), label: Dates.dayLabel(d)) {
                            store.setDays(days.contains(d) ? days.filter { $0 != d } : days + [d])
                        }
                    }
                }
                Text("Una tabla por día, alternando CO2 y O2. Tocá un día para cambiarlo.").font(.caption).foregroundStyle(pal.muted)
            }
        }
    }
    private func cell(_ text: String, on: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: {
            Text(text).font(.body.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(on ? pal.onAccent : pal.text)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? pal.accent : pal.text.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct ApneaPrefsCard: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = ApneaStore.shared
    @State private var open = false
    @State private var rounds: Double?
    @State private var co2: Double?
    @State private var o2From: Double?
    @State private var o2To: Double?

    var body: some View {
        Card {
            DisclosureGroup(isExpanded: $open) {
                VStack(spacing: 12) {
                    row("Rondas", "de 3 a 12", $rounds)
                    row("CO2: apnea fija", "% del récord", $co2)
                    row("O2: primera apnea", "% del récord", $o2From)
                    row("O2: última apnea", "% del récord (máx. 85)", $o2To)
                    HStack(spacing: 10) {
                        Button("Valores normales") { Keyboard.close(); normal() }.buttonStyle(.secondary)
                        Button("Guardar", action: save).buttonStyle(.primary).disabled(edited == store.data.prefs)
                    }
                }
                .padding(.top, 12)
            } label: {
                Text("Ajustar tablas").font(.headline).foregroundStyle(pal.text).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            }
        }
        .onAppear(perform: load)
    }
    private func row(_ title: String, _ hint: String, _ value: Binding<Double?>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.medium))
                Text(hint).font(.caption).foregroundStyle(pal.muted)
            }
            Spacer(minLength: 8)
            NumberField(placeholder: "", value: value, integer: true, width: 84).accessibilityLabel(title)
        }
    }
    // Solo los números de esta caja: la relajación y los avisos no se tocan.
    private func normal() {
        let d = ApneaPrefs()
        store.update { $0.prefs.rounds = d.rounds; $0.prefs.co2Pct = d.co2Pct; $0.prefs.o2StartPct = d.o2StartPct; $0.prefs.o2MaxPct = d.o2MaxPct }
        load()
    }
    // Un campo vacío deja lo que estaba; lo demás se ajusta a lo permitido.
    private var edited: ApneaPrefs {
        var p = store.data.prefs
        func n(_ v: Double?, _ old: Int) -> Int { v.map { Int(min(9999, max(0, $0))) } ?? old }
        p.rounds = n(rounds, p.rounds); p.co2Pct = n(co2, p.co2Pct)
        p.o2StartPct = n(o2From, p.o2StartPct); p.o2MaxPct = n(o2To, p.o2MaxPct)
        return p.normalized
    }
    private func load() {
        let p = store.data.prefs
        rounds = Double(p.rounds); co2 = Double(p.co2Pct)
        o2From = Double(p.o2StartPct); o2To = Double(p.o2MaxPct)
    }
    private func save() {
        Keyboard.close()
        let p = edited
        store.update { $0.prefs = p }
        load()
        Haptics.success()
    }
}

// ---------- Vista previa ----------
struct ApneaPreview: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = ApneaStore.shared
    let type: ApneaType
    var body: some View {
        let rounds = store.rounds(type), relax = store.data.prefs.relaxSec
        ApneaPageFrame(title: type.label) {
            Text(ApneaTexts.trains(type) + " " + ApneaTexts.how(type, record: store.current?.sec, prefs: store.data.prefs))
                .font(.subheadline).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Card {
                Text("Relajarte antes").font(.headline)
                ApneaChips(options: ApneaChips.relax, value: relax, label: ApneaChips.minutes) { v in store.update { $0.prefs.relaxSec = v } }
            }
            ApneaCuesButton()
            Card { ApneaRoundRows(rounds: rounds, relax: relax) }
        } foot: {
            ApneaStartBar(title: "Empezar · \(Apnea.time(Apnea.total(rounds, relax: relax)))") { ApneaRunner.shared.startTable(type) }.disabled(rounds.isEmpty)
        }
    }
}

// Cada ronda con su barra: respirar (azul) y aguantar (color de la app).
private struct ApneaRoundRows: View {
    @Environment(\.pal) private var pal
    let rounds: [ApneaRound]
    let relax: Int
    var body: some View {
        let longest = max(1, rounds.map { $0.breathe + $0.hold }.max() ?? 1)
        HStack(spacing: 10) {
            Text("Ronda").frame(width: 48, alignment: .leading)
            Spacer()
            head("Respirás", pal.blue)
            head("Aguantás", pal.accent)
        }
        .font(.caption).foregroundStyle(pal.muted)
        if relax > 0 {
            HStack(spacing: 10) {
                Image(systemName: "wind").frame(width: 20, alignment: .leading).foregroundStyle(pal.blue)
                Text("Relajación").foregroundStyle(pal.muted)
                Spacer(minLength: 4)
                Text(Apnea.time(relax)).frame(width: 66, alignment: .trailing)
                Color.clear.frame(width: 66, height: 1)
            }
            .font(.body.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6).frame(minHeight: 32)
            .accessibilityElement(children: .combine)
        }
        ForEach(Array(rounds.enumerated()), id: \.offset) { i, r in
            HStack(spacing: 10) {
                Text("\(i + 1)").frame(width: 20, alignment: .leading).foregroundStyle(pal.muted)
                ApneaRoundBar(breathe: Double(r.breathe) / Double(longest), hold: Double(r.hold) / Double(longest))
                Text(Apnea.time(r.breathe)).frame(width: 66, alignment: .trailing)
                Text(Apnea.time(r.hold)).fontWeight(.heavy).frame(width: 66, alignment: .trailing)
            }
            .font(.body.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6).frame(minHeight: 32)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Ronda \(i + 1): respirás \(Apnea.time(r.breathe)), aguantás \(Apnea.time(r.hold))")
        }
    }
    private func head(_ t: String, _ c: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(c).frame(width: 7, height: 7)
            Text(t).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(width: 66, alignment: .trailing)
    }
}
private struct ApneaRoundBar: View {
    @Environment(\.pal) private var pal
    let breathe: Double, hold: Double
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 2) {
                RoundedRectangle(cornerRadius: 3).fill(pal.blue).frame(width: max(2, (g.size.width - 2) * breathe))
                RoundedRectangle(cornerRadius: 3).fill(pal.accent).frame(width: max(2, (g.size.width - 2) * hold))
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 8)
    }
}
