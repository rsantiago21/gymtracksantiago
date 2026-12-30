// Resumen con la silueta de frente y de espalda (recap.js):
// - al terminar un entreno: RecapView.show(name: "Empuje", blocks: bloques, minutes: 62)
// - de la semana: router.sheet = .semana (los domingos se abre solo una vez)
import GymTrackCore
import SwiftUI

struct RecapView: View {
    let title: String, name: String
    let blocks: [WorkoutBlock]
    let durationMinutes: Int?
    let extra: AnyView?
    private let totals: [String: Double]
    private let heat: [String: Double]

    init(title: String = "Entreno terminado", name: String, blocks: [WorkoutBlock], durationMinutes: Int?, extra: AnyView? = nil) {
        self.title = title; self.name = name; self.blocks = blocks; self.durationMinutes = durationMinutes; self.extra = extra
        totals = BodyData.shared.heat.sets(blocks: blocks)
        heat = Heat.normalize(totals)
    }

    // El que abre router.sheet = .recap.
    @MainActor static var current: RecapView?
    @MainActor static func show(title: String = "Entreno terminado", name: String, blocks: [WorkoutBlock], minutes: Int?, extra: AnyView? = nil) {
        current = RecapView(title: title, name: name, blocks: blocks, durationMinutes: minutes, extra: extra)
        Router.shared.sheet = .recap
    }

    private var meta: String {
        let sets = blocks.reduce(0) { $0 + $1.workSets.count }
        let text = "\(MuscleText.exercises(blocks.count)) · \(MuscleText.series(sets))"
        if let m = durationMinutes, m > 0 { return "\(text) · \(m) min" }
        return text
    }
    var body: some View {
        RecapPage(title: title, name: name, meta: meta) {
            if !heat.isEmpty {
                BodyPair(paint: .heat(heat), duration: 1.8).frame(maxHeight: 330)
                HeatList(totals: totals)
            }
            if let extra { extra }
        }
    }
}

struct WeekRecapSheet: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    @State private var picked: String?

    var body: some View {
        let r = BodyData.shared.recap
        if r.totals.isEmpty {
            RecapPage(title: "Tu semana", name: "Todavía no entrenaste esta semana", meta: "Cuando entrenés, tus músculos se van a encender acá.") { EmptyView() }
        } else {
            RecapPage(title: "Tu semana", name: "Resumen de la semana", meta: "\(MuscleText.workouts(r.workouts)) · \(MuscleText.series(r.sets))") {
                BodyPair(paint: .week(r.totals), selected: Set([picked].compactMap { $0 })) { z in picked = picked == z ? nil : z }.frame(maxHeight: 330)
                legend
                tapText(r).font(.subheadline).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 40)
                HeatList(totals: r.totals)
                skipped(r.skipped)
            }
        }
    }
    private var legend: some View {
        let low = Int(WeekRecap.low), high = Int(WeekRecap.high)
        return HStack(spacing: 14) {
            item(.under, "menos de \(low)"); item(.ok, "\(low) a \(high)"); item(.over, "más de \(high)")
        }
        .frame(maxWidth: .infinity)
    }
    private func item(_ s: WeekRecap.Status, _ range: String) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 5) { Circle().fill(s.color).frame(width: 10, height: 10); Text(s.label).font(.footnote.weight(.semibold)) }
            Text(range).font(.caption2).foregroundStyle(pal.muted)
        }
        .accessibilityElement(children: .combine)
    }
    private func tapText(_ r: WeekRecap) -> Text {
        guard let z = picked else { return Text("Tocá un músculo para ver sus series.").foregroundColor(pal.muted) }
        let v = r.totals[z] ?? 0
        let sets = v > 0 ? Heat.setsText(v) : "sin series"
        let name: Text = Text(verbatim: Zones.label(z)).bold()
        let rest: Text = Text(verbatim: ": " + sets + " esta semana")
        let text: Text = name + rest
        guard let s = WeekRecap.status(v) else { return text }
        let status: Text = Text(verbatim: s.label).bold().foregroundColor(s.color)
        let dot: Text = Text(verbatim: " · ")
        let tail: Text = dot + status
        return text + tail
    }
    @ViewBuilder private func skipped(_ list: [String]) -> some View {
        VStack(spacing: 3) {
            if list.isEmpty { Text("Trabajaste todos los grupos esta semana.").font(.subheadline.bold()) } else {
                Text("TE SALTASTE").font(.caption.bold()).tracking(0.8).foregroundStyle(pal.muted)
                Text(list.joined(separator: " · ")).font(.subheadline.bold()).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // Domingo: se abre solo, una vez por semana, si entrenaste algo.
    @MainActor static func showOnSunday(now: Date = Date()) async {
        let key = "gymtrack_weekRecap", week = Dates.iso(Dates.startOfWeek(now))
        guard !Demo.on, Dates.dayKey(now) == "sunday", UserDefaults.standard.string(forKey: key) != week else { return }
        try? await Task.sleep(nanoseconds: 2_600_000_000)
        let router = Router.shared
        guard !Task.isCancelled, router.sheet == nil, router.full == nil, !WorkoutSession.shared.isActive, !RouteSession.shared.isOn,
              BodyData.shared.recap.workouts > 0 else { return }
        UserDefaults.standard.set(week, forKey: key)
        router.sheet = .semana
    }
}

// Lo común: título chico, nombre, datos, contenido y Listo.
private struct RecapPage<C: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String, name: String, meta: String
    @ViewBuilder let content: C
    var body: some View {
        RecapBody(title: title, name: name, meta: meta, done: { dismiss() }) { content }
            .themed()
            .presentationDetents([.large]).presentationDragIndicator(.visible).presentationCornerRadius(26)
    }
}
private struct RecapBody<C: View>: View {
    @Environment(\.pal) private var pal
    let title: String, name: String, meta: String
    let done: () -> Void
    @ViewBuilder let content: C
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 4) {
                        Text(title.uppercased()).font(.caption.bold()).tracking(1).foregroundStyle(pal.heat)
                        Text(name).font(.title2.bold()).multilineTextAlignment(.center)
                        Text(meta).font(.subheadline).foregroundStyle(pal.muted).multilineTextAlignment(.center)
                    }
                    content
                }
                .padding(.horizontal, 18).padding(.top, 28).padding(.bottom, 16).frame(maxWidth: .infinity)
            }
            Button("Listo", action: done).buttonStyle(.primary).padding(.horizontal, 18).padding(.vertical, 12)
        }
        .background(pal.bg.ignoresSafeArea())
    }
}
