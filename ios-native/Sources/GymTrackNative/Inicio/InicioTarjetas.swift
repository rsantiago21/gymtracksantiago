// Las demás tarjetas de Inicio (dashboard.js).
import GymTrackCore
import SwiftUI

// ---------- Hoy ----------
struct InicioTodayCard: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    @ObservedObject private var training = WorkoutSession.shared

    private var routines: [Routine] {
        let today = Dates.dayKey()
        return store.db.routines.filter { r in
            (r.scheduledDay ?? "").split(separator: ",").contains { $0.trimmingCharacters(in: .whitespaces) == today }
        }
    }
    private var done: Workout? { store.db.workouts.first.flatMap { Dates.calendar.isDateInToday($0.date) ? $0 : nil } }

    var body: some View {
        Card {
            SectionTitle("Hoy", note: Dates.weekDayMonth(Date()))
            if training.isActive {
                Text("Tenés un entreno en curso.").font(.subheadline)
                button("Seguir el entreno", .entrenar)
            } else if let w = done {
                Label("Ya entrenaste: \(w.name)", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(pal.green)
                Text(doneText(w)).font(.footnote).foregroundStyle(pal.muted)
            } else if routines.isEmpty {
                Text("Sin rutina para hoy.").font(.subheadline).foregroundStyle(pal.muted)
                button("Ver mis rutinas", .rutinas)
            } else {
                ForEach(routines) { routine($0) }
                button("Ver y empezar", .entrenar)
            }
        }
    }
    private func doneText(_ w: Workout) -> String {
        let n = MuscleText.series(w.workSetCount)
        guard let m = w.durationMinutes else { return n }
        return "\(n) · \(m) min"
    }
    private func routine(_ r: Routine) -> some View {
        let names = r.exerciseIds.compactMap { store.index.byId[$0] }.map(store.name)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(r.name).font(.headline)
                Spacer()
                Text(MuscleText.exercises(names.count)).font(.footnote).foregroundStyle(pal.muted)
            }
            Text(names.joined(separator: " · ")).font(.footnote).foregroundStyle(pal.muted).lineLimit(3)
        }
    }
    private func button(_ title: String, _ section: AppSection) -> some View {
        Button(title) { Haptics.tap(); Router.shared.go(section, panel: true) }.buttonStyle(.secondary)
    }
}

// ---------- Tu semana ----------
struct InicioWeekCard: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    var body: some View {
        let s = BodyData.shared.week, since = Dates.weekDay(s.start)
        Card {
            SectionTitle("Tu semana", note: "desde el \(since)")
            if s.current.count == 0, s.previous.count == 0 {
                Text("Todavía no entrenaste esta semana.").font(.subheadline).foregroundStyle(pal.muted)
            } else {
                Text("Comparado con la semana pasada a esta altura").font(.footnote).foregroundStyle(pal.muted)
                MuscleStatRow(items: stats(s))
                note(s).font(.subheadline)
                if s.current.count > 0 { Button("Ver qué músculos trabajaste") { Router.shared.sheet = .semana }.buttonStyle(.secondary) }
            }
        }
    }
    private func stats(_ s: WeekSummary) -> [MuscleStatRow.Item] {
        let c = s.current, p = s.previous, u = store.units
        let a = delta(c.count, p.count), b = delta(c.sets, p.sets), v = percent(c.volume, p.volume)
        let volume: String = Num.grouped(u.display(c.volume)) + " " + u.label
        return [MuscleStatRow.Item("Entrenos", String(c.count), a.0, a.1), MuscleStatRow.Item("Series", String(c.sets), b.0, b.1),
                MuscleStatRow.Item("Volumen", volume, v.0, v.1)]
    }
    private func color(_ d: Int) -> Color { d > 0 ? pal.green : d < 0 ? pal.danger : pal.muted }
    private func arrow(_ d: Int) -> String { d > 0 ? "↑" : d < 0 ? "↓" : "=" }
    private func delta(_ cur: Int, _ prev: Int) -> (String, Color) {
        let d = cur - prev
        return cur == 0 && prev == 0 ? (" ", pal.muted) : ("\(arrow(d)) \(abs(d))", color(d))
    }
    private func percent(_ cur: Double, _ prev: Double) -> (String, Color) {
        if cur == 0, prev == 0 { return (" ", pal.muted) }
        if prev == 0 { return ("nuevo", pal.green) }
        let d = Int(((cur / prev - 1) * 100).rounded())
        return ("\(arrow(d)) \(abs(d))%", color(d))
    }
    private func note(_ s: WeekSummary) -> Text {
        func muted(_ s: String) -> Text { Text(verbatim: s).foregroundColor(pal.muted) }
        guard !s.records.isEmpty else {
            if s.current.count > 0 { return muted("Sin récords nuevos esta semana.") }
            return muted("Todavía no entrenaste esta semana. La pasada a esta altura llevabas \(s.previous.count).")
        }
        var t: Text = muted(s.records.count == 1 ? "Récord: " : "Récords: ")
        for (i, r) in s.records.prefix(2).enumerated() {
            let name: String = store.index.find(r.name).map(store.name) ?? r.name
            let bold: Text = Text(verbatim: name).bold()
            let mark: Text = Text(verbatim: " \(store.units.full(r.w)) × \(r.reps)")
            if i > 0 { t = t + muted(" · ") }
            t = t + bold
            t = t + mark
        }
        if s.records.count > 2 { t = t + muted(" · y \(s.records.count - 2) más") }
        return t
    }
}

