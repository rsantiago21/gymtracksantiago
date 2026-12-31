// Pantalla bloqueada y Dynamic Island: la ruta que se graba, el descanso y la apnea.
// Los widgets de la pantalla de inicio están en HomeWidgets.swift.
import ActivityKit
import AppIntents
import GymTrackShared
import SwiftUI
import WidgetKit

@main
struct GymTrackWidgetBundle: WidgetBundle {
    var body: some Widget {
        RouteLiveActivity()
        WorkoutLiveActivity()
        ApneaLiveActivity()
        TodayWidget()
        WeekWidget()
        ShortcutsWidget()
    }
}

private let accent = Color(red: 0.2, green: 0.85, blue: 0.55)
private let orange = Color(red: 1.0, green: 0.55, blue: 0.2)
private let blue = Color(red: 0.4, green: 0.7, blue: 1.0)

private func km(_ m: Double) -> String {
    m < 1000 ? "\(Int(m.rounded())) m"
        : String(format: m < 10_000 ? "%.2f km" : "%.1f km", m / 1000).replacingOccurrences(of: ".", with: ",")
}

private func clock(_ s: Double) -> String {
    let t = Int(s.rounded())
    return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60)
        : String(format: "%d:%02d", t / 60, t % 60)
}

// ---------- Ruta ----------
struct RouteLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RouteActivityAttributes.self) { ctx in
            HStack(spacing: 14) {
                RouteBox(state: ctx.state, symbol: ctx.attributes.symbol)
                    .frame(width: 74, height: 74)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 3) {
                    Label(ctx.state.offRoute ? "Fuera de la ruta" : ctx.state.paused ? "En pausa" : ctx.state.step ?? ctx.attributes.sport,
                          systemImage: ctx.state.offRoute ? "exclamationmark.triangle.fill" : ctx.attributes.symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ctx.state.offRoute || ctx.state.paused ? orange : accent)
                        .lineLimit(1)
                    Text(km(ctx.state.distance)).font(.title2.bold().monospacedDigit())
                    RouteClock(state: ctx.state).font(.title3.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                RouteButton(paused: ctx.state.paused, big: true)
            }
            .padding(14)
            .foregroundStyle(.white)
            .activityBackgroundTint(Color.black.opacity(0.75))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RouteBox(state: ctx.state, symbol: ctx.attributes.symbol).frame(width: 52, height: 52)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(km(ctx.state.distance)).font(.title3.bold().monospacedDigit())
                        RouteClock(state: ctx.state).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) { RouteButton(paused: ctx.state.paused, big: false) }
            } compactLeading: {
                Image(systemName: ctx.state.paused ? "pause.fill" : ctx.attributes.symbol)
                    .foregroundStyle(ctx.state.paused ? orange : accent)
            } compactTrailing: {
                Text(km(ctx.state.distance)).font(.caption2.monospacedDigit())
            } minimal: {
                Image(systemName: ctx.state.paused ? "pause.fill" : ctx.attributes.symbol)
                    .foregroundStyle(ctx.state.paused ? orange : accent)
            }
        }
    }
}

// La línea; en una serie por tiempo, la cuenta atrás; en pista, el ícono.
private struct RouteBox: View {
    let state: RouteActivityAttributes.ContentState, symbol: String
    var body: some View {
        if let end = state.stepEnd, !state.paused, end > Date() {
            Text(timerInterval: Date()...end, countsDown: true)
                .font(.title3.bold().monospacedDigit()).foregroundStyle(orange)
                .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.6).padding(4)
        } else if state.line.isEmpty { Image(systemName: symbol).font(.title).foregroundStyle(accent) } else { RouteShape(line: state.line) }
    }
}

private struct RouteClock: View {
    let state: RouteActivityAttributes.ContentState
    var body: some View {
        if state.paused {
            Text(clock(state.elapsed))
        } else {
            Text(timerInterval: state.clockStart...state.clockStart.addingTimeInterval(60 * 60 * 24), countsDown: false)
        }
    }
}

private struct RouteButton: View {
    let paused: Bool
    let big: Bool
    var body: some View {
        if paused {
            Button(intent: ResumeRouteIntent()) { label("play.fill", "Seguir") }
                .buttonStyle(.plain)
        } else {
            Button(intent: PauseRouteIntent()) { label("pause.fill", "Pausar") }
                .buttonStyle(.plain)
        }
    }

