// Comida: el resumen de Progreso (ComidaPanel) y el día completo (ComidaSheet).
// Un solo botón "Añadir comida"; tocar una comida anotada la abre para cambiarla.
import GymTrackCore
import SwiftUI

// ---------- Progreso > Comida ----------
struct ComidaPanel: View {
    @ObservedObject private var store = FoodStore.shared
    @ObservedObject private var app = Store.shared
    @State private var adding: FoodAdd?
    @State private var showDay = false
    @State private var showPlan = false

    var body: some View {
        let day = store.today
        VStack(alignment: .leading, spacing: 14) {
            Card {
                HStack(alignment: .top) {
                    FoodRing(label: "Proteína", value: day.protein, goal: day.goals.protein, unit: "g")
                    FoodRing(label: "Calorías", value: day.kcal, goal: day.goals.kcal, unit: "kcal")
                }
                MacrosLine(day: day)
            }
            AddFoodButton { adding = FoodAdd() }
            FoodErrorLine()
            PlanCard(open: $showPlan)
            ForEach(day.meals) { m in MealCard(meal: m) { adding = FoodAdd(meal: m.name) } }
            RepeatRow { adding = $0 }
            WeekCard(days: store.lastDays(7), goal: day.goals.protein)
            Button("Ver todo · metas · días anteriores") { showDay = true }.buttonStyle(.secondary)
        }
        .sheet(item: $adding) { AddFoodSheet($0) }
        .sheet(isPresented: $showDay) { ComidaSheet() }
    }
}

struct AddFoodButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) { Label("Añadir comida", systemImage: "plus") }.buttonStyle(.primary)
    }
}

private struct FoodErrorLine: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = FoodStore.shared
    var body: some View {
        if let e = store.error { Text(e).font(.footnote).foregroundStyle(pal.danger) }
    }
}

private struct MacrosLine: View {
    @Environment(\.pal) private var pal
    let day: Food.Day
    var body: some View {
        if day.hasMacros {
            Text("Carbohidratos \(Food.big(day.carbs)) g · Grasa \(Food.big(day.fat)) g")
                .font(.footnote).foregroundStyle(pal.muted).frame(maxWidth: .infinity)
        }
    }
}

// Anillo de avance con lo que falta abajo.
private struct FoodRing: View {
    @Environment(\.pal) private var pal
    let label: String, value: Double, goal: Double?, unit: String
    private var part: Double { (goal ?? 0) > 0 ? min(1, value / goal!) : 0 }
    private var below: String {
        guard let g = goal, g > 0 else { return "sin meta" }
        return value >= g ? "¡meta cumplida!" : "faltan \(Food.big(g - value)) \(unit)"
    }
    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(pal.line, lineWidth: 10)
                if part > 0 {
                    Circle().trim(from: 0, to: part).stroke(pal.accent, style: .init(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
                }
                VStack(spacing: 0) {
                    Text(Food.big(value)).font(.title2.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5)
                    Text(unit).font(.caption2).foregroundStyle(pal.muted)
                }
                .padding(.horizontal, 14)
            }
            .frame(width: 112, height: 112).padding(5)
            Text(label).font(.subheadline.weight(.semibold))
            Text(below).font(.caption).foregroundStyle(pal.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(Food.big(value)) \(unit), \(below)")
    }
}

// Una comida anotada, con sus alimentos. Tocarla la abre para cambiarla.
private struct MealCard: View {
    @Environment(\.pal) private var pal
    let meal: Food.Meal
    var copy: (() -> Void)?
    let edit: () -> Void
    init(meal: Food.Meal, copy: (() -> Void)? = nil, edit: @escaping () -> Void) { self.meal = meal; self.copy = copy; self.edit = edit }

