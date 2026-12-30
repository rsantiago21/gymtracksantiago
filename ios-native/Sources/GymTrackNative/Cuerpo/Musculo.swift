// Ficha de un músculo. Sube desde abajo hasta la mitad, con la silueta a la
// vista, y se puede estirar. Tres partes: Resumen (la ficha de Inicio en la
// web), Progreso y Medidas (zone-modal.js).
//   router.sheet = .musculo("chest")     // una zona muscular
//   router.sheet = .musculo("brazo")     // una zona general de Progreso: abre en Medidas
import GymTrackCore
import SwiftUI

struct MusculoSheet: View {
    enum Tab: String, Hashable { case resumen, progreso, medidas }
    let zone: String
    private let general: GeneralZone?      // si se abrió con una zona general
    @ObservedObject private var store = Store.shared
    @ObservedObject private var inicio = InicioState.shared
    @State private var tab: Tab
    @State private var exercise: Exercise?
    private let half = PresentationDetent.fraction(0.56)

    init(zone: String) {
        self.zone = zone
        let g = GeneralZone.all.first { $0.id == zone }
        general = g
        let start: Tab
        if Demo.screen.hasPrefix("musculo-") { start = Tab(rawValue: String(Demo.screen.dropFirst(8))) ?? .resumen }
        else if let g { start = g.measure.isEmpty ? .progreso : .medidas }
        else { start = Router.shared.section == .progreso ? .progreso : .resumen }
        _tab = State(initialValue: start)
    }

    // En Inicio se puede tocar otro músculo con la ficha abierta: cambia sin cerrarse.
    private var key: String { Zones.card(inicio.selected ?? zone) }
    private var measures: GeneralZone? { general ?? GeneralZone.of(muscle: Zones.cardZones(key)[0]) }
    private var zones: [String] { general?.muscles ?? Zones.cardZones(key) }
    private var title: String {
        if let general { return general.label }
        let d = Zones.cardDetail(key)
        return Zones.cardLabel(key) + (d.isEmpty ? "" : " (\(d))")
    }
    private var tabs: [(Tab, String)] {
        var out: [(Tab, String)] = general == nil ? [(.resumen, "Resumen")] : []
        out.append((.progreso, "Progreso"))
        if let m = measures, !m.measure.isEmpty { out.append((.medidas, "Medidas")) }
        return out
    }
    private var shown: Tab { tabs.contains { $0.0 == tab } ? tab : .progreso }

    var body: some View {
        SheetPage(title, detents: [half, .large]) {
            if let ex = exercise {
                MuscleExerciseView(exercise: ex, back: title) { exercise = nil }
            } else {
                if tabs.count > 1 { Segments(options: tabs, selection: Binding(get: { shown }, set: { tab = $0 })) }
                switch shown {
                case .resumen: MuscleCardView(card: BodyData.shared.card(key)) { exercise = $0 }
                case .progreso: MuscleProgressView(zones: zones) { exercise = $0 }.id(zones)
                case .medidas: if let m = measures { MuscleMeasuresView(zone: m).id(m.id) }
                }
            }
        }
        .presentationBackgroundInteraction(inicio.selected == nil ? .automatic : .enabled(upThrough: half))
        .onChange(of: inicio.selected) { _, _ in exercise = nil }
        .onDisappear { inicio.selected = nil }
    }
}