// ---------- Cuatro datos ----------
struct InicioQuickCard: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    var body: some View {
        let d = BodyData.shared, goal = store.settings.weeklySessionGoal, n = d.sessionsThisWeek, last = store.db.workouts.first
        let week = Dates.lastDays(7), recent = store.db.workouts.filter { week.contains($0.date) }.count
        Card {
            Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 16) {
                GridRow {
                    StatCell(label: "Últimos 7 días", value: "\(recent)", sub: recent == 1 ? "entreno" : "entrenos")
                    StatCell(label: "Último entreno", value: last?.name ?? "—", sub: last.map { Dates.ago($0.date) } ?? "Sin registros")
                }
                GridRow {
                    StatCell(label: "Racha", value: "\(d.streak) \(d.streak == 1 ? "semana" : "semanas")", sub: "seguidas")
                    VStack(alignment: .leading, spacing: 6) {
                        StatCell(label: "Meta semanal", value: "\(n) de \(goal)", sub: n >= goal ? "¡meta cumplida!" : "sesiones", subColor: n >= goal ? pal.green : nil)
                        Bar(value: Double(n) / Double(goal), height: 6)
                    }
                }
            }
        }
    }
}

// ---------- Análisis muscular ----------
struct InicioAnalysisCard: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    @ObservedObject private var state = InicioState.shared
    var body: some View {
        let s = BodyData.shared.range(state.days)
        Card {
            SectionTitle("Análisis muscular")
            Segments(options: [(7, "7 días"), (30, "30 días"), (90, "90 días")], selection: $state.days)
            InicioRadar(labels: RangeStats.order.map { RangeStats.labels[$0] ?? "" }, current: s.radar, previous: s.previousRadar)
                .frame(height: 290)
            HStack(spacing: 18) { legend("Actual", pal.accent); legend("Anterior", pal.muted) }.frame(maxWidth: .infinity)
            Text("El borde es tu meta de series por grupo.").font(.footnote).foregroundStyle(pal.muted).frame(maxWidth: .infinity)
            Text("Series por grupo muscular").font(.headline).padding(.top, 4)
            ForEach(RangeStats.order, id: \.self) { g in row(g, s) }
        }
    }
    private func legend(_ t: String, _ c: Color) -> some View {
        HStack(spacing: 6) { Circle().fill(c).frame(width: 9, height: 9); Text(t).font(.footnote) }
    }
    private func row(_ g: String, _ s: RangeStats) -> some View {
        let v = Double(s.groups[g] ?? 0), top = max(1, Double(s.groups.values.max() ?? 0)), goal = s.goals[g] ?? 0
        let mark = CGFloat(min(1, goal / top))
        return HStack(spacing: 10) {
            Text(RangeStats.labels[g] ?? g).font(.subheadline).lineLimit(1).minimumScaleFactor(0.8).frame(width: 78, alignment: .leading)
            Bar(value: v / top, height: 10)
                .overlay {
                    // La rayita marca la meta del grupo en estos días.
                    GeometryReader { p in
                        Capsule().fill(pal.text).frame(width: 3, height: 18).position(x: p.size.width * mark, y: p.size.height / 2)
                    }
                }
            Text("\(Int(v))").font(.subheadline.bold().monospacedDigit()).frame(width: 34, alignment: .trailing)
        }
        .frame(minHeight: 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(RangeStats.labels[g] ?? g): \(Int(v)) series, meta \(Int(goal.rounded()))")
    }
}

