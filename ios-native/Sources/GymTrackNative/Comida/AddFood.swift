// Ventana "Añadir comida": se elige qué comida es, se buscan los alimentos,
// se escribe solo el peso o la cantidad de cada uno y todo se guarda junto.
// Nada queda anotado hasta Guardar. La lógica está en Food.Draft (Core).
import GymTrackCore
import SwiftUI

enum FoodField: Hashable { case search, other, amount(String), name(String), protein(String), kcal(String) }

@MainActor
final class AddFoodModel: ObservableObject {
    enum Usda: Equatable { case idle, loading, failed(String), done(english: String, foods: [Food.Item]) }
    @Published var draft: Food.Draft
    @Published var query = ""
    @Published var usda: Usda = .idle
    @Published var usdaQuery = ""
    @Published var open: String?                     // fila con las opciones a la vista
    @Published var undo: (id: String, text: String, back: (inout Food.Row) -> Void)?
    @Published var problem: Food.Problem?
    @Published var note = ""
    enum Quick: Hashable { case recent, saved, own }
    @Published var quick = Quick.recent
    @Published var product: ProductEdit?             // la ventana de un producto propio
    @Published var savedEdit = false
    private var search: Task<Void, Never>?
    private var saved = false                        // ya quedó anotado: otro toque no lo repite
    private var lastRepeat = Date.distantPast

    init(_ a: FoodAdd) {
        var d = Food.Draft(FoodStore.shared.log, day: a.day, meal: a.meal)
        if let n = a.start { d.pick(meal: n) }
        d.add(a.items)
        draft = d
    }
    var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    func clearSearch() { query = ""; search?.cancel(); usda = .idle; usdaQuery = "" }
    private func fresh() { undo = nil; note = ""; problem = nil }

    // Las que agregan devuelven el cuadro donde seguir escribiendo.
    func pick(_ f: Food.Item) -> FoodField {
        fresh(); clearSearch(); open = nil
        return .amount(draft.add(f, log: FoodStore.shared.log))
    }
    func newProduct() {
        let n = query.trimmingCharacters(in: .whitespaces)
        product = ProductEdit(name: n.prefix(1).uppercased() + n.dropFirst())
    }
    func editProduct(_ id: String) { if let p = FoodStore.shared.log.foods.first(where: { $0.id == id }) { product = ProductEdit(old: p) } }
    func manual() -> FoodField {
        fresh()
        let id = draft.addManual(query), named = searching
        clearSearch(); open = id
        return named ? .protein(id) : .name(id)
    }
    func repeating(_ list: [Food.Eaten]) {
        // Un segundo toque muy seguido caería sobre otra fila: se ignora.
        guard Date().timeIntervalSince(lastRepeat) > 0.35 else { return }
        lastRepeat = Date()
        fresh(); draft.add(list); Haptics.tap()
    }
    func remove(_ r: Food.Row) {
        fresh()
        draft.update(r.id) { $0.gone = true }
        if open == r.id { open = nil }
        if !r.blank { undo = (r.id, "Quitaste \(r.title)", { $0.gone = false }) }
    }
    func move(_ r: Food.Row, to meal: String) {
        fresh(); open = nil
        draft.move(r.id, to: meal)
        undo = (r.id, "\(r.title) pasa a \(Food.mealWord(meal))", { $0.meal = r.meal; $0.touched = r.touched })
    }
    func undoLast() { if let u = undo { draft.update(u.id, u.back) }; undo = nil }
    func pick(meal: String) { fresh(); open = nil; draft.pick(meal: meal) }

