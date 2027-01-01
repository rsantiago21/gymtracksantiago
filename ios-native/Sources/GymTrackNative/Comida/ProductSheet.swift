// Producto propio: con una foto de la etiqueta o escribiendo sus números, se
// guarda para usarlo siempre en Comida. La foto se lee en el mismo iPhone
// (Vision, sin internet) y solo llena los cuadros: nada se guarda hasta
// revisarlos y tocar Guardar. La foto no se guarda. La lógica está en
// Food.Label y Food.label(from:) (Core).
import GymTrackCore
import PhotosUI
import SwiftUI
import Vision

// Con qué se abre: uno guardado para cambiarlo, o nuevo con un nombre propuesto.
struct ProductEdit: Identifiable {
    let id = UUID()
    var old: Food.Product?
    var name = ""
}

enum LabelScanner {
    // Lee la tabla de la foto. Si está acostada, prueba girándola.
    static func read(_ image: UIImage, into form: Food.Label) async -> Food.Label? {
        guard let cg = image.cgImage else { return nil }
        return await Task.detached(priority: .userInitiated) {
            for turn in [CGImagePropertyOrientation.up, .right, .left] {
                if let l = Food.label(from: scraps(cg, turn), into: form) { return l }
            }
            return nil
        }.value
    }
    private static func scraps(_ cg: CGImage, _ turn: CGImagePropertyOrientation) -> [Food.Scrap] {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.recognitionLanguages = ["es-ES", "en-US"]
        req.usesLanguageCorrection = false                     // "corrige" números y abreviaturas
        try? VNImageRequestHandler(cgImage: cg, orientation: turn).perform([req])
        let side = turn == .up ? (Double(cg.width), Double(cg.height)) : (Double(cg.height), Double(cg.width))
        let found = (req.results ?? []).compactMap { o in o.topCandidates(1).first.map { (o, $0.string) } }
        func point(_ p: CGPoint) -> (x: Double, y: Double) { (p.x * side.0, (1 - p.y) * side.1) }
        // Cuánto está torcida la foto: el ángulo del medio de los renglones largos.
        let tilt = found.filter { $0.1.count >= 6 }.map { o, _ in
            let a = point(o.topLeft), b = point(o.topRight)
            return atan2(b.y - a.y, b.x - a.x)
        }.sorted()
        let t = tilt.isEmpty ? 0 : tilt[tilt.count / 2]
        return found.map { o, s in
            let a = point(o.topLeft), b = point(o.bottomLeft)
            let x = (a.x + b.x) / 2, y = (a.y + b.y) / 2
            return Food.Scrap(s, x: x * cos(t) + y * sin(t), y: y * cos(t) - x * sin(t), h: hypot(b.x - a.x, b.y - a.y))
        }
    }
}

struct ProductSheet: View {
    let edit: ProductEdit
    let done: (Food.Item, _ new: Bool) -> Void
    var body: some View {
        ProductBody(edit: edit, done: done).themed()
            .presentationDetents([.large]).presentationDragIndicator(.visible).presentationCornerRadius(26)
    }
}