// ---------- Resumen ----------
private struct MuscleCardView: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    let card: MuscleCard
    let open: (Exercise) -> Void

    var body: some View {
        MuscleStatRow(items: stats)
        if let r = card.recovery {
            let pct = Int((r.pct * 100).rounded())
            line(Palette.recovery(r.pct), "\(r.text) · \(pct)% recuperado")
        } else {
            line(Palette.recovery(1), "Listo · no lo entrenaste en los últimos 7 días")
        }
        if !card.parts.isEmpty { parts }
        if let s = card.strength {
            Text("Tu mejor: \(bestName(s)), \(store.units.full(s.bestE1rm)) máx. estimado").font(.footnote).foregroundStyle(pal.muted)
        }
        Text("Ejercicios").font(.headline)
        if card.exercises.isEmpty {
            Text("No lo has entrenado en los últimos \(ZoneIndex.days) días.").font(.subheadline).foregroundStyle(pal.muted)
        } else {
            VStack(spacing: 0) { ForEach(card.exercises) { row($0) } }
        }
    }
    private var stats: [MuscleStatRow.Item] {
        typealias Item = MuscleStatRow.Item
        var strength = Item("Fuerza", "—", "sin datos")
        if let s = card.strength { strength = Item("Fuerza", String(s.score), s.label.isEmpty ? "vs. tu grupo más fuerte" : s.label) }
        var last = Item("Último día", "—", "en \(ZoneIndex.days) días")
        if let d = card.last { last = Item("Último día", Dates.ago(d), Dates.weekDayMonth(d)) }
        let share: String = card.weekSets > 0 ? "\(card.weekPct)% de tu semana" : "nada esta semana"
        return [Item("Series · 7 días", MuscleCard.setsText(card.weekSets), share), strength, last]
    }
    private func bestName(_ s: StrengthScore.Group) -> String { store.index.byId[s.bestExerciseId].map(store.name) ?? s.bestName }
    private func line(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 8) { Circle().fill(color).frame(width: 10, height: 10); Text(text).font(.subheadline) }
    }
    private var parts: some View {
        let top = card.parts.map(\.sets).max() ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            Text("Por partes · series en 7 días").font(.footnote).foregroundStyle(pal.muted)
            ForEach(card.parts, id: \.label) { p in
                HStack(spacing: 10) {
                    Text(p.label).font(.subheadline).frame(width: 54, alignment: .leading)
                    Bar(value: top > 0 ? p.sets / top : 0, color: pal.heat)
                    Text(MuscleCard.setsText(p.sets)).font(.subheadline.bold().monospacedDigit()).frame(width: 40, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
    private func row(_ e: ZoneIndex.Ex) -> some View {
        let ex = store.index.byId[e.id]
        return Button { if let ex { open(ex) } } label: {
            HStack(spacing: 10) {
                ExerciseImage(guide: ex.flatMap { store.settings.guide(for: $0) }, animated: false)
                    .frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(ex.map(store.name) ?? e.name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                    Text(e.week > 0 ? "\(MuscleText.series(e.week)) esta semana" : Dates.ago(e.last)).font(.footnote).foregroundStyle(pal.muted)
                }
                Spacer(minLength: 8)
                if ex != nil { MuscleChevron() }
            }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(ex == nil)
    }
}

// ---------- Progreso ----------
private struct MuscleProgressView: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    let zones: [String]
    let open: (Exercise) -> Void
    @State private var data: MuscleProgress?

    var body: some View {
        Group {
            if let p = data {
                if p.exercises.isEmpty { EmptyNote("No hay ejercicios registrados para esta zona todavía.") } else { content(p) }
            } else {
                Color.clear.frame(height: 120)
            }
        }
        .onAppear(perform: load)
        .onChange(of: store.version) { _, _ in load() }
    }
    private func load() { data = MuscleProgress(zones, store.db, index: store.index) }
    @ViewBuilder private func content(_ p: MuscleProgress) -> some View {
        let u = store.units
        VStack(alignment: .leading, spacing: 14) {
            Text("Últimos 30 días").font(.footnote).foregroundStyle(pal.muted)
            MuscleStatRow(items: stats(p))
            if p.points.count >= 2 {
                Text("Volumen por entreno (\(u.label))").font(.footnote).foregroundStyle(pal.muted)
                MuscleChart(lines: [line(p)], format: { Num.grouped($0) + " " + u.label })
            } else {
                EmptyNote("Registrá más sesiones para ver la evolución.")
            }
            Text("Ejercicios").font(.headline)
            VStack(spacing: 0) { ForEach(p.exercises) { row($0) } }
        }
    }
    private func stats(_ p: MuscleProgress) -> [MuscleStatRow.Item] {
        let u = store.units
        let volume: String = Num.grouped(u.display(p.volume)) + " " + u.label
        let best: String = p.best1RM > 0 ? u.full(p.best1RM) : "—"
        return [MuscleStatRow.Item("Series", String(p.sets)), MuscleStatRow.Item("Volumen", volume), MuscleStatRow.Item("Récord estimado", best)]
    }
    private func line(_ p: MuscleProgress) -> MuscleChart.Line {
        let u = store.units
        let points = p.points.map { MuscleProgress.Point(date: $0.date, value: u.display($0.value)) }
        return MuscleChart.Line(label: "Volumen", color: pal.accent, points: points)
    }
    private func sub(_ e: MuscleProgress.Ex) -> String {
        let n = MuscleText.sessions(e.sessions)
        return e.volume > 0 ? "\(n) · \(Num.grouped(store.units.display(e.volume))) \(store.units.label)" : n
    }
    private func row(_ e: MuscleProgress.Ex) -> some View {
        Button { open(e.exercise) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.name(e.exercise)).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                    Text(sub(e)).font(.footnote).foregroundStyle(pal.muted)
                }
                Spacer(minLength: 8)
                MuscleChevron()
            }
            .padding(.vertical, 8).frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(pal.line).frame(height: 1) }
    }
}