    private func label(_ symbol: String, _ text: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(big ? .title2 : .title3)
            if big { Text(text).font(.caption.weight(.semibold)) }
        }
        .foregroundStyle(.black)
        .frame(width: big ? 74 : 48, height: big ? 74 : 48)
        .background(paused ? accent : orange, in: RoundedRectangle(cornerRadius: big ? 18 : 24))
        .accessibilityLabel(text)
    }
}

// La línea de la ruta con el punto donde vas.
private struct RouteShape: View {
    let line: [Float]
    var body: some View {
        Canvas { ctx, size in
            let pad: CGFloat = 9
            let w = size.width - pad * 2, h = size.height - pad * 2
            func at(_ i: Int) -> CGPoint {
                CGPoint(x: pad + CGFloat(line[i * 2]) * w, y: pad + CGFloat(line[i * 2 + 1]) * h)
            }
            let n = line.count / 2
            guard n > 0 else { return }
            if n > 1 {
                var p = Path()
                p.move(to: at(0))
                for i in 1..<n { p.addLine(to: at(i)) }
                ctx.stroke(p, with: .color(orange), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            let end = at(n - 1)
            ctx.fill(Path(ellipseIn: CGRect(x: end.x - 5, y: end.y - 5, width: 10, height: 10)), with: .color(.white))
            ctx.fill(Path(ellipseIn: CGRect(x: end.x - 3.2, y: end.y - 3.2, width: 6.4, height: 6.4)), with: .color(.blue))
        }
        .accessibilityHidden(true)
    }
}

// ---------- Entreno ----------
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { ctx in
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    RestHeadline(state: ctx.state, stale: ctx.isStale, name: ctx.attributes.name)
                    if !ctx.state.exercise.isEmpty {
                        Text(ctx.state.exercise).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(ctx.state.setText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        Text("\(ctx.state.done) series hechas · falta terminar").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                WorkoutButtons(state: ctx.state, stale: ctx.isStale)
            }
            .padding(14)
            .foregroundStyle(.white)
            .activityBackgroundTint(Color.black.opacity(0.75))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RestHeadline(state: ctx.state, stale: ctx.isStale, name: ctx.attributes.name)
                }
                DynamicIslandExpandedRegion(.trailing) { WorkoutButtons(state: ctx.state, stale: ctx.isStale) }
                DynamicIslandExpandedRegion(.bottom) {
                    Text([ctx.state.exercise, ctx.state.setText].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundStyle(accent)
            } compactTrailing: {
                if let start = ctx.state.restStart, let end = ctx.state.restEnd, !ctx.isStale, end > Date() {
                    Text(timerInterval: start...end, countsDown: true)
                        .monospacedDigit().font(.caption2).frame(width: 40)
                } else {
                    Text("\(ctx.state.done)/\(ctx.state.total)").font(.caption2.monospacedDigit())
                }
            } minimal: {
                Image(systemName: "dumbbell.fill").foregroundStyle(accent)
            }
        }
    }
}

private struct RestHeadline: View {
    let state: WorkoutActivityAttributes.ContentState
    let stale: Bool
    let name: String
    var body: some View {
        if let start = state.restStart, let end = state.restEnd, !stale, end > Date() {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(timerInterval: start...end, countsDown: true)
                    .font(.system(size: 34, weight: .bold).monospacedDigit())
                    .frame(maxWidth: 96, alignment: .leading)
                Text(state.holding == true ? "serie" : "descanso").font(.caption).foregroundStyle(accent)
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(state.restEnd != nil && state.holding != true ? "¡A darle!" : state.clockStart == nil ? "En pausa" : name)
                    .font(.title3.bold()).foregroundStyle(state.clockStart == nil ? orange : accent).lineLimit(1)
                if let c = state.clockStart {
                    Text(timerInterval: c...c.addingTimeInterval(60 * 60 * 24), countsDown: false)
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(maxWidth: 64, alignment: .leading)
                }
            }
        }
    }
}

