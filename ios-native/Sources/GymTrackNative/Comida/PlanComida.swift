// Plan de comida: la tarjeta dentro de Comida y la ventana. La app pregunta cuántas
// comidas y qué no comés, o lee un plan pegado como texto. Cada comida se cambia o se
// anota con un toque. Las cuentas están en Core (MealPlan, MealText), igual que en la web.
import GymTrackCore
import SwiftUI

private func whole(_ v: Double) -> String { Food.big(v, max: 0) }

// ---------- La tarjeta dentro de Comida ----------
struct PlanCard: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = FoodStore.shared
    @Binding var open: Bool

    var body: some View {
        let d = store.planDay(), m = d.flatMap { Food.nextPlanned($0) }
        VStack(alignment: .leading, spacing: 10) {
            if store.log.plan != nil { AddedLine() }
            Card {
                HStack(spacing: 10) {
                    Button { open = true } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "list.bullet.clipboard").foregroundStyle(pal.accent).frame(width: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(m.map { "Plan: \(Food.mealWord($0.name))" } ?? "Plan de comida").font(.subheadline.weight(.semibold))
                                Text(sub(d, m)).font(.caption).foregroundStyle(pal.muted).multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 6)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint("Ver el plan de comida")
                    if let m { SmallButton("Añadir") { store.addPlanned(m.name) }.accessibilityLabel("Añadir \(Food.mealWord(m.name)) del plan") }
                    else { Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(pal.muted) }
                }
            }
        }
        .sheet(isPresented: $open) { PlanSheet() }
        .onDisappear { store.forgetPlanned() }
    }
    private func sub(_ d: Food.PlanDay?, _ m: Food.PlannedMeal?) -> String {
        guard let d else { return "Comidas para cada día que llegan a tu meta" }
        if !d.missing.isEmpty { return "Faltan datos para tu meta" }
        if let m { return "\(m.label) · \(whole(m.kcal)) kcal" }
        return d.empty ? "Nada para hoy" : "Ya anotaste todo lo de hoy"
    }
}

// Lo último que se anotó desde el plan, con Deshacer.
private struct AddedLine: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = FoodStore.shared
    var body: some View {
        if let a = store.planned, a.day == Dates.iso(), store.log.entries.contains(where: { $0.id == a.ids.first }) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").font(.footnote.bold())
                Text("Quedó anotado: \(Food.mealWord(a.name)).").font(.subheadline.weight(.semibold))
                Spacer(minLength: 6)
                Button("Deshacer") { store.undoPlanned() }.font(.subheadline).foregroundStyle(pal.muted).frame(minHeight: 44)
            }
            .foregroundStyle(pal.accent)
        }
    }
}

// ---------- La ventana ----------
private enum PlanView { case start, ask, day, text, review }

struct PlanSheet: View {
    @ObservedObject private var store = FoodStore.shared
    @State private var view: PlanView
    @State private var ask: Food.MealPlan               // las respuestas, antes de guardarlas
    @State private var read = Food.ReadPlan(days: [])   // lo leído de un texto, para revisar
    @State private var problem = ""

    init() {
        let plan = FoodStore.shared.log.plan
        let demo: [String: PlanView] = ["comida-plan-preguntas": .ask, "comida-plan-texto": .text, "comida-plan-revisar": .review]
        let first = demo[Demo.screen] ?? (plan == nil ? .start : .day)
        _view = State(initialValue: first)
        var a = plan ?? Food.MealPlan()
        if first == .ask { a.avoid = ["cerdo"]; a.words = "aguacate, brocli" }
        _ask = State(initialValue: a)
        if first == .review { _read = State(initialValue: Food.MealText.read(plan: PlanTextBox.sample)) }
    }