    func searchUsda() {
        let q = query.trimmingCharacters(in: .whitespaces), en = Food.englishQuery(q)
        guard !q.isEmpty else { return }
        search?.cancel()
        usdaQuery = q; usda = .loading
        guard !en.isEmpty, let url = Food.usdaURL(en, key: UsdaKey.value) else { usda = .done(english: en, foods: []); return }
        search = Task {
            var out: Usda
            do {
                let (data, res) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 20))
                let code = (res as? HTTPURLResponse)?.statusCode ?? 0
                if code == 429 || code == 403 {
                    out = .failed("USDA pausó las búsquedas con la clave de prueba. Probá en un rato o poné tu clave propia en Comida › Metas del día.")
                } else if (200..<300).contains(code), let json = try? JSONDecoder().decode(JSON.self, from: data) {
                    out = .done(english: en, foods: Food.parseUsda(json))
                } else { out = .failed("No se pudo conectar con USDA.") }
            } catch {
                out = .failed(Store.shared.online ? "No se pudo conectar con USDA." : "Sin internet. La lista rápida sí funciona sin señal.")
            }
            if !Task.isCancelled, usdaQuery == q { usda = out }
        }
    }

    // Devuelve la fila que falta completar, o nil si quedó guardado.
    func save() -> Bool {
        if saved { return true }
        if let p = draft.problem() {
            problem = p
            if let r = draft.rows.first(where: { $0.id == p.row }) {
                if !draft.isHere(r), let m = r.meal { draft.pick(meal: m) }
                if !r.byAmount { open = r.id }
            }
            return false
        }
        let d = draft
        guard FoodStore.shared.change({ d.commit(to: &$0) }) else {
            problem = Food.Problem(FoodStore.shared.error ?? "No se pudo guardar en el teléfono.")
            return false
        }
        saved = true
        Haptics.success()
        return true
    }
    func saveTemplate(_ name: String) {
        if let p = draft.problem(draft.filled) { problem = p; return }
        var final = ""
        let d = draft
        if FoodStore.shared.change({ final = d.saveTemplate(name, in: &$0) }) { note = "“\(final)” quedó en Mis comidas." }
        else { problem = Food.Problem("No se pudo guardar en el teléfono.") }
    }
}

struct AddFoodSheet: View {
    let add: FoodAdd
    init(_ add: FoodAdd) { self.add = add }
    var body: some View {
        AddFoodBody(add).themed()
            .presentationDetents([.large]).presentationDragIndicator(.visible).presentationCornerRadius(26)
    }
}

private struct AddFoodBody: View {
    private static var demoDone = false
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @StateObject private var m: AddFoodModel
    @FocusState private var focus: FoodField?
    @State private var askLeave = false
    @State private var askWipe = false
    @State private var naming = false
    @State private var tplName = ""
    init(_ add: FoodAdd) { _m = StateObject(wrappedValue: AddFoodModel(add)) }

