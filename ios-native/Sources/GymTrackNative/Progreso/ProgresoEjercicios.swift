// Progreso → Ejercicios: músculos de la semana, récords y el progreso de cada
// músculo y ejercicio (js/features/progress/records.js y body/zone-modal.js).
import GymTrackCore
import SwiftUI

struct ProgresoEjercicios: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            MusculosSemana()
            RecordsCard()
        }
    }
}

// Lo mismo que se pinta en la silueta, en lista.
private struct MusculosSemana: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    var body: some View {
        let top = Heat.top(BodyData.shared.weekSets, limit: 6, minShare: 0)
        Card {
            SectionTitle("Músculos", note: "series · 7 días")
            if top.isEmpty { EmptyNote("Todavía no entrenaste estos 7 días. Tocá un músculo en la silueta para ver sus ejercicios.") }
            ForEach(top) { t in
                Button { ProgresoNav.shared.sheet = .musculo(t.zone) } label: {
                    HStack(spacing: 10) {
                        Text(t.label).font(.subheadline.weight(.semibold)).frame(width: 118, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
                        Bar(value: t.heat, color: pal.heatColor(t.heat))
                        Text(Heat.setsText(t.sets)).font(.footnote.monospacedDigit()).foregroundStyle(pal.muted).frame(width: 76, alignment: .trailing)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct RecordsCard: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    @State private var query = ""
    @State private var all = false
    private let show = 8

    var body: some View {
        let book = ProgresoData.shared.records
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        let found = searching ? book.search(query, name: name) : book.entries
        let shown = searching || all ? found : Array(found.prefix(show))
        Card {
            Label("Mis récords", systemImage: "trophy").font(.title3.bold())
            if book.entries.count > show {
                TextField("Buscar ejercicio", text: $query).autocorrectionDisabled().submitLabel(.search).box()
            }
            if book.entries.isEmpty {
                EmptyNote("Cuando guardes entrenos con peso y reps, aquí verás tu mejor marca de cada ejercicio.")
            } else if found.isEmpty {
                EmptyNote("Ningún ejercicio con ese nombre.")
            }
            LazyVStack(spacing: 0) {
                ForEach(shown) { r in
                    row(r)
                    if r.id != shown.last?.id { Divider().overlay(pal.line) }
                }
            }
            if !searching && !all && found.count > show {
                Button("Ver los \(found.count)") { all = true }.buttonStyle(.secondary)
            }
        }
    }
    private func exercise(_ r: RecordBook.Entry) -> Exercise? { r.exerciseId.flatMap { store.index.byId[$0] } ?? store.index.find(r.name) }
    private func name(_ r: RecordBook.Entry) -> String { exercise(r).map { store.name($0) } ?? r.name }
    @ViewBuilder private func row(_ r: RecordBook.Entry) -> some View {
        if let ex = exercise(r) {
            Button { ProgresoNav.shared.sheet = .ejercicio(ex.id) } label: { content(r, more: true) }
                .buttonStyle(.plain).accessibilityHint("Ver su progreso")
        } else { content(r, more: false) }
    }
    private func content(_ r: RecordBook.Entry, more: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(name(r)).font(.subheadline.bold()).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text(Dates.long(r.lastDate)).font(.caption).foregroundStyle(pal.muted)
                if more { Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(pal.muted) }
            }
            HStack(alignment: .top, spacing: 8) {
                if r.heaviest.w > 0 { cell("Más peso", text(r.heaviest)) }
                cell("Más reps", text(r.mostReps))
                if let b = r.best1rm { cell("1RM est.", store.units.full(b.e1rm)) }
            }
        }
        .padding(.vertical, 10).contentShape(Rectangle())
    }
    private func cell(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption2).foregroundStyle(pal.muted)
            Text(value).font(.footnote.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func text(_ m: RecordBook.Mark) -> String { m.w > 0 ? "\(store.units.full(m.w)) × \(m.reps)" : "\(m.reps) reps" }
}

// Un músculo: lo de 30 días, el volumen por entreno y sus ejercicios.
struct MusculoProgresoSheet: View {
    let zone: String
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    @State private var data: ZoneProgress?
    @State private var picked: Exercise?

    var body: some View {
        SheetPage(title) {
            if let d = data {
                if d.rows.isEmpty { EmptyNote("No hay ejercicios registrados para esta zona todavía.") } else { content(d) }
            }
        }
        .task(id: store.version) { data = ZoneProgress(zones: ZoneProgress.family(zone), db: store.db) }
        .sheet(item: $picked) { EjercicioProgresoSheet(exerciseId: $0.id) }
    }
    private var title: String { zone.hasPrefix("chest") ? "Pecho" : Zones.label(zone) }

    @ViewBuilder private func content(_ d: ZoneProgress) -> some View {
        let u = store.units
        Card {
            HStack(alignment: .top) {
                StatCell(label: "Series (30 días)", value: "\(d.sets30)")
                StatCell(label: "Volumen (30 días)", value: "\(Num.grouped(u.display(d.volume30))) \(u.label)")
                StatCell(label: "1RM estimado", value: d.best1RM30 > 0 ? u.full(d.best1RM30) : "—")
            }
        }
        Card {
            SectionTitle("Volumen por entreno", note: u.label)
            TrendChart(lines: [TrendLine(id: "Volumen", points: d.volumeByDay.map { TrendPoint(date: $0.date, value: u.display($0.value)) }, color: pal.accent)],
                       empty: "Registrá más sesiones para ver la evolución.", format: { Num.grouped($0) })
        }
        SectionTitle("Ejercicios")
        Card(padding: 4) {
            ForEach(d.rows) { r in
                Button { picked = r.exercise } label: { row(r) }.buttonStyle(.plain)
                if r.id != d.rows.last?.id { Divider().overlay(pal.line) }
            }
        }
    }
    private func row(_ r: ZoneProgress.Row) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.name(r.exercise)).font(.subheadline.bold()).multilineTextAlignment(.leading)
                Text("\(r.sessions) \(r.sessions == 1 ? "sesión" : "sesiones")\(r.volume > 0 ? " · \(Num.grouped(store.units.display(r.volume))) \(store.units.label)" : "")")
                    .font(.caption).foregroundStyle(pal.muted)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(pal.muted)
        }
        .padding(.horizontal, 10).frame(minHeight: 52).contentShape(Rectangle())
    }
}

// Un ejercicio: marcas, gráfica y últimas sesiones.
struct EjercicioProgresoSheet: View {
    let exerciseId: Int
    @ObservedObject private var store = Store.shared
    @Environment(\.pal) private var pal
    @State private var data: ExerciseProgress?