// Un ejercicio: su récord, la gráfica y las últimas veces.
private struct MuscleExerciseView: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    let exercise: Exercise
    let back: String
    let close: () -> Void

    var body: some View {
        let list = MuscleProgress.sessions(exercise, store.db, index: store.index)
        let metric = MuscleProgress.metric(exercise, list)
        Button(action: close) { Label(back, systemImage: "chevron.left").font(.subheadline.weight(.semibold)).frame(minHeight: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(pal.accent)
        VStack(alignment: .leading, spacing: 2) {
            Text(store.name(exercise)).font(.title3.bold())
            let long = store.settings.technicalName(exercise)
            if !long.isEmpty { Text(long).font(.footnote).foregroundStyle(pal.muted) }
        }
        if list.isEmpty { EmptyNote("Sin sesiones registradas.") } else { content(list, metric) }
    }
    @ViewBuilder private func content(_ list: [MuscleProgress.Session], _ metric: MuscleProgress.Metric) -> some View {
        MuscleStatRow(items: stats(list, metric))
        if list.count >= 2 {
            Text(chartTitle(metric)).font(.footnote).foregroundStyle(pal.muted)
            let suffix = " " + unit(metric)
            MuscleChart(lines: [MuscleChart.Line(label: "Valor", color: pal.accent, points: points(list, metric))], height: 220, format: { Num.text($0) + suffix })
        } else {
            EmptyNote("Hacen falta 2 o más sesiones para ver la gráfica.")
        }
        Text("Últimas sesiones").font(.headline)
        VStack(spacing: 0) {
            ForEach(Array(list.suffix(8).reversed())) { s in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(Dates.weekDayMonth(s.date)).font(.footnote).foregroundStyle(pal.muted).frame(width: 84, alignment: .leading)
                    Text(s.block.sets.map { set($0, metric) }.joined(separator: " · ")).font(.subheadline.monospacedDigit())
                        .frame(maxWidth: .infinity, alignment: .trailing).multilineTextAlignment(.trailing)
                }
                .padding(.vertical, 9)
                .overlay(alignment: .bottom) { Rectangle().fill(pal.line).frame(height: 1) }
            }
        }
    }
    private func points(_ list: [MuscleProgress.Session], _ m: MuscleProgress.Metric) -> [MuscleProgress.Point] {
        let u = store.units
        return list.map { s -> MuscleProgress.Point in
            let v: Double = s.value(m)
            return MuscleProgress.Point(date: s.date, value: m == .weight ? u.display(v) : v)
        }
    }
    private func unit(_ m: MuscleProgress.Metric) -> String { 
        switch m { case .weight: return store.units.label; case .reps: return "reps"; case .time: return "s"; case .cardio: return "min" }
    }
    private func chartTitle(_ m: MuscleProgress.Metric) -> String {
        switch m {
        case .weight: return "Récord estimado (1RM) por sesión, \(store.units.label)"
        case .reps: return "Repeticiones de tu mejor serie"
        case .time: return "Segundos de tu mejor serie"
        case .cardio: return "Minutos por sesión"
        }
    }
    private func stats(_ list: [MuscleProgress.Session], _ m: MuscleProgress.Metric) -> [MuscleStatRow.Item] {
        typealias Item = MuscleStatRow.Item
        let u = store.units
        let values: [Double] = list.map { $0.value(m) }
        let best: Double = values.max() ?? 0
        guard m == .weight else {
            let sets: Int = list.map(\.block.workSets.count).reduce(0, +)
            let last = m == .cardio ? Item("En total", Num.grouped(values.reduce(0, +)) + " min") : Item("Series", String(sets))
            return [Item("Lo mejor", Num.text(best) + " " + unit(m)), Item("Sesiones", String(list.count)), last]
        }
        var top = SetRecord()
        for s in list.flatMap(\.block.workSets) where s.w > top.w { top = s }
        let volume: Double = u.display(list.map(\.volume).reduce(0, +)) / 1000
        return [Item("Récord estimado", u.full(best)), Item("Mejor serie", "\(u.full(top.w)) × \(top.reps)"),
                Item("Volumen total", Num.text(volume) + (u.isLb ? " mil lb" : " t"))]
    }
    private func set(_ s: SetRecord, _ m: MuscleProgress.Metric) -> String {
        switch m {
        case .weight: return "\(store.units.text(s.w))×\(s.reps)"
        case .reps: return "\(s.reps)"
        case .time: return "\(s.durationSec ?? 0) s"
        case .cardio: return "\(Int((Double(s.durationSec ?? 0) / 60).rounded())) min"
        }
    }
}