    var body: some View {
        VStack(spacing: 0) {
            header
            VStack(spacing: 10) {
                if !m.draft.locked { mealMenu }
                if m.draft.isOther { otherField }
                searchField
            }
            .padding(.horizontal, 16).padding(.bottom, 10)
            list
            if focus == nil { footer }
        }
        .background(pal.bg.ignoresSafeArea())
        .interactiveDismissDisabled(m.draft.dirty)
        .onAppear { FoodStore.shared.adding += 1 }
        .onDisappear { FoodStore.shared.adding -= 1 }
        .task {                                             // foto de prueba: recién elegido, con el teclado
            guard Demo.screen == "comida-teclado", let f = Food.byId["tortilla-maiz"] else { return }
            try? await Task.sleep(nanoseconds: 900_000_000)
            go(m.pick(f))
        }
        .task {                                             // foto de prueba: una etiqueta leída
            guard Demo.screen == "comida-etiqueta", !Self.demoDone else { return }
            Self.demoDone = true
            try? await Task.sleep(nanoseconds: 900_000_000)          // que esta ventana termine de subir
            m.product = ProductEdit()
        }
        // Nuevo: queda en la lista, listo para su cantidad. Cambiado: las filas sin guardar toman sus datos.
        .sheet(item: $m.product) { e in
            ProductSheet(edit: e) { food, new in
                guard new else { m.draft.refresh(food); return }
                let f = m.pick(food)
                Task { try? await Task.sleep(nanoseconds: 700_000_000); focus = f }       // cuando la ventana termina de bajar
            }
        }
        .confirmationDialog("¿Salir sin guardar?", isPresented: $askLeave, titleVisibility: .visible) {
            Button("Salir", role: .destructive) { dismiss() }
            Button("Seguir aquí", role: .cancel) {}
        } message: { Text("Lo que cambiaste no queda anotado.") }
        .confirmationDialog("¿Borrar \(m.draft.word)?", isPresented: $askWipe, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) {
                m.draft.shown.forEach { r in m.draft.update(r.id) { $0.gone = true } }
                save()
            }
            Button("Cancelar", role: .cancel) {}
        } message: { Text(m.draft.shown.count == 1 ? "Se borra su alimento." : "Se borran sus \(m.draft.shown.count) alimentos.") }
        .alert("Guardar en Mis comidas", isPresented: $naming) {
            TextField("Nombre", text: $tplName)
            Button("Cancelar", role: .cancel) {}
            Button("Guardar") { m.saveTemplate(tplName) }
        } message: { Text("Nombre para repetirla otro día") }
    }

    // ---------- Arriba ----------
    private var header: some View {
        ZStack {
            VStack(spacing: 1) {
                Text(m.draft.locked ? m.draft.meal : "Añadir comida").font(.headline)
                if m.draft.day != Dates.iso() { Text(Food.dateLabel(m.draft.day)).font(.caption).foregroundStyle(pal.muted) }
            }
            HStack {
                Button(m.searching ? "Volver" : "Cancelar") { back() }.foregroundStyle(pal.muted)
                Spacer()
                // Con el teclado arriba, Guardar queda acá (sin barra sobre el teclado).
                if focus != nil, !m.searching { Button("Guardar") { save() }.fontWeight(.bold).foregroundStyle(pal.accent).disabled(!m.draft.dirty) }
            }
            .frame(minHeight: 44)
        }
        .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 6)
    }
    private var mealMenu: some View {
        Menu {
            ForEach(m.draft.mealNames, id: \.self) { n in
                Button { m.pick(meal: n) } label: {
                    if !m.draft.isOther, Food.sameMeal(n, m.draft.meal) { Label(n, systemImage: "checkmark") } else { Text(n) }
                }
            }
            Divider()
            Button("Otra…") { m.draft.isOther = true; go(.other) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: FoodText.icon(m.draft.current)).foregroundStyle(pal.accent).frame(width: 24)
                Text(m.draft.isOther ? "Otra" : m.draft.meal).font(.headline).foregroundStyle(pal.text)
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.footnote.bold()).foregroundStyle(pal.muted)
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .accessibilityLabel("¿Qué comida es? \(m.draft.current)")
    }
    private var otherField: some View {
        TextField("Nombre (opcional), ej. Pre-entreno", text: $m.draft.otherName)
            .focused($focus, equals: .other).submitLabel(.done).box()
    }
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(pal.muted)
            TextField("Buscar: bistec, arroz, huevo…", text: $m.query)
                .focused($focus, equals: .search).autocorrectionDisabled().submitLabel(.search)
                .onSubmit { if m.searching { m.searchUsda() } }
            if m.searching {
                Button { m.clearSearch() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(pal.muted).frame(width: 36, height: 36) }
                    .buttonStyle(.plain).accessibilityLabel("Borrar búsqueda")
            }
            // A mano siempre: con muchos resultados, el de abajo queda lejos.
            Button { focus = nil; m.newProduct() } label: { Image(systemName: "camera").font(.headline).foregroundStyle(pal.accent).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Producto nuevo, foto de la etiqueta")
        }
        .padding(.leading, 14).padding(.trailing, 6).frame(minHeight: 48)
        .background(pal.panel2, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(focus == .search ? pal.accent : pal.line, lineWidth: 1))
    }

    // ---------- Lista ----------
    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if m.searching { FoodResults(m: m, go: go) } else { rows; QuickFoods(m: m, go: go) }
                }
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 24)
            }
            .closesKeyboard()
            .onChange(of: focus) { _, f in
                guard let id = rowId(f) else { return }
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
    private func rowId(_ f: FoodField?) -> String? {
        switch f { case .amount(let id), .name(let id), .protein(let id), .kcal(let id): return id; default: return nil }
    }
    @ViewBuilder private var rows: some View {
        ForEach(m.draft.rows) { r in
            if m.undo?.id == r.id { undoRow }
            else if !r.gone, m.draft.isHere(r) { FoodRow(row: r, m: m, focus: $focus).id(r.id) }
        }
        if !m.note.isEmpty { Text(m.note).font(.footnote).foregroundStyle(pal.muted) }
        if !m.draft.filled.isEmpty { tools }
    }
    private var undoRow: some View {
        HStack {
            Text(m.undo?.text ?? "").font(.subheadline).foregroundStyle(pal.muted)
            Spacer(minLength: 8)
            Button("Deshacer") { m.undoLast() }.font(.subheadline.weight(.semibold)).foregroundStyle(pal.accent).frame(minHeight: 44)
        }
        .padding(.horizontal, 14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(pal.line, style: .init(lineWidth: 1, dash: [4, 4])))
    }
    private var tools: some View {
        HStack {
            Button { tplName = m.draft.current; naming = true } label: { Label("Guardar en Mis comidas", systemImage: "star") }
                .foregroundStyle(pal.muted)
            Spacer(minLength: 8)
            if m.draft.shown.contains(where: { $0.entryId != nil }) {
                Button("Borrar \(m.draft.word)") { focus = nil; askWipe = true }.foregroundStyle(pal.danger)
            }
        }
        .buttonStyle(.plain).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).frame(minHeight: 44)
    }

    // ---------- Abajo ----------
    private var footer: some View {
        VStack(spacing: 8) {
            if let p = m.problem, p.row == nil { Text(p.text).font(.footnote).foregroundStyle(pal.danger) }
            HStack(spacing: 14) {
                total(Food.big(m.draft.protein) + " g", "proteína")
                total(Food.big(m.draft.kcal), "kcal")
                Button { save() } label: { Text("\(m.draft.wiped ? "Borrar" : "Guardar") \(m.draft.isOther ? "comida" : m.draft.word)") }
                    .buttonStyle(.primary).disabled(!m.draft.dirty)
            }
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
        .background(pal.panel.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(pal.line).frame(height: 1) }
    }
    private func total(_ v: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).font(.headline.monospacedDigit()); Text(label).font(.caption2).foregroundStyle(pal.muted)
        }
        .lineLimit(1).fixedSize().accessibilityElement(children: .combine)
    }

    // ---------- Acciones ----------
    private func go(_ f: FoodField?) {
        // La fila nueva tiene que estar en pantalla antes de pedirle el teclado.
        Task { try? await Task.sleep(nanoseconds: 60_000_000); focus = f }
    }
    private func back() {
        if m.searching { m.clearSearch(); return }
        focus = nil
        if m.draft.dirty { askLeave = true } else { dismiss() }
    }
    private func save() {
        guard m.draft.dirty else { return }
        focus = nil
        if m.save() { dismiss(); return }
        if let id = m.problem?.row, let r = m.draft.rows.first(where: { $0.id == id }) { go(r.byAmount ? .amount(id) : .name(id)) }
    }
}