    var body: some View {
        SheetPage("Plan de comida") {
            switch view {
            case .start: start
            case .ask: PlanQuestions(ask: $ask, problem: problem, back: { go(.start) }, done: make)
            case .day: PlanDayView(change: { go(.start) })
            case .text: PlanTextBox(back: { go(.start) }) { read = $0; go(.review) }
            case .review: PlanReview(read: $read, problem: problem, back: { go(.text) }, done: use)
            }
        }
        .id(view)                                       // cada página empieza desde arriba
    }
    private func go(_ v: PlanView) { Keyboard.close(); problem = ""; view = v }

    @ViewBuilder private var start: some View {
        if store.log.plan != nil { BackLink { go(.day) } }
        Text("¿Cómo querés armarlo?").font(.headline)
        way("Según mi meta", "La app elige las comidas y las cantidades", "target") { go(.ask) }
        way("Pegar un plan", "Un texto con los días, las comidas y los alimentos", "doc.on.clipboard") { go(.text) }
    }
    private func way(_ title: String, _ sub: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Card { WayRow(title: title, sub: sub, symbol: symbol) } }.buttonStyle(.plain)
    }

    private func make() {
        var next = ask
        next.kind = .auto; next.words = next.words.trimmingCharacters(in: .whitespacesAndNewlines); next.swaps = [:]
        next.text = store.log.plan?.text
        var log = store.log
        log.plan = next
        // Se prueba con mañana: lo que ya se comió hoy no cuenta.
        guard let d = Food.planDay(log, db: Store.shared.db, day: Food.shift(Dates.iso(), 1)), d.goal != nil else { problem = "Primero completá tu meta, arriba."; return }
        if d.empty { problem = "Con todo lo que no comés no alcanza para armar un plan."; return }
        save(next)
    }
    private func use() {
        guard !read.items.isEmpty, read.left == 0 else { return }
        var next = store.log.plan ?? Food.MealPlan()
        next.kind = .text; next.text = read.plan()
        if save(next) { PlanTextBox.forget() }
    }
    @discardableResult private func save(_ p: Food.MealPlan) -> Bool {
        guard store.setPlan(p) else { problem = store.error ?? "No se pudo guardar en el teléfono."; return false }
        Haptics.success(); ask = p; go(.day)
        return true
    }
}

private struct WayRow: View {
    @Environment(\.pal) private var pal
    let title: String, sub: String, symbol: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(pal.accent).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(sub).font(.footnote).foregroundStyle(pal.muted).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(pal.muted)
        }
        .frame(minHeight: 54).contentShape(Rectangle())
    }
}
private struct BackLink: View {
    @Environment(\.pal) private var pal
    let action: () -> Void
    var body: some View {
        Button(action: action) { Label("Volver", systemImage: "chevron.left").font(.subheadline.weight(.semibold)).frame(minHeight: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(pal.muted)
    }
}
private struct Note: View {
    @Environment(\.pal) private var pal
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.footnote).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true) }
}
private struct ProblemLine: View {
    @Environment(\.pal) private var pal
    let text: String
    var body: some View {
        if !text.isEmpty { Text(text).font(.footnote.weight(.semibold)).foregroundStyle(pal.danger).fixedSize(horizontal: false, vertical: true) }
    }
}

// La meta que usa el plan, con su botón para cambiarla.
private struct GoalLine: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = FoodStore.shared
    @ObservedObject private var app = Store.shared
    @State private var showGoals = false
    var body: some View {
        let t = store.targets, eff = Food.effectiveGoals(store.log.goals, t), g = Food.planGoal(eff, t), cut = Food.cutText(t)
        Card {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(g.map { "\(whole($0.kcal)) kcal · \(whole($0.protein)) g proteína" } ?? "Falta tu meta").font(.subheadline.weight(.semibold))
                    Text(g == nil ? t.missing.joined(separator: ", ") : !eff.auto ? "Tu meta, puesta a mano" : cut.isEmpty ? "Tu meta: \(t.goal.label.lowercased())" : cut)
                        .font(.caption).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                SmallButton(g == nil ? "Completar" : "Cambiar") { showGoals = true }.accessibilityHint("Abrir las metas del día")
            }
        }
        .sheet(isPresented: $showGoals) { FoodGoalsSheet() }
    }
}

