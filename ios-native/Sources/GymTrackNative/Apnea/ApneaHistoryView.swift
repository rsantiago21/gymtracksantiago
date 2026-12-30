// Historial de Apnea, y lo que otras secciones muestran: la tarjeta de hoy
// (Entrenar) y los récords con su gráfica (Progreso).
import Charts
import GymTrackCore
import SwiftUI

struct ApneaHistory: View {
    @Environment(\.pal) private var pal
    var body: some View {
        ApneaPageFrame(title: "Historial") {
            ApneaHistoryList()
            Button {
                Store.shared.setSettings { $0["progressMode"] = "apnea" }
                Router.shared.full = nil
                Router.shared.go(.progreso, panel: true)
            } label: {
                Label("Ver gráficas en Progreso", systemImage: "chart.line.uptrend.xyaxis")
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(pal.accent).frame(minHeight: 44)
        }
    }
}

struct ApneaHistoryItem: Identifiable {
    let id: String, date: Date?, symbol: String, title: String, detail: String, tag: String?

    static func all(_ d: ApneaData) -> [ApneaHistoryItem] {
        let records = d.records.map { r in
            ApneaHistoryItem(id: r.id, date: r.date, symbol: "trophy", title: "Récord \(Apnea.time(r.sec))",
                             detail: r.manual ? "anotado a mano" : r.contraction.map { "1.ª contracción \(Apnea.time($0))" } ?? "prueba de récord", tag: nil)
        }
        let tables = d.sessions.map { s in
            ApneaHistoryItem(id: s.id, date: s.date, symbol: "lungs", title: "\(s.table?.label ?? "Tabla") · \(s.fullRounds)/\(s.rounds.count)",
                             detail: "apnea más larga \(Apnea.time(s.longest)) · récord \(Apnea.time(s.record))", tag: s.completed ? "completa" : nil)
        }
        return (records + tables).sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }
}

struct ApneaHistoryList: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = ApneaStore.shared
    var limit: Int?
    @State private var items: [ApneaHistoryItem] = []
    @State private var all = false
    @State private var deleting: ApneaHistoryItem?

    var body: some View {
        LazyVStack(spacing: 0) {
            if items.isEmpty { EmptyNote("Todavía no hay sesiones.") }
            ForEach(shown) { it in
                row(it)
                Divider().overlay(pal.line)
            }
            if shown.count < items.count {
                Button("Ver todo (\(items.count))") { all = true }.buttonStyle(.secondary).padding(.top, 12)
            }
        }
        .onAppear { items = ApneaHistoryItem.all(store.data) }
        .onChange(of: store.data) { _, d in items = ApneaHistoryItem.all(d) }
        .alert("¿Borrar este registro de apnea?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { it in
            Button("Borrar", role: .destructive) { store.update { $0.remove([it.id]) } }
            Button("Cancelar", role: .cancel) {}
        } message: { Text($0.title) }
    }
    private var shown: [ApneaHistoryItem] { limit.map { all ? items : Array(items.prefix($0)) } ?? items }

    private func row(_ it: ApneaHistoryItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: it.symbol).foregroundStyle(pal.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(it.title).font(.subheadline.bold().monospacedDigit())
                    if let t = it.tag {
                        Text(t).font(.caption2.bold()).foregroundStyle(pal.accent).padding(.horizontal, 7).padding(.vertical, 2)
                            .background(pal.accent.opacity(0.15), in: Capsule())
                    }
                }
                Text("\(it.date.map(Dates.long) ?? "") · \(it.detail)").font(.caption).foregroundStyle(pal.muted)
            }
            Spacer(minLength: 4)
            Button { deleting = it } label: {
                Image(systemName: "trash").font(.footnote).foregroundStyle(pal.muted).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Borrar \(it.title)")
        }
        .padding(.vertical, 8)
    }
}

