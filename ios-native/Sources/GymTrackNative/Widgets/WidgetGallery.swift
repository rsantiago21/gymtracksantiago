// Solo para las fotos de prueba (GYMTRACK_PANTALLA=widgets): los widgets
// dibujados al tamaño que tienen en un iPhone 15, en cada estado.
import GymTrackCore
import GymTrackShared
import SwiftUI

struct WidgetGallery: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let store = Store.shared
        let now = Date(), db = store.db
        let train = make(db)
        let done = make(with(db) { $0.workouts.insert(Workout(id: "hoy", name: "Pecho, hombro y tríceps", date: now, durationMinutes: 62, ex: db.workouts.first?.ex ?? []), at: 0) })
        let rest = make(with(db) { $0.routines.removeAll { ($0.scheduledDay ?? "") == Dates.dayKey(now) } })
        ScrollView {
            VStack(spacing: 14) {
                row(train); row(done); row(rest)
                card(338) { ShortcutsWidgetView(train, size: .medium) } back: { train }
                row(WidgetContent(snapshot: nil, date: now))
                HStack(spacing: 20) {
                    TodayWidgetView(train, size: .rectangle).frame(width: 160, height: 72)
                    WeekWidgetView(train, size: .circle).frame(width: 72, height: 72)
                    ShortcutsWidgetView(train, size: .circle).frame(width: 72, height: 72)
                }
                .foregroundStyle(.white)
            }
            .padding(.vertical, 50).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(Demo.screen.hasSuffix("abajo") ? .bottom : .top)
        .background(LinearGradient(colors: [.indigo, .gray], startPoint: .top, endPoint: .bottom)).ignoresSafeArea()
    }
    private func make(_ db: Database) -> WidgetContent {
        var a = ApneaData()
        a.plan = ApneaPlan(days: Dates.weekKeys)
        return WidgetContent(snapshot: WidgetSnapshot(db: db, settings: Store.shared.settings, apnea: a), date: Date())
    }
    private func with(_ db: Database, _ change: (inout Database) -> Void) -> Database { var d = db; change(&d); return d }
    private func row(_ c: WidgetContent) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 22) {
                card(158) { TodayWidgetView(c, size: .small) } back: { c }
                card(158) { WeekWidgetView(c, size: .small) } back: { c }
            }
            card(338) { TodayWidgetView(c, size: .medium) } back: { c }
            card(338) { WeekWidgetView(c, size: .medium) } back: { c }
        }
    }
    private func card<V: View>(_ width: CGFloat, @ViewBuilder _ view: () -> V, back: () -> WidgetContent) -> some View {
        view().padding(16).frame(width: width, height: 158)
            .background(WidgetBackground(back())).clipShape(RoundedRectangle(cornerRadius: 24))
    }
}
