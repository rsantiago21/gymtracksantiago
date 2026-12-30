// Línea en el tiempo, una o dos series. Al tocarla o arrastrar el dedo se ve
// el valor y la fecha del punto más cercano.
import Charts
import GymTrackCore
import SwiftUI

struct MuscleChart: View {
    struct Line: Identifiable { let label: String, color: Color, points: [MuscleProgress.Point]; var id: String { label } }
    @Environment(\.pal) private var pal
    let lines: [Line]
    var height: CGFloat = 210
    var format: (Double) -> String = { Num.text($0) }
    @State private var picked: Date?

    private var near: [(line: Line, point: MuscleProgress.Point)] {
        guard let picked else { return [] }
        return lines.compactMap { l in
            l.points.min { abs($0.date.timeIntervalSince(picked)) < abs($1.date.timeIntervalSince(picked)) }.map { (l, $0) }
        }
    }
    private var range: ClosedRange<Double> {
        let v = lines.flatMap { $0.points.map(\.value) }
        let lo = v.min() ?? 0, hi = v.max() ?? 1, pad = max((hi - lo) * 0.18, 0.5)
        return max(0, lo - pad)...(hi + pad)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header.frame(height: 20)
            chart
        }
    }
    @ViewBuilder private var header: some View {
        if let first = near.first {
            HStack(spacing: 10) {
                Text(Dates.long(first.point.date)).foregroundStyle(pal.muted)
                ForEach(near, id: \.line.id) { n in Text(format(n.point.value)).bold().foregroundStyle(n.line.color) }
            }
            .font(.footnote.monospacedDigit())
        } else if lines.count > 1 {
            HStack(spacing: 14) {
                ForEach(lines) { l in
                    HStack(spacing: 5) { Circle().fill(l.color).frame(width: 9, height: 9); Text(l.label) }
                }
            }
            .font(.footnote.weight(.semibold))
        } else if let p = lines.first?.points.last {
            Text("Último: \(format(p.value))").font(.footnote.monospacedDigit()).foregroundStyle(pal.muted)
        }
    }
    private var chart: some View {
        let dots = (lines.map(\.points.count).max() ?? 0) <= 24
        return Chart {
            ForEach(lines) { l in
                ForEach(l.points) { p in
                    LineMark(x: .value("Fecha", p.date), y: .value(l.label, p.value), series: .value("Serie", l.label))
                        .foregroundStyle(l.color).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    if dots { PointMark(x: .value("Fecha", p.date), y: .value(l.label, p.value)).foregroundStyle(l.color).symbolSize(32) }
                }
            }
            if let p = near.first?.point {
                RuleMark(x: .value("Fecha", p.date)).foregroundStyle(pal.muted.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(near, id: \.line.id) { n in
                PointMark(x: .value("Fecha", n.point.date), y: .value(n.line.label, n.point.value)).foregroundStyle(n.line.color).symbolSize(90)
            }
        }
        .chartYScale(domain: range)
        .chartXSelection(value: $picked)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisGridLine().foregroundStyle(pal.line)
                AxisValueLabel { if let d = v.as(Date.self) { Text(dayMonth(d)).foregroundStyle(pal.muted) } }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine().foregroundStyle(pal.line)
                AxisValueLabel { if let y = v.as(Double.self) { Text(y >= 1000 ? Num.grouped(y) : Num.text(y)).foregroundStyle(pal.muted) } }
            }
        }
        .chartLegend(.hidden)
        .frame(height: height)
    }
    private func dayMonth(_ d: Date) -> String {
        let c = Dates.calendar.dateComponents([.day, .month], from: d)
        return "\(c.day ?? 0)/\(c.month ?? 0)"
    }
}