private struct WorkoutButtons: View {
    let state: WorkoutActivityAttributes.ContentState
    let stale: Bool
    var body: some View {
        HStack(spacing: 8) {
            if state.holding != true, let end = state.restEnd, !stale, end > Date() {
                Button(intent: AddRestIntent()) {
                    Text("+15").font(.subheadline.bold().monospacedDigit())
                        .frame(width: 48, height: 48)
                        .background(Color.white.opacity(0.16), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("15 segundos más de descanso")
            }
            if !state.exercise.isEmpty {
                Button(intent: FinishSetIntent()) {
                    Image(systemName: "checkmark").font(.title3.bold())
                        .foregroundStyle(.black)
                        .frame(width: 48, height: 48)
                        .background(accent, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Serie hecha")
            }
        }
    }
}

// ---------- Apnea ----------
// La app manda la fase de ahora y la que sigue. Si iOS la durmió y la fase ya se
// acabó (stale), se pasa sola a la que sigue: una apnea terminada no sigue contando.
struct ApneaLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ApneaActivityAttributes.self) { ctx in
            let v = ApneaMoment(ctx.state, stale: ctx.isStale)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Label(v.title, systemImage: v.symbol).font(.subheadline.weight(.bold)).foregroundStyle(v.color).lineLimit(1)
                        ApneaTime(v: v).font(.system(size: 38, weight: .bold).monospacedDigit())
                            .frame(maxWidth: 130, alignment: .leading)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(ctx.attributes.title).font(.caption).foregroundStyle(.secondary)
                        Text(v.round).font(.subheadline.weight(.semibold))
                        ApneaLeft(end: ctx.state.end)
                    }
                    .lineLimit(1)
                }
                ApneaBar(v: v)
                Text(v.after).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(14)
            .foregroundStyle(.white)
            .activityBackgroundTint(Color.black.opacity(0.75))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            let v = ApneaMoment(ctx.state, stale: ctx.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 1) {
                        Label(v.title, systemImage: v.symbol).font(.caption.weight(.bold)).foregroundStyle(v.color).lineLimit(1)
                        ApneaTime(v: v).font(.title.bold().monospacedDigit()).frame(maxWidth: 96, alignment: .leading)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(v.round).font(.caption.weight(.semibold)).lineLimit(1)
                        ApneaLeft(end: ctx.state.end)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 5) {
                        ApneaBar(v: v)
                        Text(v.after).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            } compactLeading: {
                Image(systemName: v.symbol).foregroundStyle(v.color)
            } compactTrailing: {
                ApneaTime(v: v).font(.caption2.monospacedDigit()).multilineTextAlignment(.trailing).frame(width: 40)
            } minimal: {
                Image(systemName: v.symbol).foregroundStyle(v.color)
            }
        }
    }
}

private struct ApneaMoment {
    let step: ApneaActivityAttributes.Step?         // nil = ya terminó todo
    let pausedLeft: Double?
    let after: String
    init(_ s: ApneaActivityAttributes.ContentState, stale: Bool) {
        pausedLeft = s.pausedLeft
        if stale && s.pausedLeft == nil {
            step = s.next
            after = s.next == nil ? "Abrí GymTrack para ver cómo te fue"
                : s.next?.end == nil ? "Al respirar, tocá Respiré en la app" : "Abrí GymTrack para ver lo que sigue"
        } else {
            step = s.now
            if s.pausedLeft != nil { after = "Abrí GymTrack para seguir" }
            else if let n = s.next {
                after = "Luego: " + (n.hold ? "aguantar" : "respirar") + (n.end.map { " " + clock($0.timeIntervalSince(n.start)) } ?? " al máximo")
            } else { after = s.now.end == nil ? "Al respirar, tocá Respiré en la app" : "Última apnea" }
        }
    }
    var title: String { step == nil ? "Terminaste" : pausedLeft != nil ? "En pausa" : step!.title }
    var round: String { step?.round ?? "" }
    var symbol: String { step == nil ? "checkmark.circle.fill" : pausedLeft != nil ? "pause.fill" : step!.hold ? "lungs.fill" : "wind" }
    var color: Color { step == nil ? accent : pausedLeft != nil ? orange : step!.hold ? accent : blue }
}

// El reloj avanza solo: baja hasta 0:00 y ahí se queda, o sube si es sin límite.
private struct ApneaTime: View {
    let v: ApneaMoment
    var body: some View {
        if let p = v.pausedLeft {
            Text(clock(p.rounded(.up)))
        } else if let s = v.step {
            if let e = s.end { Text(timerInterval: s.start...max(s.start, e), countsDown: true) }
            else { Text(timerInterval: s.start...s.start.addingTimeInterval(15 * 60), countsDown: false) }
        } else {
            Text("Listo")
        }
    }
}

private struct ApneaBar: View {
    let v: ApneaMoment
    var body: some View {
        if v.pausedLeft == nil, let s = v.step, let e = s.end {
            ProgressView(timerInterval: s.start...max(s.start, e), countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(v.color)
        }
    }
}

// Lo que falta de toda la tabla: sigue siendo cierto aunque la app duerma.
private struct ApneaLeft: View {
    let end: Date?
    var body: some View {
        if let end {
            HStack(spacing: 4) {
                Text("faltan")
                Text(timerInterval: min(Date(), end)...end, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing).frame(width: 46)
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}