struct InicioRadar: View {
    @Environment(\.pal) private var pal
    let labels: [String], current: [Double], previous: [Double]
    var body: some View {
        GeometryReader { g in
            let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            let half: CGFloat = min(g.size.width / 2 - 70, g.size.height / 2 - 28)
            let r: Double = Double(max(10, half))
            ZStack {
                ForEach(1..<5) { k in polygon(c, r * Double(k) / 4, []).stroke(pal.text.opacity(0.15), lineWidth: 1) }
                spokes(c, r).stroke(pal.text.opacity(0.15), lineWidth: 1)
                polygon(c, r, previous).fill(pal.muted.opacity(0.08))
                polygon(c, r, previous).stroke(pal.muted, style: .init(lineWidth: 2, lineJoin: .round))
                polygon(c, r, current).fill(pal.accent.opacity(0.18))
                polygon(c, r, current).stroke(pal.accent, style: .init(lineWidth: 2.5, lineJoin: .round))
                ForEach(Array(labels.enumerated()), id: \.offset) { i, t in
                    Text(t).font(.footnote).foregroundStyle(pal.text.opacity(0.8)).position(label(i, c, r))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
    private var spoken: String {
        var parts: [String] = []
        for (l, v) in zip(labels, current) { parts.append("\(l) \(Int((v * 100).rounded())) por ciento de la meta") }
        return "Radar: " + parts.joined(separator: ", ")
    }
    private func angle(_ i: Int) -> Double {
        let turn: Double = 2 * Double.pi * Double(i) / Double(max(1, labels.count))
        return turn - Double.pi / 2
    }
    private func at(_ i: Int, _ c: CGPoint, _ r: Double) -> CGPoint {
        let a: Double = angle(i)
        let dx: Double = cos(a) * r, dy: Double = sin(a) * r
        return CGPoint(x: c.x + CGFloat(dx), y: c.y + CGFloat(dy))
    }
    private func label(_ i: Int, _ c: CGPoint, _ r: Double) -> CGPoint {
        let p = at(i, c, r + 16), side: Double = cos(angle(i))
        let dx: CGFloat = abs(side) < 0.1 ? 0 : side > 0 ? 24 : -24
        return CGPoint(x: p.x + dx, y: p.y)
    }
    // Sin valores dibuja el polígono entero (la rejilla).
    private func polygon(_ c: CGPoint, _ r: Double, _ values: [Double]) -> Path {
        Path { p in
            var points: [CGPoint] = []
            for i in labels.indices {
                let v: Double = values.isEmpty ? 1 : (values[safe: i] ?? 0)
                points.append(at(i, c, r * v))
            }
            p.addLines(points)
            p.closeSubpath()
        }
    }
    private func spokes(_ c: CGPoint, _ r: Double) -> Path {
        Path { p in for i in labels.indices { p.move(to: c); p.addLine(to: at(i, c, r)) } }
    }
}

// ---------- Números de los últimos días ----------
struct InicioRangeCard: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    @ObservedObject private var state = InicioState.shared
    var body: some View {
        let s = BodyData.shared.range(state.days), c = s.current, p = s.previous, u = store.units
        let volume: String = Num.grouped(u.display(c.volume)) + " " + u.label
        let dVolume: Int = Int((u.display(c.volume) - u.display(p.volume)).rounded())
        Card {
            SectionTitle("Últimos \(state.days) días", note: "contra los \(state.days) anteriores")
            Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 16) {
                GridRow {
                    cell("Entrenos", "\(c.count)", c.count - p.count)
                    cell("Volumen", volume, dVolume)
                }
                GridRow {
                    cell("Series", "\(c.sets)", c.sets - p.sets)
                    cell("Récords", "\(c.records)", c.records - p.records)
                }
            }
        }
    }
    private func cell(_ label: String, _ value: String, _ d: Int) -> some View {
        let sign = d > 0 ? "↑" : d < 0 ? "↓" : "="
        return StatCell(label: label, value: value, sub: "\(sign) \(Num.grouped(Double(abs(d))))", subColor: d > 0 ? pal.green : d < 0 ? pal.danger : pal.muted)
    }
}

// ---------- Últimos entrenos ----------
struct InicioRecentCard: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    var body: some View {
        Card {
            SectionTitle("Últimos entrenos")
            if store.db.workouts.isEmpty { EmptyNote("Todavía no hay entrenamientos.") } else {
                VStack(spacing: 0) { ForEach(store.db.workouts.prefix(5)) { row($0) } }
                Button("Ver el historial") { Router.shared.sheet = .historial }.buttonStyle(.secondary)
            }
        }
    }
    private func row(_ w: Workout) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(w.name).font(.subheadline.weight(.semibold))
                Text("\(MuscleText.exercises(w.ex.count)) · \(MuscleText.series(w.workSetCount))").font(.footnote).foregroundStyle(pal.muted)
            }
            Spacer(minLength: 8)
            Text(Dates.long(w.date)).font(.footnote.monospacedDigit()).foregroundStyle(pal.muted)
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(pal.line).frame(height: 1) }
    }
}