// ---------- Una fila ----------
private struct FoodRow: View {
    @Environment(\.pal) private var pal
    let row: Food.Row
    @ObservedObject var m: AddFoodModel
    var focus: FocusState<FoodField?>.Binding
    private var isOpen: Bool { m.open == row.id }
    private var bad: Food.Problem? { m.problem?.row == row.id ? m.problem : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                Button { toggle() } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(row.title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                        Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(pal.muted).rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Ver más de este alimento")
                Button { focus.wrappedValue = nil; m.remove(row) } label: {
                    Image(systemName: "xmark").font(.footnote.bold()).foregroundStyle(pal.muted).frame(width: 40, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Quitar \(row.title)")
            }
            HStack(spacing: 8) {
                Text(row.macrosText).font(.caption).foregroundStyle(pal.muted).frame(maxWidth: .infinity, alignment: .leading)
                if row.byAmount {
                    AmountField(text: row.amount, label: "\(row.byQty ? "Cantidad" : "Gramos") de \(row.title)", field: .amount(row.id), focus: focus) { v in
                        if m.problem != nil { m.problem = nil }
                        m.draft.update(row.id) { $0.amount = v; $0.recalc() }
                    }
                    if let u = row.unit { mode(u) } else { Text("g").font(.subheadline).foregroundStyle(pal.muted).padding(.trailing, 8) }
                }
            }
            if let b = bad { Text(b.text).font(.footnote).foregroundStyle(pal.danger) }
            if !row.byAmount, isOpen { manual }
            if isOpen { details }
        }
        .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 8)
        .background(pal.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(bad != nil ? pal.danger : pal.line, lineWidth: 1))
    }
    private func toggle() { withAnimation(.easeOut(duration: 0.18)) { m.open = isOpen ? nil : row.id } }