    var body: some View {
        SheetPage(store.index.byId[exerciseId].map { store.name($0) } ?? "Ejercicio") {
            if let d = data {
                if d.sessions.isEmpty { EmptyNote("Sin sesiones registradas.") } else {
                    Card { HStack(alignment: .top) { stats(d) } }
                    Card {
                        SectionTitle(chartTitle(d.metric))
                        TrendChart(lines: [TrendLine(id: chartTitle(d.metric), points: d.points(store.units), color: pal.accent)], height: 240,
                                   empty: "Necesitás 2 o más sesiones para ver la gráfica.", format: { format($0, d.metric) })
                    }
                    SectionTitle("Últimas sesiones", note: "\(d.sessions.count) en total")
                    Card { sessions(d) }
                }
            }
        }
        .task(id: store.version) { data = store.index.byId[exerciseId].map { ExerciseProgress($0, store.db.workouts) } }
    }
    @ViewBuilder private func stats(_ d: ExerciseProgress) -> some View {
        let u = store.units
        switch d.metric {
        case .weight:
            StatCell(label: "1RM estimado", value: u.full(d.best1RM))
            StatCell(label: "Mejor serie", value: d.bestSet.map { "\(u.full($0.w)) × \($0.reps)" } ?? "—")
            StatCell(label: "Volumen total", value: u.display(d.volume) >= 1000 ? "\(Num.text(u.display(d.volume) / 1000)) \(u.isLb ? "mil lb" : "t")" : u.full(d.volume))
        case .reps:
            StatCell(label: "Más reps", value: "\(d.bestReps)")
            StatCell(label: "Sesiones", value: "\(d.sessions.count)")
        case .time:
            StatCell(label: "Mejor tiempo", value: "\(d.bestSeconds) s")
            StatCell(label: "Sesiones", value: "\(d.sessions.count)")
        case .cardio:
            StatCell(label: "Tiempo total", value: "\(Num.grouped(d.totalMinutes)) min")
            StatCell(label: "Sesiones", value: "\(d.sessions.count)")
        }
    }
    private func chartTitle(_ m: ExerciseProgress.Metric) -> String {
        switch m {
        case .weight: return "1RM estimado"
        case .reps: return "Más reps por sesión"
        case .time: return "Mejor tiempo por sesión"
        case .cardio: return "Minutos por sesión"
        }
    }
    private func format(_ v: Double, _ m: ExerciseProgress.Metric) -> String {
        switch m {
        case .weight: return Num.text(v)
        case .reps: return Num.text(v, max: 0)
        case .time: return "\(Num.text(v, max: 0)) s"
        case .cardio: return "\(Num.text(v, max: 0)) min"
        }
    }
    private func sessions(_ d: ExerciseProgress) -> some View {
        let last = Array(d.sessions.reversed().prefix(8))
        return ForEach(last) { s in
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(Dates.short(s.date)).font(.footnote.monospacedDigit()).foregroundStyle(pal.muted)
                Text(s.block.sets.map { d.setText($0, store.units) }.joined(separator: " · "))
                    .font(.footnote.weight(.semibold).monospacedDigit()).multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.vertical, 4)
            if s.id != last.last?.id { Divider().overlay(pal.line) }
        }
    }
}
