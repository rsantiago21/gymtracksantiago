// Recordatorios de comida: la fila que los abre, la ventana para elegir las
// horas y lo que se le deja puesto al iPhone. Sin servidor: avisa el teléfono.
import Combine
import GymTrackCore
import SwiftUI
import UIKit

@MainActor
final class MealNotices: ObservableObject {
    static let shared = MealNotices()
    nonisolated static let group = "comida", mealKey = "comida"
    @Published private(set) var config = Food.Reminders()
    private var user: String?
    private var watching = Set<AnyCancellable>()

    private init() { user = Store.shared.userId; load() }
    private var key: String { "recordatoriosComida-\(user ?? "local")" }
    private func load() {
        config = Food.Reminders()
        if Demo.on { config = Demo.reminders(); return }
        if let d = Local.d.data(forKey: key), let c = try? JSONDecoder().decode(Food.Reminders.self, from: d) { config = c }
    }
    func change(_ edit: (inout Food.Reminders) -> Void) {
        var c = config
        edit(&c)
        guard c != config else { return }
        config = c
        if !Demo.on, let d = try? JSONEncoder().encode(c) { Local.d.set(d, forKey: key) }
    }

    // Se ponen de nuevo cuando cambia algo, y al volver a la app.
    func start() {
        guard watching.isEmpty else { return }
        Store.shared.$session.map { $0?.userId }.removeDuplicates().dropFirst().sink { [weak self] id in
            MainActor.assumeIsolated { self?.user = id; self?.load() }
        }.store(in: &watching)
        let nc = NotificationCenter.default
        $config.map { _ in () }
            .merge(with: FoodStore.shared.$version.map { _ in () }, nc.publisher(for: UIApplication.didBecomeActiveNotification).map { _ in () })
            .debounce(for: .seconds(0.5), scheduler: RunLoop.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.sync() } }
            .store(in: &watching)
        // Si sale de la app antes de ese medio segundo.
        nc.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.sync() } }
            .store(in: &watching)
    }
    private func sync() {
        let food = FoodStore.shared
        guard Demo.notices, food.readable || user == nil else { return }       // sin leer la comida no se sabe qué falta
        let on = user != nil || Demo.on
        func id(_ slot: Int, _ day: Int) -> String { "\(slot).\(day)" }
        let items = on ? config.notices(food.log).map {
            Notices.Fixed(id: id($0.slot, $0.weekday), title: $0.title, body: $0.body, info: [Self.mealKey: $0.meal], when: $0.when, repeats: $0.repeats)
        } : []
        let all = (0..<Food.Reminders.max).flatMap { s in (1...7).map { id(s, $0) } }
        Notices.shared.fix(group: Self.group, items, all: all, seen: on ? config.stale(food.log).map { id($0.slot, $0.weekday) } : all)
    }

    // Se tocó el aviso: abre "Añadir comida" en esa comida, el día del aviso.
    func open(_ meal: String, at date: Date) {
        let food = FoodStore.shared, router = Router.shared
        guard Store.shared.session != nil || Demo.on else { return }
        Intro.shared.skip()
        // No se tapa una apnea en curso, ni se pierde lo que ya estaba anotando.
        guard ApneaRunner.shared.run == nil, food.adding == 0 else { return }
        Task {
            // Si el toque abrió la app, espera a que esté a la vista.
            for _ in 0..<50 where UIApplication.shared.applicationState != .active { try? await Task.sleep(nanoseconds: 100_000_000) }
            food.pendingAdd = FoodAdd(day: Dates.iso(date), start: meal)
            if food.dayOpen == 0 { WidgetSync.show { router.sheet = .comida } }
        }
    }
}

// ---------- La fila (Comida y Ajustes) ----------
struct RemindersRow: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var notices = MealNotices.shared
    @ObservedObject private var food = FoodStore.shared
    @Binding var open: Bool
    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 10) {
                Image(systemName: notices.config.on ? "bell.fill" : "bell").foregroundStyle(pal.accent).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Recordatorios de comida").font(.subheadline.weight(.semibold))
                    Text(sub).font(.caption).foregroundStyle(pal.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(pal.muted)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $open) { RemindersSheet() }
    }
    private var sub: String {
        let n = notices.config.on ? notices.config.list(food.log).filter(\.on).count : 0
        return n == 0 ? "Apagados" : n == 1 ? "1 al día" : "\(n) al día"
    }
}

// ---------- La ventana ----------
struct RemindersSheet: View {
    @Environment(\.pal) private var pal
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @ObservedObject private var notices = MealNotices.shared
    @ObservedObject private var food = FoodStore.shared
    @State private var allowed: Bool?
    @State private var asking = false                                // con la pregunta del iPhone a la vista

    var body: some View {
        SheetPage("Recordatorios") {
            Card {
                Toggle(isOn: Binding(get: { notices.config.on }, set: turn)) {
                    AjustesLabel(title: "Recordarme anotar la comida", note: "Si ya la anotaste, ese día no te avisa")
                }
                .tint(pal.heat).frame(minHeight: 44)
            }
            if notices.config.on {
                if allowed == false, !asking {
                    Card {
                        AjustesLabel(title: "Los avisos están apagados", note: "Sin permiso, el iPhone no te puede recordar")
                        Button("Permitir avisos", action: allow).buttonStyle(.secondary)
                    }
                }
                let list = notices.config.list(food.log)
                Card {
                    ForEach(list) { r in
                        if r.id != list.first?.id { AjustesLine() }
                        row(r)
                    }
                }
            }
        }
        .task(id: phase) { if Demo.notices { allowed = await Notices.shared.allowed() } }
    }
    private func row(_ r: Food.Reminder) -> some View {
        let time = Binding<Date>(get: { Dates.calendar.date(bySettingHour: r.minutes / 60, minute: r.minutes % 60, second: 0, of: Date()) ?? Date() }, set: { d in
            let c = Dates.calendar.dateComponents([.hour, .minute], from: d)
            notices.change { $0.set(r, minutes: (c.hour ?? 0) * 60 + (c.minute ?? 0)) }
        })
        let name = HStack(spacing: 10) {
            Image(systemName: FoodText.icon(r.name)).foregroundStyle(pal.accent).frame(width: 24)
            Text(r.name).font(.subheadline.weight(.semibold))
        }
        let controls = HStack(spacing: 10) {
            DatePicker("Hora de \(Food.mealWord(r.name))", selection: time, displayedComponents: .hourAndMinute)
                .labelsHidden().disabled(!r.on).opacity(r.on ? 1 : 0.4)
            Toggle("Avisar \(Food.mealWord(r.name))", isOn: Binding(get: { r.on }, set: { v in notices.change { $0.set(r, on: v) } }))
                .labelsHidden().tint(pal.heat)
        }
        return ViewThatFits(in: .horizontal) {                       // con letra grande, en dos líneas
            HStack { name.lineLimit(1).fixedSize(); Spacer(minLength: 8); controls }
            VStack(alignment: .leading) { name; controls }
        }
        .frame(minHeight: 48)
    }
    private func turn(_ on: Bool) {
        notices.change { $0.on = on }
        guard on, Demo.notices else { return }
        asking = true
        Task { allowed = await Notices.shared.askPermission(); asking = false }
    }
    private func allow() {
        Task {
            let ok = await Notices.shared.askPermission()
            allowed = ok
            // Si ya dijo que no una vez, solo se cambia en los Ajustes del iPhone.
            if !ok, let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        }
    }
}