// ---------- Medidas ----------
private struct MuscleMeasuresView: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    let zone: GeneralZone
    @State private var editing = false
    @State private var date = Date()
    @State private var values: [String: Double] = [:]

    // La cintura va con el abdomen: también hace falta para el % de grasa.
    private var keys: [String] { zone.id == "abdomen" ? ["abdomen", "waist"] : zone.measure }
    private static let labels = [
        "neck": "Cuello", "shoulders": "Hombros", "chest": "Pecho", "abdomen": "Abdomen", "waist": "Cintura", "hips": "Cadera",
        "biceps_l": "Bíceps izq.", "biceps_r": "Bíceps der.", "forearm_l": "Antebrazo izq.", "forearm_r": "Antebrazo der.",
        "thigh_l": "Muslo izq.", "thigh_r": "Muslo der.", "calf_l": "Pantorrilla izq.", "calf_r": "Pantorrilla der.",
    ]
    private func label(_ k: String) -> String { Self.labels[k] ?? k }
    private func last(_ k: String) -> Double? { store.db.measurements.last { $0.values[k] != nil }?.values[k] }
    private var saved: GymTrackCore.Measurement? { store.db.measurements.first { $0.date == Dates.iso(date) } }

    var body: some View {
        let known = known
        if known.isEmpty { Text("Sin medidas registradas").font(.subheadline).foregroundStyle(pal.muted) } else { MuscleStatRow(items: known) }
        if editing { form } else { Button("Registrar medida") { start() }.buttonStyle(.secondary) }
        let lines = lines
        if lines.isEmpty { EmptyNote("Registrá la medida 2 o más veces para ver la evolución.") }
        else { MuscleChart(lines: lines, height: 230, format: { Num.text($0) + " cm" }) }
    }
    private var known: [MuscleStatRow.Item] {
        keys.compactMap { k -> MuscleStatRow.Item? in
            guard let v = last(k) else { return nil }
            return MuscleStatRow.Item(label(k), Num.text(v) + " cm")
        }
    }
    private var lines: [MuscleChart.Line] {
        let colors = [pal.accent, pal.orange]
        return keys.enumerated().compactMap { i, k -> MuscleChart.Line? in
            let p: [MuscleProgress.Point] = store.db.measurements.compactMap { m -> MuscleProgress.Point? in
                guard let v = m.values[k], let d = Dates.day(m.date) else { return nil }
                return MuscleProgress.Point(date: d, value: v)
            }
            return p.count >= 2 ? MuscleChart.Line(label: label(k), color: colors[i % 2], points: p) : nil
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            DatePicker("Fecha", selection: $date, in: ...Date(), displayedComponents: .date).font(.subheadline)
            ForEach(keys, id: \.self) { k in
                HStack {
                    Text(label(k)).font(.subheadline)
                    Spacer()
                    NumberField(placeholder: last(k).map { Num.text($0) } ?? "cm", value: field(k), width: 110)
                    Text("cm").font(.subheadline).foregroundStyle(pal.muted)
                }
            }
            HStack(spacing: 10) {
                Button("Cancelar") { Keyboard.close(); editing = false }.buttonStyle(.secondary)
                Button("Guardar", action: save).buttonStyle(.primary).disabled(!changed)
            }
        }
        .padding(12).background(pal.panel2.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
        .onChange(of: date) { _, _ in fill() }
    }
    private func field(_ k: String) -> Binding<Double?> { Binding(get: { values[k] }, set: { values[k] = $0 }) }
    private var before: [String: Double] { (saved?.values ?? [:]).filter { keys.contains($0.key) } }
    private var clean: [String: Double] { values.filter { $0.value > 0 } }
    private var changed: Bool { !clean.isEmpty && clean != before }
    private func start() { date = Date(); fill(); editing = true }
    private func fill() { values = before }
    // Solo cambia estas medidas; las demás de ese día quedan como estaban.
    private func save() {
        Keyboard.close()
        var all = saved?.values ?? [:]
        for k in keys { all[k] = clean[k] }
        store.saveMeasurement(date: Dates.iso(date), values: all, notes: saved?.notes ?? "")
        editing = false
        Haptics.success()
        Router.shared.say("Medida guardada")
    }
}