// ---------- Preguntas ----------
private struct PlanQuestions: View {
    @Environment(\.pal) private var pal
    @Binding var ask: Food.MealPlan
    let problem: String
    let back: () -> Void, done: () -> Void
    private let gap: CGFloat = 8

    var body: some View {
        BackLink(action: back)
        GoalLine()
        question("¿Cuántas comidas hacés al día?") {
            HStack(spacing: gap) { ForEach(Food.planMealCounts, id: \.self) { n in Pill("\(n)", on: ask.meals == n, wide: true) { ask.meals = n } } }
        }
        question("¿Qué no comés?") {
            Flow(gap: gap) { ForEach(Food.avoidGroups) { g in Pill(g.label, on: ask.avoid.contains(g.id)) { flip(g.id) } } }
            TextField("Otros: aguacate, tomate…", text: $ask.words).autocorrectionDisabled().submitLabel(.done).box()
            if !words.isEmpty { Note(words) }
        }
        question("¿Cómo comés estos días?") {
            HStack(spacing: gap) {
                Pill("Cocino", on: !ask.easy, wide: true) { ask.easy = false }
                Pill("Ando fuera", on: ask.easy, wide: true) { ask.easy = true }
            }
        }
        ProblemLine(text: problem)
        Button("Ver mi plan") { Keyboard.close(); done() }.buttonStyle(.primary)
        Note("Si tenés una alergia, revisá cada comida antes de comerla.")
    }
    private func question<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) { Text(title).font(.headline); content() }.padding(.top, 4)
    }
    private func flip(_ id: String) { if let i = ask.avoid.firstIndex(of: id) { ask.avoid.remove(at: i) } else { ask.avoid.append(id) } }
    // Qué se saca con lo escrito, o que no está en la lista.
    private var words: String {
        let list = Food.avoidWords(ask.words), lost = list.filter(\.foods.isEmpty).map { "«\($0.text)»" }
        var out: [String] = []
        for f in list.flatMap(\.foods) where !out.contains(Food.short(f.n)) { out.append(Food.short(f.n)) }
        let used = out.isEmpty ? "" : "No se usa: \(out.prefix(6).joined(separator: ", "))\(out.count > 6 ? " y \(out.count - 6) más" : "")."
        let missing = lost.isEmpty ? "" : "\(lost.joined(separator: ", ")) no está en los alimentos de la app."
        return [used, missing].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

private struct Pill: View {
    @Environment(\.pal) private var pal
    let text: String, on: Bool, wide: Bool, action: () -> Void
    init(_ text: String, on: Bool, wide: Bool = false, action: @escaping () -> Void) { self.text = text; self.on = on; self.wide = wide; self.action = action }
    var body: some View {
        Button { Haptics.tap(); action() } label: {
            Text(text).font(.subheadline.weight(on ? .bold : .medium)).lineLimit(1)
                .foregroundStyle(on ? pal.onAccent : pal.text)
                .padding(.horizontal, 16).frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
                .background(on ? pal.accent : pal.panel2, in: Capsule())
                .overlay(Capsule().stroke(on ? .clear : pal.line, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

// Uno al lado del otro; el que no cabe pasa al renglón de abajo.
private struct Flow: Layout {
    var gap: CGFloat = 8
    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (at: [CGPoint], size: CGSize) {
        var at: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0, right: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x > 0, x + z.width > width { x = 0; y += tall + gap; tall = 0 }
            at.append(CGPoint(x: x, y: y))
            x += z.width + gap; tall = max(tall, z.height); right = max(right, x - gap)
        }
        return (at, CGSize(width: right, height: y + tall))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { rows(proposal.width ?? .infinity, subviews).size }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, p) in zip(subviews, rows(b.width, subviews).at) { s.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) }
    }
}

// ---------- Un día ----------
private struct PlanDayView: View {
    @Environment(\.pal) private var pal
    @ObservedObject private var store = FoodStore.shared
    @ObservedObject private var app = Store.shared
    let change: () -> Void
    @State private var date = Dates.iso()
    private let ahead = 6                                // hasta una semana, contando hoy

    var body: some View {
        nav
        if let d = store.planDay(date) {
            if !d.missing.isEmpty { GoalLine() }
            else if d.empty { EmptyNote(store.log.plan?.kind == .text ? "Tu plan no tiene comidas para este día." : "Con todo lo que no comés no alcanza para armar un plan.") }
            else { plan(d) }
        }
        Button("Cambiar el plan", action: change).buttonStyle(.secondary)
        Note("Son estimaciones, no una indicación médica.").frame(maxWidth: .infinity)
    }
    private var isToday: Bool { date == Dates.iso() }

    private var nav: some View {
        let today = Dates.iso()
        return HStack {
            arrow("chevron.left", "Día anterior", off: date <= today) { date = max(today, Food.shift(date, -1)) }
            Button { date = today } label: {
                Text(date == Food.shift(today, 1) ? "Mañana" : Food.dateLabel(date)).font(.headline).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint(isToday ? "" : "Volver a hoy")
            arrow("chevron.right", "Día siguiente", off: date >= Food.shift(today, ahead)) { date = min(Food.shift(today, ahead), Food.shift(date, 1)) }
        }
        .padding(4).background(pal.panel2, in: Capsule())
    }
    private func arrow(_ symbol: String, _ label: String, off: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: { Image(systemName: symbol).font(.headline).frame(width: 52, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(off ? pal.muted.opacity(0.35) : pal.accent).disabled(off).accessibilityLabel(label)
    }

    @ViewBuilder private func plan(_ d: Food.PlanDay) -> some View {
        let had = isToday && !d.eaten.names.isEmpty
        Card {
            HStack(alignment: .top, spacing: 18) {
                TotalCell(label: had ? "proteína, con lo anotado" : "proteína del plan", value: d.protein.rounded(), goal: d.goal?.protein, unit: "g")
                TotalCell(label: had ? "calorías, con lo anotado" : "calorías del plan", value: d.kcal, goal: d.goal?.kcal, unit: "kcal")
            }
            ForEach(notes(d), id: \.self) { Note($0) }
        }
        AddedLine()
        ProblemLine(text: store.error ?? "")
        ForEach(d.meals) { m in meal(m) }
    }
    private func notes(_ d: Food.PlanDay) -> [String] {
        var out: [String] = []
        let p = store.log.plan, cut = Food.cutText(d.targets)
        if d.auto, d.targets.ok, !cut.isEmpty { out.append(cut) }
        if let g = d.goal {
            if g.raised { out.append("Tu meta a mano está por debajo de tu gasto en reposo: el plan usa \(whole(g.kcal)) kcal.") }
            if let p, p.kind == .auto {
                if d.kcal < g.kcal * 0.93 { out.append("Con \(p.meals) comidas el plan no llega a tus calorías. Probá con más comidas al día.") }
                if d.protein < g.protein * 0.9 { out.append("Con lo que comés, el plan se queda corto de proteína.") }
            }
        }
        return out
    }

    @ViewBuilder private func meal(_ m: Food.PlannedMeal) -> some View {
        Card {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: FoodText.icon(m.name)).foregroundStyle(m.done ? pal.muted : pal.accent).frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.name).font(.headline).foregroundStyle(m.done ? pal.muted : pal.text)
                    if m.done {
                        Label("Anotado: \(logged(m))", systemImage: "checkmark").font(.caption).foregroundStyle(pal.muted)
                    } else {
                        if !m.title.isEmpty { Text(m.title).font(.subheadline) }
                        Text("\(whole(m.kcal)) kcal · \(whole(m.protein)) g proteína").font(.caption).foregroundStyle(pal.muted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                if isToday, !m.done, !m.items.isEmpty {
                    SmallButton("Añadir") { store.addPlanned(m.name) }.accessibilityLabel("Añadir \(Food.mealWord(m.name)) a lo de hoy")
                }
            }
            if !m.done {
                ForEach(Array(m.items.enumerated()), id: \.offset) { _, e in line(e) }
                if m.options > 1 {
                    Button { swap(m.name) } label: {
                        Label("Cambiar", systemImage: "arrow.triangle.2.circlepath").font(.footnote.weight(.semibold)).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(pal.muted).padding(.leading, 34).accessibilityLabel("Cambiar \(Food.mealWord(m.name)) por otro plato")
                }
            }
        }
    }
    private func line(_ e: Food.Eaten) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(e.name).font(.subheadline)
            Spacer(minLength: 10)
            Text(amount(e)).font(.subheadline.monospacedDigit()).foregroundStyle(pal.muted).multilineTextAlignment(.trailing)
        }
        .padding(.leading, 34)
        .accessibilityElement(children: .combine)
    }
    private func amount(_ e: Food.Eaten) -> String {
        let a = e.amountText
        if a.isEmpty { return "\(whole(e.kcal)) kcal" }
        if (e.qty ?? 0) > 0, let g = e.grams { return "\(a) · \(Food.text(g)) g" }
        return a
    }
    private func logged(_ m: Food.PlannedMeal) -> String {
        store.log.entries.filter { $0.date == date && Food.sameMeal($0.mealName, m.name) }.map { Food.short($0.what.name) }.joined(separator: ", ")
    }
    private func swap(_ meal: String) {
        guard var p = store.log.plan, let next = Food.nextDish(date, p, meal: meal) else { return }
        p.swaps[date, default: [:]][meal] = next
        if store.setPlan(p) { Haptics.tap() }
    }
}

// ---------- Pegar un plan ----------
struct PlanTextBox: View {
    @Environment(\.pal) private var pal
    private static let key = "gymtrack_plan_comida_texto"     // lo escrito no se pierde si se cierra la ventana
    static func forget() { UserDefaults.standard.removeObject(forKey: key) }
    static let sample = "Lunes a viernes\nDesayuno: 3 huevos, 2 tortillas, 1 banano\nAlmuerzo: 180 g de pollo, 200 g de arroz, ensalada de tomate\nCena: 150 g de atún, 2 rebanadas de pan, sopa azteca\n\nSábado y domingo\nDesayuno: 1 taza de avena, 250 ml de leche\nCena: sopa azteca"
    private static let example = "Lunes a viernes\nDesayuno: 3 huevos, 2 tortillas\nAlmuerzo: 180 g de pollo, 200 g de arroz\nCena: 150 g de atún, 2 rebanadas de pan\n\nSábado y domingo\n…"

    let back: () -> Void, onRead: (Food.ReadPlan) -> Void
    @AppStorage(PlanTextBox.key) private var text = ""
    @State private var problem = ""
    @State private var reading = false
    @FocusState private var writing: Bool

    var body: some View {
        BackLink(action: back)
        Note("Un alimento por renglón o separados por comas, con su cantidad.")
        TextEditor(text: $text)
            .font(.body).focused($writing).autocorrectionDisabled().scrollContentBackground(.hidden)
            .padding(8).frame(height: 260)
            .background(alignment: .topLeading) {
                if text.isEmpty {
                    Text(Self.example).foregroundStyle(pal.muted.opacity(0.7)).padding(.horizontal, 13).padding(.vertical, 16).accessibilityHidden(true)
                }
            }
            .background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(writing ? pal.accent : pal.line, lineWidth: 1))
            .accessibilityLabel("Texto del plan de comida")
            .onChange(of: text) { _, t in if t.count > 12000 { text = String(t.prefix(12000)) } }
        ProblemLine(text: problem)
        Button(action: read) { if reading { ProgressView().tint(pal.onAccent) } else { Text("Pasar al plan") } }.buttonStyle(.primary).disabled(reading)
    }
    private func read() {
        guard !reading else { return }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { problem = "Pegá o escribí el plan primero."; writing = true; return }
        Keyboard.close(); problem = ""; reading = true
        let words = text, own = FoodStore.shared.log.foods.map(\.item)
        Task {
            // Fuera de la pantalla: un plan largo tarda un poco.
            let r = await Task.detached(priority: .userInitiated) { Food.MealText.read(plan: words, own: own) }.value
            reading = false
            if r.items.isEmpty { problem = "No encontré comidas ahí. Poné el nombre de cada una: Desayuno: 3 huevos." } else { onRead(r) }
        }
    }
}

// ---------- Revisar lo leído ----------
private struct PlanReview: View {
    @Environment(\.pal) private var pal
    @Binding var read: Food.ReadPlan
    let problem: String
    let back: () -> Void, done: () -> Void
    @State private var pick: Food.ReadItem?

    var body: some View {
        let left = read.left, count = read.items.count
        BackLink(action: back)
        Text(lead(left, count)).font(.headline).fixedSize(horizontal: false, vertical: true)
        ForEach(Array(read.days.enumerated()), id: \.offset) { _, d in day(d) }
        ProblemLine(text: problem)
        Button("Usar este plan", action: done).buttonStyle(.primary).disabled(left > 0 || count == 0)
            .sheet(item: $pick) { i in PickFood(item: i) { change in read.resolve(i, change) } }
    }
    private func lead(_ left: Int, _ n: Int) -> String {
        left == 0 ? "Todo listo. Dale una mirada y usalo." : left == 1 ? "Falta revisar 1 de \(n) alimentos. Está marcado." : "Faltan revisar \(left) de \(n) alimentos. Están marcados."
    }
    private func day(_ d: Food.ReadDay) -> some View {
        let list = d.meals.flatMap(\.items).filter(\.ready).map(\.eaten)
        return Card {
            SectionTitle(d.title, note: "\(whole(list.reduce(0) { $0 + $1.kcal })) kcal · \(whole(list.reduce(0) { $0 + $1.protein })) g")
            ForEach(Array(d.meals.enumerated()), id: \.offset) { _, m in
                Text(m.name).font(.footnote.weight(.bold)).foregroundStyle(pal.muted).padding(.top, 4)
                ForEach(m.items) { i in
                    ReviewRow(item: i, grams: grams(i), pick: { Keyboard.close(); pick = i }, remove: { Keyboard.close(); withAnimation { read.remove(i.id) } })
                }
            }
        }
    }
    private func grams(_ i: Food.ReadItem) -> Binding<Double?> {
        Binding(get: { i.grams }, set: { v in
            guard v != i.grams else { return }
            read.update { if $0.id == i.id { $0.grams = v.flatMap { $0 > 0 ? min(5000, $0) : nil }; $0.qty = nil; $0.about = false; $0.sure = true } }
        })
    }
}

private struct ReviewRow: View {
    @Environment(\.pal) private var pal
    let item: Food.ReadItem
    @Binding var grams: Double?
    let pick: () -> Void, remove: () -> Void

    var body: some View {
        let name = item.hand != nil ? item.text : item.food?.n
        HStack(spacing: 8) {
            Button(action: pick) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name ?? item.text).font(.subheadline.weight(.semibold))
                    if let said = said(name) { Text("«\(said)»").font(.caption).foregroundStyle(pal.muted) }
                    if !why.isEmpty { Text(why).font(.caption.weight(.semibold)).foregroundStyle(item.ready ? pal.accent : pal.danger) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint("Elegir otro alimento")
            if item.food != nil, item.hand == nil {
                NumberField(placeholder: "0", value: $grams, width: 70, limit: 5000).accessibilityLabel("Gramos de \(name ?? item.text)")
                Text("g").font(.subheadline).foregroundStyle(pal.muted)
            }
            Button(action: remove) { Image(systemName: "xmark").font(.footnote.bold()).foregroundStyle(pal.muted).frame(width: 36, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Quitar \(item.text)")
        }
        .padding(.leading, item.ready ? 0 : 10)
        .overlay(alignment: .leading) { if !item.ready { RoundedRectangle(cornerRadius: 2).fill(pal.danger).frame(width: 3) } }
    }
    private func said(_ name: String?) -> String? {
        guard item.hand == nil, let name, name.lowercased() != item.text.lowercased() else { return nil }
        return item.text
    }
    private var why: String {
        if let h = item.hand { return "\(whole(h.kcal)) kcal · \(Food.text(h.protein)) g proteína" }
        if item.food == nil { return "No lo encontré: elegí cuál es" }
        if (item.grams ?? 0) <= 0 { return "Falta el peso" }
        return !item.sure ? "¿Es este?" : item.about ? "Peso aproximado" : ""
    }
}

// Elegir qué alimento es, o poner sus números.
private struct PickFood: View {
    @Environment(\.dismiss) private var dismiss
    let item: Food.ReadItem
    let resolve: ((inout Food.ReadItem) -> Void) -> Void
    var body: some View {
        SheetPage("Elegir alimento") {
            PickFoodBody(item: item) { change in resolve(change); Haptics.success(); dismiss() }
        }
    }
}
private struct PickFoodBody: View {
    @Environment(\.pal) private var pal
    let item: Food.ReadItem
    let done: ((inout Food.ReadItem) -> Void) -> Void
    @State private var query = ""
    @State private var byHand = false
    @State private var protein: Double?
    @State private var kcal: Double?
    @FocusState private var searching: Bool

    var body: some View {
        Note("En tu plan: «\(item.text)»")
        if byHand {
            HStack(spacing: 12) { number("Proteína (g)", $protein, false); number("Calorías (kcal)", $kcal, true) }
            Button("Listo") { hand() }.buttonStyle(.primary).disabled((protein ?? 0) <= 0 && (kcal ?? 0) <= 0)
            Button("Buscarlo en la lista") { byHand = false }.buttonStyle(.secondary)
        } else {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(pal.muted)
                TextField("Buscar el alimento", text: $query).focused($searching).autocorrectionDisabled().submitLabel(.search)
            }
            .box()
            .task { query = item.food == nil ? Self.bare(item.text) : ""; try? await Task.sleep(nanoseconds: 450_000_000); searching = true }
            let found = Food.search(query, limit: 8, own: FoodStore.shared.log.foods.map(\.item))
            ForEach(found) { f in row(f) }
            if found.isEmpty, !query.trimmingCharacters(in: .whitespaces).isEmpty { EmptyNote("No está en la lista.") }
            Button("Poner sus números") { Keyboard.close(); byHand = true }.buttonStyle(.secondary)
        }
    }
    private static func bare(_ t: String) -> String {
        t.replacingOccurrences(of: "[\\d.,/]+\\s*(g|gr|ml|kg)?\\b", with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespaces)
    }
    private func row(_ f: Food.Item) -> some View {
        Button { choose(f) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(f.n).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                Text("\(Food.text(f.p)) g proteína · \(Food.text(f.kcal)) kcal por 100 g").font(.caption).foregroundStyle(pal.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
            .overlay(alignment: .bottom) { Rectangle().fill(pal.line).frame(height: 1) }
        }
        .buttonStyle(.plain)
    }
    private func number(_ label: String, _ v: Binding<Double?>, _ integer: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(pal.muted)
            NumberField(placeholder: "0", value: v, integer: integer, limit: 9999)
        }
    }
    private func choose(_ f: Food.Item) {
        done { i in
            let c = Food.MealText.choose(i.text, f)
            i.food = f; i.sure = true; i.hand = nil
            i.grams = c.grams ?? i.grams; i.qty = c.qty; i.about = c.about
        }
    }
    private func hand() {
        let p = max(0, protein ?? 0), k = max(0, kcal ?? 0).rounded()
        done { i in i.food = nil; i.hand = Food.Macros(protein: p, kcal: k) }
    }
}
