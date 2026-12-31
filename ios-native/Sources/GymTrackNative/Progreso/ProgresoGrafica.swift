// Gráfica de línea con Swift Charts: elegir el rango y tocar para leer un valor.
import Charts
import GymTrackCore
import SwiftUI

struct TrendLine: Identifiable {
    let id: String                         // nombre de la línea
    let points: [TrendPoint]
    let color: Color
}

struct TrendChart: View {
    @Environment(\.pal) private var pal
    let lines: [TrendLine]
    var target: Double?
    var targetText = ""
    var height: CGFloat = 220
    var empty = "Registrá 2 o más veces para ver la tendencia."
    var format: (Double) -> String = { Num.text($0) }
    @State private var days = 0            // 0 = todo
    @State private var picked: Date?

    private static let ranges: [(Int, String)] = [(30, "1 mes"), (90, "3 meses"), (365, "1 año"), (0, "Todo")]
    private var shown: [TrendLine] {
        lines.map { TrendLine(id: $0.id, points: ProgressStats.recent($0.points, days: days), color: $0.color) }.filter { !$0.points.isEmpty }
    }
    // Solo los rangos que cambian algo.
    private var ranges: [(Int, String)] {
        let first = lines.compactMap { $0.points.first?.date }.min() ?? Date()
        let age = Dates.daysBetween(first, Date())
        return Self.ranges.filter { $0.0 == 0 || $0.0 < age }
    }

    var body: some View {
        let shown = shown
        VStack(alignment: .leading, spacing: 10) {
            if ranges.count > 1 { Segments(options: ranges, selection: $days).onChange(of: days) { _, _ in picked = nil } }
            if lines.count > 1 { legend(shown) }
            if shown.contains(where: { $0.points.count > 1 }) {
                TrendPlot(lines: shown, target: target, targetText: targetText, format: format, picked: $picked).frame(height: height)
            } else {
                EmptyNote(days > 0 && lines.contains { $0.points.count > 1 } ? "Sin suficientes registros en este rango." : empty)
            }
        }
    }
    private func legend(_ l: [TrendLine]) -> some View {
        HStack(spacing: 14) {
            ForEach(l) { x in
                HStack(spacing: 6) { Circle().fill(x.color).frame(width: 9, height: 9); Text(x.id).font(.footnote).foregroundStyle(pal.muted) }
            }
        }
    }
}

private struct TrendPlot: View {
    @Environment(\.pal) private var pal
    let lines: [TrendLine]
    let target: Double?
    let targetText: String
    let format: (Double) -> String
    @Binding var picked: Date?

    private var bounds: ClosedRange<Double> {
        let v = lines.flatMap(\.points).map(\.value) + (target.map { [$0] } ?? [])
        let lo = v.min() ?? 0, hi = v.max() ?? 1, pad = max((hi - lo) * 0.2, 0.5)
        return (lo - pad)...(hi + pad)
    }
    private var dates: [Date] { lines.flatMap(\.points).map(\.date) }
    // El punto más cercano al dedo.
    private var nearest: Date? {
        guard let p = picked else { return nil }
        return dates.min { abs($0.timeIntervalSince(p)) < abs($1.timeIntervalSince(p)) }
    }

    var body: some View {
        let few = (lines.map(\.points.count).max() ?? 0) <= 24
        Chart {
            if let t = target { targetMark(t) }
            ForEach(lines) { l in lineMarks(l, dots: few) }
            if let d = nearest { selection(d) }
        }
        .chartYScale(domain: bounds)
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { v in xMark(v) } }
        .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in yMark(v) } }
        .chartXSelection(value: $picked)
        // Un toque muestra el valor; arrastrar de lado lo recorre. Hacia arriba o abajo sigue bajando la pantalla.
        .chartGesture { chart in
            SpatialTapGesture().onEnded { chart.selectXValue(at: $0.location.x) }
                .exclusively(before: DragGesture(minimumDistance: 14).onChanged { v in
                    if abs(v.translation.width) > abs(v.translation.height) { chart.selectXValue(at: v.location.x) }
                })
        }
        .accessibilityLabel(summary)
    }

    @ChartContentBuilder private func lineMarks(_ l: TrendLine, dots: Bool) -> some ChartContent {
        ForEach(l.points) { p in
            LineMark(x: .value("Fecha", p.date), y: .value("Valor", p.value), series: .value("Serie", l.id))
                .foregroundStyle(l.color)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        if dots {
            ForEach(l.points) { p in
                PointMark(x: .value("Fecha", p.date), y: .value("Valor", p.value)).foregroundStyle(l.color).symbolSize(28)
            }
        }
        if let last = l.points.last {
            // Si viene bajando, el número va debajo para no tapar la línea.
            let falling = l.points.count > 1 && l.points[l.points.count - 2].value > last.value
            PointMark(x: .value("Fecha", last.date), y: .value("Valor", last.value))
                .foregroundStyle(l.color).symbolSize(60)
                .annotation(position: falling ? .bottom : .top, spacing: 5, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                    if picked == nil { Text(format(last.value)).font(.caption.bold().monospacedDigit()).foregroundStyle(pal.text) }
                }
        }
    }
    @ChartContentBuilder private func targetMark(_ t: Double) -> some ChartContent {
        RuleMark(y: .value("Meta", t))
            .foregroundStyle(pal.muted.opacity(0.7))
            .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 5]))
            .annotation(position: .top, alignment: .leading, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                Text(targetText).font(.caption2.weight(.semibold)).foregroundStyle(pal.muted)
            }
    }
    @ChartContentBuilder private func selection(_ d: Date) -> some ChartContent {
        RuleMark(x: .value("Fecha", d))
            .foregroundStyle(pal.muted.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
            .annotation(position: .top, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) { bubble(d) }
        ForEach(lines.filter { l in l.points.contains { $0.date == d } }) { l in
            if let p = l.points.first(where: { $0.date == d }) {
                PointMark(x: .value("Fecha", p.date), y: .value("Valor", p.value)).foregroundStyle(l.color).symbolSize(90)
            }
        }
    }
    private func bubble(_ d: Date) -> some View {
        VStack(spacing: 1) {
            ForEach(lines) { l in
                if let p = l.points.first(where: { $0.date == d }) {
                    HStack(spacing: 5) {
                        if lines.count > 1 { Circle().fill(l.color).frame(width: 7, height: 7) }
                        Text(format(p.value)).font(.subheadline.bold().monospacedDigit())
                    }
                }
            }
            Text(Dates.long(d)).font(.caption2).foregroundStyle(pal.muted)
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(pal.panel, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(pal.line, lineWidth: 1))
    }
    private func xMark(_ v: AxisValue) -> some AxisMark {
        AxisValueLabel {
            if let d = v.as(Date.self) { Text(Dates.short(d)).font(.caption2).foregroundStyle(pal.muted) }
        }
    }
    @AxisMarkBuilder private func yMark(_ v: AxisValue) -> some AxisMark {
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6)).foregroundStyle(pal.line)
        AxisValueLabel {
            if let x = v.as(Double.self) { Text(format(x)).font(.caption2.monospacedDigit()).foregroundStyle(pal.muted) }
        }
    }
    private var summary: String {
        lines.map { l in
            guard let a = l.points.first, let b = l.points.last else { return l.id }
            return "\(l.id): de \(format(a.value)) el \(Dates.long(a.date)) a \(format(b.value)) el \(Dates.long(b.date))"
        }.joined(separator: ". ")
    }
}