    var body: some View {
        Card {
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: FoodText.icon(meal.name)).foregroundStyle(pal.accent).frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(meal.name).font(.headline)
                            Text("\(Food.big(meal.protein)) g proteína · \(Food.big(meal.kcal)) kcal").font(.caption).foregroundStyle(pal.muted)
                        }
                        Spacer(minLength: 6)
                        Text("Editar").font(.footnote.weight(.semibold)).foregroundStyle(pal.accent)
                    }
                    ForEach(meal.items) { e in line(e) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Editar \(Food.mealWord(meal.name))")
            if let copy {
                Button(action: copy) { Label("Repetir hoy", systemImage: "arrow.uturn.forward").font(.footnote.weight(.semibold)).frame(minHeight: 36) }
                    .buttonStyle(.plain).foregroundStyle(pal.accent)
            }
        }
    }
    private func line(_ e: Food.Entry) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(e.what.name.isEmpty ? "Comida" : e.what.name).font(.subheadline)
            Spacer(minLength: 10)
            Text(e.what.amountText.isEmpty ? "\(Food.big(e.what.kcal)) kcal" : e.what.amountText)
                .font(.subheadline.monospacedDigit()).foregroundStyle(pal.muted)
        }
        .padding(.leading, 34)
    }
}

// Lo de siempre, a un toque: abre la ventana con eso ya en la lista.
private struct RepeatRow: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = FoodStore.shared
    let open: (FoodAdd) -> Void
    var body: some View {
        let recent = Food.recent(store.log, limit: 8), saved = store.log.saved
        if !recent.isEmpty || !saved.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Repetir", note: "en \(Food.guessMeal().lowercased())")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(saved) { s in chip(s.name, star: true) { open(FoodAdd(items: s.items)) } }
                        ForEach(recent) { e in
                            chip([e.what.name, e.what.amountText].filter { !$0.isEmpty }.joined(separator: " · "), star: false) { open(FoodAdd(items: [e.what])) }
                        }
                    }
                }
                .scrollClipDisabled()
            }
        }
    }
    private func chip(_ text: String, star: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if star { Image(systemName: "star.fill").font(.caption).foregroundStyle(pal.accent) }
                Text(text).font(.footnote.weight(.medium)).lineLimit(1)
            }
            .padding(.horizontal, 12).frame(minHeight: 40)
            .background(pal.panel2, in: Capsule()).overlay(Capsule().stroke(pal.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// Proteína de los últimos 7 días, con la línea de la meta.
private struct WeekCard: View {
    @Environment(\.pal) private var pal
    let days: [Food.DayTotal]
    let goal: Double?
    private let height: CGFloat = 96
    private var top: Double { max(1, goal ?? 0, days.map(\.protein).max() ?? 0) }
    private var average: String {
        let d = days.filter { $0.count > 0 }
        guard !d.isEmpty else { return "Cuando anotes comidas vas a ver aquí tu semana." }
        let n = Double(d.count)
        return "Promedio de los días anotados: \(Food.big(d.reduce(0) { $0 + $1.protein } / n, max: 0)) g proteína · \(Food.big(d.reduce(0) { $0 + $1.kcal } / n, max: 0)) kcal"
    }
    var body: some View {
        Card {
            SectionTitle("Proteína, 7 días", note: goal.map { "línea = meta \(Food.big($0)) g" })
            ZStack(alignment: .bottom) {
                HStack(alignment: .bottom, spacing: 8) { ForEach(days) { bar($0) } }
                if let g = goal, g > 0 {
                    Line().stroke(pal.text.opacity(0.55), style: .init(lineWidth: 1, dash: [4, 4])).frame(height: 1)
                        .offset(y: -height * g / top)
                }
            }
            HStack(spacing: 8) {
                ForEach(days) { Text(FoodText.short($0.day)).font(.caption2).foregroundStyle(pal.muted).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity) }
            }
            Text(average).font(.footnote).foregroundStyle(pal.muted)
        }
    }
    private func bar(_ d: Food.DayTotal) -> some View {
        let hit = (goal ?? 0) > 0 && d.protein >= (goal ?? 0)
        return VStack(spacing: 3) {
            Text(d.count > 0 ? Food.big(d.protein, max: 0) : " ").font(.caption2.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            RoundedRectangle(cornerRadius: 5).fill(d.count > 0 ? pal.accent.opacity(hit ? 1 : 0.5) : pal.line)
                .frame(height: d.count > 0 ? max(4, height * d.protein / top) : 3)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(FoodText.short(d.day)): \(d.count > 0 ? "\(Food.big(d.protein, max: 0)) gramos" : "sin anotar")")
    }
    private struct Line: Shape {
        func path(in r: CGRect) -> Path { Path { $0.move(to: .init(x: 0, y: 0)); $0.addLine(to: .init(x: r.width, y: 0)) } }
    }
}

// ---------- El día completo ----------
struct ComidaSheet: View {
    var body: some View {
        SheetPage("Comida") { if Demo.screen == "comida-panel" { ComidaPanel() } else { DayView() } }     // panel: solo para las fotos
    }
}

private struct DayView: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = FoodStore.shared
    @ObservedObject private var app = Store.shared
    @State private var date = Dates.iso()
    @State private var adding: FoodAdd?
    @State private var showGoals = false
    @State private var showPlan = false
    @State private var showReminders = false

    var body: some View {
        let day = store.day(date)
        VStack(alignment: .leading, spacing: 14) {
            nav
            Card {
                HStack(alignment: .top, spacing: 18) {
                    TotalCell(label: "proteína", value: day.protein, goal: day.goals.protein, unit: "g")
                    TotalCell(label: "calorías", value: day.kcal, goal: day.goals.kcal, unit: "kcal")
                }
                MacrosLine(day: day)
            }
            AddFoodButton { adding = FoodAdd(day: date) }
            FoodErrorLine()
            if date == Dates.iso() {
                PlanCard(open: $showPlan)
                Card { RemindersRow(open: $showReminders) }
            }
            if day.meals.isEmpty { EmptyNote(date == Dates.iso() ? "Todavía no anotaste nada hoy." : "No anotaste nada este día.") }
            ForEach(day.meals) { m in
                MealCard(meal: m, copy: date == Dates.iso() ? nil : { adding = FoodAdd(start: m.name, items: m.items.map(\.what)) }) {
                    adding = FoodAdd(day: date, meal: m.name)
                }
            }
            options(day.goals)
        }
        .sheet(item: $adding) { AddFoodSheet($0) }
        .sheet(isPresented: $showGoals) { FoodGoalsSheet() }
        .task { await start() }
        .onAppear { store.dayOpen += 1 }
        .onDisappear { store.dayOpen -= 1 }
        // Se tocó un recordatorio con esta ventana ya abierta.
        .onChange(of: store.pendingAdd?.id) { _, id in
            guard id != nil, let ask = store.pendingAdd else { return }
            store.pendingAdd = nil
            let busy = showGoals || showPlan || showReminders
            showGoals = false; showPlan = false; showReminders = false
            Task { if busy { try? await Task.sleep(nanoseconds: 700_000_000) }; date = ask.day; adding = ask }
        }
    }

    // Lo que pidió el botón de la silueta, o la foto de prueba.
    private func start() async {
        let ask = store.pendingAdd
        store.pendingAdd = nil
        guard ask != nil || Demo.on else { return }
        try? await Task.sleep(nanoseconds: 450_000_000)                      // que termine de subir esta ventana
        if let ask { date = ask.day; adding = ask; return }
        if Demo.screen == "comida-objetivos" { showGoals = true }
        if Demo.screen == "comida-recordatorios" { showReminders = true }
        if Demo.screen.hasPrefix("comida-plan") {
            if Demo.screen != "comida-plan-nuevo" { store.setPlan(Food.MealPlan()) }
            showPlan = true
        }
        if ["comida-anadir", "comida-teclado", "comida-etiqueta"].contains(Demo.screen) {
            let list: [(String, Double, Double?)] = [("pollo-pechuga-cocida", 180, nil), ("arroz-cocido", 200, nil), ("huevo", 100, 2)]
            adding = FoodAdd(meal: "Merienda", items: list.compactMap { x in Food.byId[x.0].map { Food.Eaten($0, grams: x.1, qty: x.2) } })
        }
    }

    private var nav: some View {
        let isToday = date >= Dates.iso()
        return HStack {
            arrow("chevron.left", "Día anterior", off: false) { date = Food.shift(date, -1) }
            Button { date = Dates.iso() } label: {
                Text(Food.dateLabel(date)).font(.headline).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint(isToday ? "" : "Volver a hoy")
            arrow("chevron.right", "Día siguiente", off: isToday) { date = min(Dates.iso(), Food.shift(date, 1)) }
        }
        .padding(4).background(pal.panel2, in: Capsule())
    }
    private func arrow(_ symbol: String, _ label: String, off: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: { Image(systemName: symbol).font(.headline).frame(width: 52, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(off ? pal.muted.opacity(0.35) : pal.accent).disabled(off).accessibilityLabel(label)
    }

    private func options(_ g: Food.DayGoals) -> some View {
        Card {
            Button { showGoals = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "target").foregroundStyle(pal.accent).frame(width: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Metas del día").font(.subheadline.weight(.semibold))
                        Text(goalsText(g)).font(.caption).foregroundStyle(pal.muted)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(pal.muted)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Divider().overlay(pal.line)
            HealthFoodToggle()
            Text("Por ahora la comida se guarda solo en este teléfono.").font(.caption).foregroundStyle(pal.muted)
        }
    }
    private func goalsText(_ g: Food.DayGoals) -> String {
        if g.isEmpty { return "Sin metas todavía" }
        let parts = [g.protein.map { "\(Food.big($0)) g proteína" }, g.kcal.map { "\(Food.big($0)) kcal" }].compactMap { $0 }
        return parts.joined(separator: " · ") + (g.auto ? " · según tu cuerpo" : " · a mano")
    }
}

// Interruptor de Salud (también para Ajustes).
struct HealthFoodToggle: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var health = HealthFood.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $health.enabled) {
                HStack(spacing: 10) {
                    Image(systemName: "heart.fill").foregroundStyle(pal.accent).frame(width: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Anotar comida en Salud").font(.subheadline.weight(.semibold))
                        Text("Lo que añadís, cambiás o borrás se pasa solo.").font(.caption).foregroundStyle(pal.muted)
                    }
                }
            }
            .tint(pal.accent).frame(minHeight: 44)
            if health.enabled, let n = health.note { Text(n).font(.caption).foregroundStyle(pal.danger) }
        }
    }
}

// Lo mismo para los entrenos de gimnasio.
struct GymHealthToggle: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var health = GymHealth.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $health.enabled) {
                HStack(spacing: 10) {
                    Image(systemName: "dumbbell.fill").foregroundStyle(pal.accent).frame(width: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Anotar entrenos en Salud").font(.subheadline.weight(.semibold))
                        Text("Al terminar, con su hora y su duración. Si eliminás uno, también se quita.").font(.caption).foregroundStyle(pal.muted)
                    }
                }
            }
            .tint(pal.accent).frame(minHeight: 44)
            if health.enabled, let n = health.note { Text(n).font(.caption).foregroundStyle(pal.danger) }
        }
    }
}

struct TotalCell: View {
    @Environment(\.pal) private var pal
    let label: String, value: Double, goal: Double?, unit: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Food.big(value)).font(.title2.bold().monospacedDigit())
                Text(tail).font(.footnote).foregroundStyle(pal.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            if let g = goal, g > 0 { Bar(value: value / g) }
            Text(label).font(.caption).foregroundStyle(pal.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
    private var tail: String { if let g = goal, g > 0 { return "/ \(Food.big(g)) \(unit)" }; return unit }
}
