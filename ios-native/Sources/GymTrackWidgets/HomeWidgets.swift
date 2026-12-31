// Widgets de la pantalla de inicio y de la pantalla bloqueada: Hoy, Tu semana y
// Accesos. Leen lo que dejó la app (WidgetFile) y no usan botones de App Intents:
// solo abren la app, así la lista de AppIntents/ no cambia.
import GymTrackCore
import GymTrackShared
import SwiftUI
import WidgetKit

struct DayEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    var today: WidgetLink { snapshot?.day(date).kind == .apnea ? .apnea : .hoy }      // si hoy solo hay apnea, abre Apnea
    var content: WidgetContent { WidgetContent(snapshot: snapshot, date: date) }
}

struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry { DayEntry(date: Date(), snapshot: .sample()) }
    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        let saved = WidgetFile.read()
        completion(DayEntry(date: Date(), snapshot: context.isPreview && saved?.signedIn != true ? .sample() : saved))
    }
    // Un cuadro por día: a medianoche cambia solo. La app avisa si hay algo nuevo antes.
    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let saved = WidgetFile.read()
        completion(Timeline(entries: WidgetSnapshot.moments(from: Date()).map { DayEntry(date: $0, snapshot: saved) }, policy: .atEnd))
    }
}

private extension WidgetFamily {
    var size: WidgetSize {
        switch self {
        case .systemMedium: return .medium
        case .accessoryCircular: return .circle
        case .accessoryRectangular: return .rectangle
        case .accessoryInline: return .inline
        default: return .small
        }
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "hoy", provider: DayProvider()) { e in Sized { TodayWidgetView(e.content, size: $0) }.dress(e, e.today) }
            .configurationDisplayName("Hoy")
            .description("Lo que toca hoy: tu rutina, los ejercicios y la apnea.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "semana", provider: DayProvider()) { e in Sized { WeekWidgetView(e.content, size: $0) }.dress(e, .semana) }
            .configurationDisplayName("Tu semana")
            .description("Los días que entrenaste, tu meta y tu racha.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

struct ShortcutsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "accesos", provider: DayProvider()) { e in Sized { ShortcutsWidgetView(e.content, size: $0) }.dress(e, .rutas) }
            .configurationDisplayName("Accesos")
            .description("Abrí Entrenar, Rutas, Apnea o Comida con un toque. En la pantalla bloqueada abre Rutas.")
            .supportedFamilies([.systemMedium, .accessoryCircular])
    }
}

private struct Sized<V: View>: View {
    @Environment(\.widgetFamily) private var family
    @ViewBuilder let view: (WidgetSize) -> V
    var body: some View { view(family.size) }
}
private extension View {
    func dress(_ e: DayEntry, _ link: WidgetLink) -> some View {
        containerBackground(for: .widget) { WidgetBackground(e.content) }.widgetURL(link.url)
    }
}