private struct ProductBody: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    private static var demoDone = false
    let edit: ProductEdit
    let done: (Food.Item, Bool) -> Void
    @State private var form: Food.Label
    private let start: Food.Label
    @State private var photo: UIImage?
    @State private var reading = false
    @State private var status = ""
    @State private var tried = false
    @State private var failed = ""
    @State private var turn = 0
    @State private var asking = false
    @State private var camera = false
    @State private var library = false
    @State private var item: PhotosPickerItem?
    @State private var big = false
    @State private var askLeave = false
    @State private var askDelete = false
    @FocusState private var focus: Food.Label.Field?

    init(edit: ProductEdit, done: @escaping (Food.Item, Bool) -> Void) {
        self.edit = edit; self.done = done
        var l = edit.old.map(Food.Label.init) ?? Food.Label()
        if edit.old == nil { l.name = String(edit.name.prefix(60)) }
        start = l
        _form = State(initialValue: l)
    }

    var body: some View {
        let r = form.read()
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    photoBox
                    fields(r)
                    if edit.old != nil {
                        Text("Lo que ya anotaste queda como estaba.").font(.footnote).foregroundStyle(pal.muted)
                        Button("Borrar este producto", role: .destructive) { focus = nil; askDelete = true }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(pal.danger).frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 24)
            }
            .closesKeyboard()
            // El que se escribe sube, y el que sigue queda a la vista sobre el teclado.
            .onChange(of: focus) { _, f in if let f { withAnimation { proxy.scrollTo(f, anchor: UnitPoint(x: 0.5, y: 0.3)) } } }
            }
            // Escribiendo no se avisa a cada tecla (taparía el cuadro que sigue): solo después de tocar Guardar.
            if focus == nil { footer(r) } else if tried, let t = problem(r) { trouble(t).padding(.vertical, 8).padding(.horizontal, 16) }
        }
        .background(pal.bg.ignoresSafeArea())
        .interactiveDismissDisabled(changed)
        .photosPicker(isPresented: $library, selection: $item, matching: .images)
        .onChange(of: item) { _, i in if let i { load(i) } }
        .fullScreenCover(isPresented: $camera) {
            Camara { img in
                camera = false
                if let img { read(upright(img)) }
            }
            .ignoresSafeArea()
        }
        .confirmationDialog("Foto de la etiqueta", isPresented: $asking) {
            if Camara.available { Button("Tomar foto", action: openCamera) }
            Button("Elegir de Fotos") { item = nil; library = true }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("¿Salir sin guardar?", isPresented: $askLeave, titleVisibility: .visible) {
            Button("Salir", role: .destructive) { dismiss() }
            Button("Seguir aquí", role: .cancel) {}
        } message: { Text(edit.old == nil ? "El producto no queda guardado." : "El producto queda como estaba.") }
        .confirmationDialog("¿Borrar \(edit.old?.item.n ?? "")?", isPresented: $askDelete, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) {
                guard let id = edit.old?.id else { return }
                if FoodStore.shared.change({ $0.foods.removeAll { $0.id == id } }) { dismiss() } else { failed = "No se pudo guardar en el teléfono." }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Sale de tus productos. Lo que ya anotaste queda.") }
        // Al tocar un número queda marcado: lo que se escribe lo cambia.
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { n in
            guard let t = n.object as? UITextField, t.keyboardType == .decimalPad else { return }
            DispatchQueue.main.async { t.selectAll(nil) }
        }
        .task {
            guard Demo.screen == "comida-etiqueta", !Self.demoDone else { return }
            Self.demoDone = true
            read(DemoLabel.image())
        }
    }
    private var changed: Bool { form != start || photo != nil }

    // ---------- Partes ----------
    private var header: some View {
        ZStack {
            Text(edit.old == nil ? "Producto nuevo" : "Editar producto").font(.headline).onTapGesture { focus = nil }
            HStack {
                Button("Cancelar") { focus = nil; if changed { askLeave = true } else { dismiss() } }.foregroundStyle(pal.muted)
                Spacer()
                // Con el teclado arriba, Guardar queda acá.
                if focus != nil { Button("Guardar", action: save).fontWeight(.bold).foregroundStyle(pal.accent) }
            }
            .frame(minHeight: 44)
        }
        .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 6)
    }
    @ViewBuilder private var photoBox: some View {
        if let photo {
            VStack(spacing: 8) {
                Button { withAnimation(.easeOut(duration: 0.18)) { big.toggle() } } label: {
                    Image(uiImage: photo).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: big ? 560 : 210)
                        .background(.black).clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain).accessibilityLabel(big ? "Achicar la foto" : "Agrandar la foto")
                HStack(spacing: 8) { if reading { ProgressView() }; Text(status) }
                    .font(.footnote).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                Button("Otra foto") { focus = nil; asking = true }.font(.footnote.weight(.semibold)).foregroundStyle(pal.muted).frame(minHeight: 36)
            }
        } else {
            Button { focus = nil; asking = true } label: { Label("Foto de la etiqueta", systemImage: "camera") }.buttonStyle(.secondary)
            Text(status.isEmpty ? "Se lee en el iPhone, sin internet, y no se guarda. O escribí los números." : status)
                .font(.footnote).foregroundStyle(pal.muted)
        }
    }
    @ViewBuilder private func fields(_ r: Food.Label.Result) -> some View {
        TextField("Nombre, ej. Galletas de avena", text: $form.name).focused($focus, equals: .name).submitLabel(.done).box()
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(bad(.name, r) ? pal.danger : .clear, lineWidth: 1))
        VStack(alignment: .leading, spacing: 6) {
            Text("Los números de la etiqueta son por").font(.footnote).foregroundStyle(pal.muted)
            Segments(options: [(true, "Porción"), (false, "100 g o ml")], selection: $form.portion)
        }
        Card {
            if form.portion { line("La porción pesa", $form.serving, .serving, r) }
            HStack(spacing: 8) {
                Text("Calorías"); Spacer(minLength: 8)
                box($form.energy, .energy, r, label: "Calorías")
                Segments(options: [(false, "kcal"), (true, "kJ")], selection: $form.kj).frame(width: 104)
            }
            line("Proteína", $form.protein, .protein, r)
            line("Carbohidratos totales", $form.carbs, .carbs, r)
            line("Grasa total", $form.fat, .fat, r)
        }
        Card {
            HStack(spacing: 8) {
                Text("1")
                Menu {
                    ForEach(Food.ownUnits, id: \.self) { u in Button(u) { form.unit = u } }
                } label: {
                    HStack(spacing: 4) { Text(form.unit).fontWeight(.semibold); Image(systemName: "chevron.up.chevron.down").font(.caption2.bold()) }
                        .foregroundStyle(pal.accent).frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Unidad: \(form.unit)")
                Text("pesa"); Spacer(minLength: 8)
                box($form.unitG, .unitG, r, label: "Peso de la unidad", hint: form.portion && form.unit == "porción" && !form.serving.isEmpty ? form.serving : "0")
                Text("g").foregroundStyle(pal.muted)
            }
            Text("Opcional, para anotar 1 o 2 en vez de gramos.").font(.footnote).foregroundStyle(pal.muted)
        }
    }
    private func line(_ label: String, _ text: Binding<String>, _ f: Food.Label.Field, _ r: Food.Label.Result) -> some View {
        HStack(spacing: 8) {
            Text(label); Spacer(minLength: 8)
            box(text, f, r, label: label)
            Text("g").foregroundStyle(pal.muted)
        }
    }
    private func box(_ text: Binding<String>, _ f: Food.Label.Field, _ r: Food.Label.Result, label: String, hint: String = "0") -> some View {
        TextField(hint, text: Binding(get: { text.wrappedValue }, set: { text.wrappedValue = Self.clean($0) }))
            .keyboardType(.decimalPad).multilineTextAlignment(.center).font(.body.weight(.semibold).monospacedDigit())
            .focused($focus, equals: f)
            .frame(width: 84).frame(minHeight: 44)
            .background(pal.panel2, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(bad(f, r) ? pal.danger : focus == f ? pal.accent : pal.line, lineWidth: 1))
            .accessibilityLabel(label).id(f)
    }
    // Dígitos y una sola coma o punto.
    private static func clean(_ s: String) -> String {
        var dot = false
        return String(s.filter { c in
            if c == "," || c == "." { defer { dot = true }; return !dot }
            return c.isASCII && c.isNumber
        }.prefix(7))
    }
    private func bad(_ f: Food.Label.Field, _ r: Food.Label.Result) -> Bool { tried && r.error != nil && r.field == f }

    // Los números se revisan aunque todavía falte el nombre.
    private var numbers: Food.Label.Result { var l = form; l.name = "x"; return l.read(id: "x") }
    private func problem(_ r: Food.Label.Result) -> String? { !failed.isEmpty ? failed : tried ? r.error ?? r.warning : numbers.odd }
    private func trouble(_ t: String) -> some View {
        Text(t).font(.footnote).foregroundStyle(pal.danger).multilineTextAlignment(.center).frame(maxWidth: .infinity)
    }
    // Cómo queda por 100 g, o lo que no cuadra.
    private func footer(_ r: Food.Label.Result) -> some View {
        let started = !(form.energy + form.protein + form.carbs + form.fat).isEmpty
        return VStack(spacing: 8) {
            if let t = problem(r) { trouble(t) }
            else if started, let f = numbers.item {
                Text("Por 100 g: \(Food.text(f.kcal)) kcal · \(Food.text(f.p)) g proteína · \(Food.text(f.c)) g carbos · \(Food.text(f.f)) g grasa")
                    .font(.footnote).foregroundStyle(pal.muted).multilineTextAlignment(.center)
            }
            Button("Guardar producto", action: save).buttonStyle(.primary)
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8).frame(maxWidth: .infinity)
        .background(pal.panel.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(pal.line).frame(height: 1) }
    }

    // ---------- Acciones ----------
    private func openCamera() {
        if Camara.denied { status = "GymTrack no tiene permiso para usar la cámara. Dáselo en Ajustes del iPhone > GymTrack."; return }
        camera = true
    }
    private func load(_ i: PhotosPickerItem) {
        Task {
            let data = try? await i.loadTransferable(type: Data.self)
            let img = await Task.detached { data.flatMap { Fotos.shrink($0, side: 2800) } }.value
            item = nil
            if let img { read(img) } else { status = "No se pudo abrir esa foto. Probá con otra." }
        }
    }
    // Derecha y de un tamaño que se lea bien.
    private func upright(_ image: UIImage) -> UIImage {
        let w = image.size.width * image.scale, h = image.size.height * image.scale, k = min(1, 2800 / max(w, h, 1))
        let size = CGSize(width: (w * k).rounded(), height: (h * k).rounded())
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
    private func read(_ image: UIImage) {
        turn += 1
        let mine = turn
        photo = image; big = false; reading = true; status = "Leyendo la etiqueta…"; failed = ""
        Task {
            let l = await LabelScanner.read(image, into: form)
            guard mine == turn else { return }
            reading = false
            if var l { l.name = form.name; form = l; status = "Leída. Compará cada número con la foto antes de guardar."; Haptics.success() }
            else { status = "No se ve una tabla nutricional. Probá más de cerca y con buena luz, o escribí los números." }
        }
    }
    private func save() {
        tried = true; failed = ""
        let r = edit.old.map { form.read(id: $0.id) } ?? form.read()
        guard let food = r.item else {
            focus = nil
            let f = r.field
            Task { try? await Task.sleep(nanoseconds: 60_000_000); focus = f }
            return
        }
        focus = nil
        let p = Food.Product(food, per: r.per, createdAt: edit.old?.createdAt ?? (Date().timeIntervalSince1970 * 1000).rounded())
        guard FoodStore.shared.change({ log in
            if let i = log.foods.firstIndex(where: { $0.id == p.id }) { log.foods[i] = p } else { log.foods.insert(p, at: 0) }
        }) else { failed = FoodStore.shared.error ?? "No se pudo guardar en el teléfono."; return }
        Haptics.success()
        done(food, edit.old == nil)
        dismiss()
    }
}

