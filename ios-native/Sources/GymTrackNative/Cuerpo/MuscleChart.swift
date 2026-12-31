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
        func far(_ p: MuscleProgress.Point) -> Double { abs(p.date.timeIntervalSince(picked)) }
        var out: [(line: Line, point: MuscleProgress.Point)] = []
        for l in lines { if let p = l.points.min(by: { far($0) < far($1) }) { out.append((line: l, point: p)) } }
        return out
    }
    private var range: ClosedRange<Double> {
        let v: [Double] = lines.flatMap { $0.points.map(\.value) }
        let lo: Double = v.min() ?? 0, hi: Double = v.max() ?? 1
        let pad: Double = max((hi - lo) * 0.18, 0.5)
        let bottom: Double = max(0, lo - pad), top: Double = hi + pad
        return bottom...top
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
        Chart {
            ForEach(lines) { l in marks(l) }
            if let p = near.first?.point {
                RuleMark(x: .value("Fecha", p.date)).foregroundStyle(pal.muted.opacity(0.5))
            }
            ForEach(near, id: \.line.id) { n in dot(n.line, n.point, 90) }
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
    // Con muchos puntos solo se dibuja la línea.
    @ChartContentBuilder private func marks(_ l: Line) -> some ChartContent {
        ForEach(l.points) { p in
            LineMark(x: .value("Fecha", p.date), y: .value("Valor", p.value), series: .value("Serie", l.label))
                .foregroundStyle(l.color)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        if l.points.count <= 24 { ForEach(l.points) { p in dot(l, p, 32) } }
    }
    private func dot(_ l: Line, _ p: MuscleProgress.Point, _ size: CGFloat) -> some ChartContent {
        PointMark(x: .value("Fecha", p.date), y: .value("Valor", p.value)).foregroundStyle(l.color).symbolSize(size)
    }
    private func dayMonth(_ d: Date) -> String {
        let c = Dates.calendar.dateComponents([.day, .month], from: d)
        return "\(c.day ?? 0)/\(c.month ?? 0)"
    }
}