// Tarjeta para Entrenar: la tabla de hoy o la próxima. Sin récord o sin días
// elegidos no se ve. Tocarla solo abre la vista previa.
struct ApneaTodayCard: View {
    @Environment(\.pal) private var pal
    @Environment(\.scenePhase) private var phase           // al volver otro día se pone al día
    @ObservedObject private var store = ApneaStore.shared
    @ObservedObject private var runner = ApneaRunner.shared
    var body: some View {
        if let run = runner.run {
            card("Sesión en curso", run.title) { store.open() }
        } else if let t = ApneaToday(store.data) {
            card(t.title, t.sub, done: t.state == .done) { store.open(t.state == .done ? .tables : .preview(t.type)) }
        }
    }
    private func card(_ title: String, _ sub: String, done: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: done ? "checkmark.circle.fill" : "lungs").font(.title2).foregroundStyle(pal.accent).frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("APNEA").font(.caption2.bold()).tracking(0.8).foregroundStyle(pal.muted)
                    Text(title).font(.headline).multilineTextAlignment(.leading)
                    Text(sub).font(.footnote.monospacedDigit()).foregroundStyle(pal.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(pal.muted)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(pal.panel.opacity(0.86), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(pal.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// Progreso › Apnea.
struct ApneaProgressView: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = ApneaStore.shared
    @State private var info = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { store.open() } label: { Label("Entrenar apnea", systemImage: "lungs") }.buttonStyle(.primary)
            stats
            SectionTitle("Récord en el tiempo")
            if store.data.records.count >= 2 {
                Card { ApneaRecordChart(records: store.data.records) }
            } else {
                EmptyNote(store.data.records.isEmpty ? "Hacé la prueba de récord para empezar." : "Con dos pruebas o más vas a ver la gráfica.")
            }
            SectionTitle("Historial de apnea")
            ApneaHistoryList(limit: 12)
            Button { info = true } label: { Label("Seguridad y tablas", systemImage: "info.circle") }
                .font(.subheadline.weight(.semibold)).foregroundStyle(pal.accent).frame(maxWidth: .infinity, minHeight: 44)
        }
        .sheet(isPresented: $info) { ApneaInfoSheet() }
    }
    private var stats: some View {
        let d = store.data, since = Date().addingTimeInterval(-30 * 86400)
        let recent = d.sessions.filter { ($0.date ?? .distantPast) >= since }
        let co2 = recent.filter { $0.table == .co2 }.count, o2 = recent.filter { $0.table == .o2 }.count
        let contraction = d.records.last { $0.contraction != nil }?.contraction
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                Card { StatCell(label: "Récord actual", value: store.current.map { Apnea.time($0.sec) } ?? "—", sub: "el que usan tus tablas") }
                Card { StatCell(label: "Mejor de siempre", value: store.best.map { Apnea.time($0.sec) } ?? "—", sub: store.best?.date.map(Dates.long) ?? "sin pruebas") }
            }
            HStack(spacing: 10) {
                Card { StatCell(label: "Tablas (30 días)", value: "\(recent.count)", sub: "\(co2) CO2 · \(o2) O2") }
                Card { StatCell(label: "1.ª contracción", value: contraction.map { Apnea.time($0) } ?? "—", sub: "última que marcaste") }
            }
        }
    }
}

// Récord de cada prueba y, punteada, la primera contracción. Al pasar el dedo
// se ve el valor de ese día.
struct ApneaRecordChart: View {
    @Environment(\.pal) private var pal
    private struct Point: Identifiable { let id: String; let date: Date; let sec: Double; let contraction: Double? }
    private let points: [Point]
    @State private var picked: Date?

    init(records: [ApneaRecord]) {
        points = records.compactMap { r in r.date.map { Point(id: r.id, date: $0, sec: r.sec, contraction: r.contraction) } }
    }
    private var marked: [Point] { points.filter { $0.contraction != nil } }
    private var selected: Point? {
        guard let picked else { return nil }
        return points.min { abs($0.date.timeIntervalSince(picked)) < abs($1.date.timeIntervalSince(picked)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            chart.frame(height: 210)
            if marked.count >= 2 { legend }
        }
    }
    private var header: some View {
        let p = selected ?? points.last
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(p.map { Apnea.time($0.sec) } ?? "—").font(.title2.weight(.heavy).monospacedDigit())
            Text(p.map { Dates.long($0.date) } ?? "").font(.footnote).foregroundStyle(pal.muted)
            Spacer(minLength: 4)
            if let c = p?.contraction { Text("contracción \(Apnea.time(c))").font(.footnote.monospacedDigit()).foregroundStyle(pal.muted) }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }
    private var chart: some View {
        Chart {
            ForEach(points) { p in
                LineMark(x: .value("Fecha", p.date), y: .value("Récord", p.sec), series: .value("Serie", "Récord"))
                    .foregroundStyle(pal.accent).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("Fecha", p.date), y: .value("Récord", p.sec))
                    .foregroundStyle(pal.accent).symbolSize(points.count > 30 ? 14 : 60)
            }
            if marked.count >= 2 {
                ForEach(marked) { p in
                    LineMark(x: .value("Fecha", p.date), y: .value("Contracción", p.contraction ?? 0), series: .value("Serie", "Contracción"))
                        .foregroundStyle(pal.muted).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 5]))
                }
            }
            if let s = selected {
                RuleMark(x: .value("Fecha", s.date)).foregroundStyle(pal.text.opacity(0.35)).lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartXSelection(value: $picked)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisGridLine().foregroundStyle(pal.line)
                AxisValueLabel { Text(Apnea.time(v.as(Double.self) ?? 0)).font(.caption2.monospacedDigit()).foregroundStyle(pal.muted) }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisValueLabel { Text(v.as(Date.self).map(Dates.short) ?? "").font(.caption2).foregroundStyle(pal.muted) }
            }
        }
    }
    private var legend: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) { Capsule().fill(pal.accent).frame(width: 16, height: 3); Text("Récord") }
            HStack(spacing: 6) {
                HStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in Circle().fill(pal.muted).frame(width: 3, height: 3) } }
                Text("1.ª contracción")
            }
        }
        .font(.caption).foregroundStyle(pal.muted)
    }
}