// Una etiqueta dibujada, un poco torcida, para probar la lectura en el iPhone simulado.
@MainActor
private enum DemoLabel {
    static func image() -> UIImage {
        let rows = [("Tamaño de la porción", "30 g"), ("Porciones por envase", "10"), ("Energía", "586 kJ (140 kcal)"), ("Grasa total", "5,5 g"), ("Grasa saturada", "2,4 g"),
                    ("Sodio", "95 mg"), ("Carbohidratos totales", "20 g"), ("Azúcares", "9 g"), ("Proteína", "2,5 g")]
        let size = CGSize(width: 1200, height: 1300), f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { c in
            UIColor(white: 0.82, alpha: 1).setFill(); c.fill(CGRect(origin: .zero, size: size))
            c.cgContext.translateBy(x: 40, y: 110); c.cgContext.rotate(by: -0.05)
            UIColor.white.setFill(); c.fill(CGRect(x: 40, y: 0, width: 1040, height: 1080))
            func put(_ t: String, _ x: CGFloat, _ y: CGFloat, bold: Bool = false) {
                (t as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: 44, weight: bold ? .heavy : .regular), .foregroundColor: UIColor.black])
            }
            put("Información nutricional", 80, 40, bold: true)
            for (i, r) in rows.enumerated() { put(r.0, 80, 140 + CGFloat(i) * 96); put(r.1, 700, 140 + CGFloat(i) * 96, bold: true) }
        }
    }
}