    // Interruptor chico: g | huevo
    private func mode(_ u: Food.Unit) -> some View {
        HStack(spacing: 0) {
            modeButton("g", on: !row.byQty, label: "Por peso, en gramos") { setMode(false) }
            modeButton(u.short, on: row.byQty, label: "Por cantidad, \(u.many)") { setMode(true) }
        }
        .padding(2).background(pal.panel2, in: Capsule()).overlay(Capsule().stroke(pal.line, lineWidth: 1))
    }
    private func modeButton(_ t: String, on: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.caption.weight(.bold)).lineLimit(1).fixedSize()
                .foregroundStyle(on ? pal.onAccent : pal.muted)
                .padding(.horizontal, 10).frame(minWidth: 34, minHeight: 38)
                .background(on ? pal.accent : .clear, in: Capsule()).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func setMode(_ qty: Bool) {
        guard qty != row.byQty else { return }
        Haptics.tap()
        if m.problem != nil { m.problem = nil }
        m.draft.update(row.id) { $0.setMode(byQty: qty) }
        focus.wrappedValue = .amount(row.id)
    }

    private var manual: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Nombre, ej. Batido de proteína", text: bind(\.what.name)).focused(focus, equals: .name(row.id)).submitLabel(.next)
                .onSubmit { focus.wrappedValue = .protein(row.id) }.box()
            HStack(spacing: 10) {
                number("Proteína (g)", bind(\.proteinText), .protein(row.id), .decimalPad)
                number("Calorías (kcal)", bind(\.kcalText), .kcal(row.id), .numberPad)
            }
        }
        .padding(.trailing, 6)
    }
    private func number(_ label: String, _ text: Binding<String>, _ f: FoodField, _ kb: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(pal.muted)
            TextField("0", text: text).keyboardType(kb).focused(focus, equals: f).box()
        }
    }
    private func bind(_ key: WritableKeyPath<Food.Row, String>) -> Binding<String> {
        Binding(get: { row[keyPath: key] }, set: { v in
            guard v != row[keyPath: key] else { return }
            if m.problem != nil { m.problem = nil }
            m.draft.update(row.id) { $0[keyPath: key] = v; $0.recalc() }
        })
    }
    @ViewBuilder private var details: some View {
        if let f = row.what.food {
            Text(source(f)).font(.caption).foregroundStyle(pal.muted).padding(.trailing, 6)
            if FoodStore.shared.log.foods.contains(where: { $0.id == f.id }) {
                Button { focus.wrappedValue = nil; m.editProduct(f.id) } label: {
                    Label("Cambiar los datos del producto", systemImage: "pencil").font(.footnote.weight(.semibold)).foregroundStyle(pal.accent).frame(minHeight: 40)
                }
                .buttonStyle(.plain)
            }
        }
        if row.entryId != nil {
            Menu {
                ForEach(m.draft.mealNames.filter { !Food.sameMeal($0, m.draft.current) }, id: \.self) { n in Button(n) { focus.wrappedValue = nil; m.move(row, to: n) } }
            } label: {
                Label("Pasar a otro tiempo", systemImage: "arrow.right.arrow.left").font(.footnote.weight(.semibold)).foregroundStyle(pal.accent).frame(minHeight: 40)
            }
        }
    }
    private func source(_ f: Food.Item) -> String {
        var s = "Por 100 g: \(Food.text(f.p)) g proteína · \(Food.text(f.kcal)) kcal · \(Food.text(f.c)) g carbos · \(Food.text(f.f)) g grasa."
        if let u = f.u { s += " \(u.label) pesa cerca de \(Food.text(u.grams)) g." }
        if let n = f.note, !n.isEmpty { s += " \(n)." }
        return s + " " + (f.src ?? Food.builtinSource)
    }
}

// Cuadro del peso o la cantidad: al tocarlo queda vacío, con lo que tenía en
// gris, para escribir el número de una vez. Si no se escribe nada, vuelve.
private struct AmountField: View {
    @Environment(\.pal) private var pal
    let text: String, label: String
    let field: FoodField
    var focus: FocusState<FoodField?>.Binding
    let set: (String) -> Void
    @State private var typing = ""
    @State private var before = ""
    private var on: Bool { focus.wrappedValue == field }

    var body: some View {
        TextField(on && !before.isEmpty ? before : "0", text: $typing)
            .keyboardType(.decimalPad).multilineTextAlignment(.center)
            .font(.body.weight(.bold).monospacedDigit())
            .focused(focus, equals: field)
            .frame(width: 74).frame(minHeight: 44)
            .background(pal.panel2, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? pal.accent : pal.line, lineWidth: on ? 2 : 1))
            .accessibilityLabel(label)
            .onAppear { typing = text }
            .onChange(of: on) { _, now in
                if now { before = text; typing = "" } else { typing = text }
            }
            .onChange(of: typing) { _, t in
                guard on else { return }
                let clean = Self.clean(t)
                if clean != t { typing = clean; return }
                let v = clean.isEmpty ? before : clean
                if v != text { set(v) }
            }
            .onChange(of: text) { _, t in                       // cambió por fuera (peso ↔ cantidad)
                if !on { typing = t } else if t != typing, t != before { before = t; typing = "" }
            }
    }
    // Dígitos y una sola coma o punto.
    private static func clean(_ s: String) -> String {
        var dot = false
        return String(s.filter { c in
            if c == "," || c == "." { defer { dot = true }; return !dot }
            return c.isASCII && c.isNumber
        }.prefix(7))
    }
}

// ---------- Repetir y Mis comidas ----------
private struct PlusRow: View {
    @Environment(\.pal) private var pal
    let title: String, sub: String
    var symbol = "plus"
    var danger = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                    Text(sub).font(.caption).foregroundStyle(pal.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 6)
                Image(systemName: symbol).font(.headline).foregroundStyle(danger ? pal.danger : pal.accent).frame(width: 30)
            }
            .padding(.vertical, 8).frame(minHeight: 52).contentShape(Rectangle())
            .overlay(alignment: .bottom) { Rectangle().fill(pal.line).frame(height: 1) }
        }
        .buttonStyle(.plain)
    }
}

private struct LinkButton: View {
    @Environment(\.pal) private var pal
    let text: String
    var strong = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(strong ? pal.accent : pal.muted)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct NewProductButton: View {
    @Environment(\.pal) private var pal
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label("Producto nuevo con su etiqueta", systemImage: "camera").font(.subheadline.weight(.semibold)).foregroundStyle(pal.accent)
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
private extension Food {
    static func per100(_ f: Item) -> String { "\(text(f.p)) g proteína · \(text(f.kcal)) kcal por 100 g" }
}

private struct QuickFoods: View {
    @Environment(\.pal) private var pal
    @ObservedObject var m: AddFoodModel
    let go: (FoodField?) -> Void
    @ObservedObject private var store = FoodStore.shared
    @State private var pendingDelete: Food.Saved?

    var body: some View {
        let have = Set(m.draft.shown.map { $0.what.name.trimmingCharacters(in: .whitespaces).lowercased() })
        let recent = Array(Food.recent(store.log, limit: 12).filter { !have.contains($0.what.name.trimmingCharacters(in: .whitespaces).lowercased()) }.prefix(6))
        let saved = store.log.saved, own = store.log.foods
        let all: [(AddFoodModel.Quick, String, Bool)] = [(.recent, "Repetir", recent.isEmpty), (.saved, "Mis comidas", saved.isEmpty), (.own, "Mis productos", own.isEmpty)]
        let tabs = all.filter { !$0.2 }.map { ($0.0, $0.1) }
        let tab = tabs.contains { $0.0 == m.quick } ? m.quick : tabs.first?.0 ?? .recent
        VStack(alignment: .leading, spacing: 4) {
            if tabs.count > 1 {
                Segments(options: tabs, selection: Binding(get: { tab }, set: { m.quick = $0; m.savedEdit = false })).padding(.bottom, 4)
            } else if let t = tabs.first {
                Text(t.1).font(.headline)
            } else if m.draft.shown.isEmpty {
                EmptyNote("Buscá cada alimento, poné sus gramos y guardá todo junto.")
            }
            switch tab {
            case .recent: recentList(recent)
            case .saved: savedList(saved)
            case .own: ownList(own)
            }
            NewProductButton { m.newProduct() }
            LinkButton(text: "Escribir un alimento a mano") { go(m.manual()) }
        }
        .padding(.top, 6)
        .confirmationDialog("¿Borrar “\(pendingDelete?.name ?? "")” de Mis comidas?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { if let s = pendingDelete { delete(s) } }
            Button("Cancelar", role: .cancel) {}
        }
    }
    private func recentList(_ list: [Food.Entry]) -> some View {
        ForEach(list) { e in
            PlusRow(title: e.what.name, sub: [e.what.amountText, "\(Food.text(e.what.protein)) g proteína", "\(Food.big(e.what.kcal)) kcal"].filter { !$0.isEmpty }.joined(separator: " · ")) {
                m.repeating([e.what])
            }
        }
    }
    @ViewBuilder private func savedList(_ list: [Food.Saved]) -> some View {
        ForEach(list) { s in
            PlusRow(title: s.name, sub: "\(s.items.count) \(s.items.count == 1 ? "alimento" : "alimentos") · \(Food.big(s.kcal)) kcal",
                    symbol: m.savedEdit ? "trash" : "plus", danger: m.savedEdit) {
                if m.savedEdit { pendingDelete = s } else { m.repeating(s.items) }
            }
        }
        LinkButton(text: m.savedEdit ? "Listo" : "Editar Mis comidas") { m.savedEdit.toggle() }
    }
    @ViewBuilder private func ownList(_ list: [Food.Product]) -> some View {
        ForEach(list) { p in
            PlusRow(title: p.item.n, sub: Food.per100(p.item), symbol: m.savedEdit ? "pencil" : "plus") {
                if m.savedEdit { m.editProduct(p.id) } else { go(m.pick(p.item)) }
            }
        }
        LinkButton(text: m.savedEdit ? "Listo" : "Editar Mis productos") { m.savedEdit.toggle() }
    }
    private func delete(_ s: Food.Saved) {
        store.change { $0.saved.removeAll { $0.id == s.id } }
        if store.log.saved.isEmpty { m.savedEdit = false }
    }
}

// ---------- Resultados ----------
private struct FoodResults: View {
    @Environment(\.pal) private var pal
    @ObservedObject var m: AddFoodModel
    let go: (FoodField?) -> Void
    @ObservedObject private var store = FoodStore.shared
    var body: some View {
        let local = Food.search(m.query, own: store.log.foods.map(\.item))
        let q = m.query.trimmingCharacters(in: .whitespaces)
        VStack(alignment: .leading, spacing: 4) {
            if local.isEmpty { hint("No está en la lista rápida.") }
            ForEach(local) { row($0) }
            if m.usda == .idle || m.usdaQuery != q {
                LinkButton(text: "Buscar «\(q)» en USDA (internet)", strong: true) { m.searchUsda() }
            } else { usda }
            NewProductButton { m.newProduct() }
            LinkButton(text: "¿No aparece? Escribilo a mano") { go(m.manual()) }
        }
    }
    @ViewBuilder private var usda: some View {
        switch m.usda {
        case .idle: EmptyView()
        case .loading:
            HStack(spacing: 10) { ProgressView(); Text("Buscando en USDA…").font(.subheadline).foregroundStyle(pal.muted) }
                .frame(maxWidth: .infinity, minHeight: 52)
        case .failed(let e):
            hint(e, danger: true)
            LinkButton(text: "Intentar de nuevo", strong: true) { m.searchUsda() }
        case .done(let english, let foods):
            Text("USDA, buscado como “\(english)”").font(.subheadline.bold()).padding(.top, 12)
            if foods.isEmpty { hint("USDA no encontró nada. Probá con otra palabra o en inglés.") }
            ForEach(foods) { row($0) }
        }
    }
    private func row(_ f: Food.Item) -> some View {
        PlusRow(title: f.n, sub: (f.id.hasPrefix("propio-") ? "Tuyo · " : "") + Food.per100(f)) { go(m.pick(f)) }
    }
    private func hint(_ t: String, danger: Bool = false) -> some View {
        Text(t).font(.subheadline).foregroundStyle(danger ? pal.danger : pal.muted).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.vertical, 12)
    }
}
