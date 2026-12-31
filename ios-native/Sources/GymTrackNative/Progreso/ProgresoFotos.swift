// Fotos y medidas: la tarjeta, un registro nuevo, verlo y comparar dos fechas
// (js/features/progress/photos.js).
import GymTrackCore
import PhotosUI
import SwiftUI

struct FotosCard: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var fotos = Fotos.shared
    @Environment(\.pal) private var pal
    var body: some View {
        let entries = fotos.entries, sub = PhotoLog.subtitle(entries.first), nav = ProgresoNav.shared
        Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Fotos y medidas").font(.title3.bold())
                    Text(sub.text).font(.footnote).foregroundStyle(sub.due ? pal.orange : pal.muted)
                }
                Spacer(minLength: 8)
                Button { nav.sheet = .registro(nil) } label: { Label("Nuevo", systemImage: "plus") }.buttonStyle(SecondaryButton(wide: false))
            }
            if entries.isEmpty {
                EmptyNote("Sacate una foto y anotá tus medidas hoy. En un mes las comparás lado a lado. Las fotos se guardan solo en este teléfono.")
            } else {
                strip(entries)
                if entries.count > 1 { Button("Comparar dos fechas") { nav.sheet = .comparar }.buttonStyle(.primary) } else {
                    EmptyNote("Con un segundo registro vas a poder compararlos lado a lado.")
                }
            }
        }
    }
    private func strip(_ entries: [PhotoLog.Entry]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 10) {
                ForEach(entries) { e in
                    Button { ProgresoNav.shared.sheet = .fotos(e.date) } label: { thumb(e) }.buttonStyle(.plain)
                        .accessibilityLabel("Registro del \(BodySummary.longDate(e.date))")
                }
            }
        }
        .frame(height: 146)
    }
    private func thumb(_ e: PhotoLog.Entry) -> some View {
        VStack(spacing: 5) {
            Group {
                if let p = e.cover { FotoView(date: e.date, pose: p, side: 360) } else {
                    ZStack { pal.panel2; Image(systemName: "ruler").font(.title2).foregroundStyle(pal.muted) }
                }
            }
            .frame(width: 90, height: 118).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .topTrailing) {
                if e.poses.count > 1 { Text("\(e.poses.count)").font(.caption2.bold()).foregroundStyle(.white).padding(5).background(.black.opacity(0.55), in: Circle()).padding(4) }
            }
            Text(BodySummary.shortDate(e.date)).font(.caption)
        }
    }
}

// ---------- Nuevo registro, o cambiar el de una fecha ----------
struct FotosForm: View {
    let date: String?
    @ObservedObject private var store = Store.shared
    @ObservedObject private var fotos = Fotos.shared
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var day = Date()
    @State private var before: [String: Double] = [:]
    @State private var values: [String: Double] = [:]
    @State private var typed: Set<String> = []
    @State private var new: [String: UIImage] = [:]        // pose → foto recién elegida
    @State private var saved: Set<String> = []             // poses que ya tiene ese día
    @State private var ready = false
    @State private var error = ""
    // De dónde sale la foto
    @State private var pose = "frente"
    @State private var asking = false
    @State private var library = false
    @State private var camera = false
    @State private var item: PhotosPickerItem?
    @State private var loading: String?

    private var iso: String { Dates.iso(day) }
    var body: some View {
        SheetPage("Fotos y medidas") {
            Card { DatePicker("Fecha", selection: $day, in: ...Date(), displayedComponents: .date).frame(minHeight: 44) }
            photos
            if ready { measures }
            if !error.isEmpty { Text(error).font(.footnote.weight(.semibold)).foregroundStyle(pal.danger) }
            Button("Guardar", action: save).buttonStyle(.primary).disabled(loading != nil)
        }
        .onAppear {
            guard !ready else { return }
            if let d = date.flatMap(Dates.day) { day = d }
            load(); ready = true
        }
        .onChange(of: day) { _, _ in load() }
        .onChange(of: item) { _, i in if let i { read(i) } }
        .photosPicker(isPresented: $library, selection: $item, matching: .images)
        .fullScreenCover(isPresented: $camera) {
            Camara { img in
                if let img { new[pose] = Fotos.resize(img); error = "" }
                camera = false
            }
            .ignoresSafeArea()
        }
    }

    private var photos: some View {
        Card {
            Text("Fotos").font(.headline)
            HStack(spacing: 10) { ForEach(PhotoLog.poses, id: \.id) { p in slot(p.id, p.label) } }
            Text("Misma luz, mismo lugar y misma pose cada mes hace que la comparación sea justa. Las fotos se quedan en este teléfono.")
                .font(.footnote).foregroundStyle(pal.muted)
        }
        .confirmationDialog("Foto", isPresented: $asking) {
            if Camara.available { Button("Tomar foto", action: openCamera) }
            Button("Elegir de Fotos") { item = nil; library = true }
            if new[pose] != nil { Button("Quitar la nueva", role: .destructive) { new[pose] = nil } }
            Button("Cancelar", role: .cancel) {}
        }
    }
    private func slot(_ id: String, _ label: String) -> some View {
        Button { pose = id; asking = true } label: {
            VStack(spacing: 6) {
                ZStack {
                    pal.panel2
                    if let i = new[id] { Color.clear.overlay { Image(uiImage: i).resizable().scaledToFill() }.clipped() }
                    else if saved.contains(id) { FotoView(date: iso, pose: id, side: 480) }
                    else { Image(systemName: "camera").font(.title2).foregroundStyle(pal.muted) }
                    if loading == id { ProgressView() }
                }
                .aspectRatio(3.0 / 4, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(new[id] != nil ? pal.accent : pal.line, lineWidth: 1))
                Text(label).font(.footnote.weight(.semibold))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    private var measures: some View {
        Card {
            Text("Medidas (cm)").font(.headline)
            ForEach(PhotoLog.fields, id: \.key) { f in
                HStack {
                    Text(f.label)
                    Spacer()
                    NumberField(placeholder: BodyMeasures.last(f.key, in: store.db.measurements).map { Num.text($0) } ?? "cm",
                                value: Binding(get: { values[f.key] }, set: { values[f.key] = $0; typed.insert(f.key); error = "" }), width: 110)
                }
            }
            Text("Brazo flexionado en la parte más ancha, pecho a la altura de las tetillas y cintura a la altura del ombligo, sin apretar la cinta.")
                .font(.footnote).foregroundStyle(pal.muted)
        }
    }

    private func load() {
        saved = fotos.poses(iso)
        before = store.db.measurements.last { $0.date == iso }?.values ?? [:]
        var v = before
        for k in typed where values[k] != nil { v[k] = values[k] }     // un cuadro vaciado no borra lo de otra fecha
        values = v
    }
    private func openCamera() {
        if Camara.denied { error = "GymTrack no tiene permiso para usar la cámara. Dáselo en Ajustes del iPhone > GymTrack."; return }
        camera = true
    }
    private func read(_ i: PhotosPickerItem) {
        let target = pose
        loading = target; error = ""
        Task {
            let data = try? await i.loadTransferable(type: Data.self)
            let img = await Task.detached { data.flatMap { Fotos.shrink($0) } }.value
            if let img { new[target] = img } else { error = "No se pudo leer la foto." }
            loading = nil; item = nil
        }
    }
    private func save() {
        if let bad = values.first(where: { $0.value != before[$0.key] && !($0.value > 0 && $0.value < 400) }) { error = "Revisá \(BodyMeasures.label(bad.key).lowercased())."; return }
        let changed = values != before
        if new.isEmpty && !changed {
            if saved.isEmpty && !PhotoLog.fields.contains(where: { values[$0.key] != nil }) { error = "Agregá al menos una foto o una medida." } else { dismiss() }
            return
        }
        do {
            for (p, img) in new { try fotos.save(img, date: iso, pose: p); new[p] = nil }
        } catch {
            self.error = "No se pudo guardar la foto: \(error.localizedDescription)"; return
        }
        if changed { store.saveMeasures(date: iso, before: before, after: values) }
        Haptics.success()
        Router.shared.say("Registro guardado")
        dismiss()
    }
}

// ---------- Ver un registro ----------
struct FotosVer: View {
    let date: String
    @ObservedObject private var store = Store.shared
    @ObservedObject private var fotos = Fotos.shared
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var deleting = false
    @State private var sharing = false
    @State private var error = ""

    var body: some View {
        let e = fotos.entry(date) ?? PhotoLog.Entry(date: date)
        let poses = PhotoLog.poses.filter { e.poses.contains($0.id) }
        SheetPage(BodySummary.longDate(date)) {
            if poses.isEmpty { EmptyNote("Sin fotos en esta fecha.") } else {
                TabView {
                    ForEach(poses, id: \.id) { p in
                        VStack(spacing: 6) {
                            FotoView(date: date, pose: p.id).clipShape(RoundedRectangle(cornerRadius: 14))
                            Text(p.label).font(.footnote.weight(.semibold)).foregroundStyle(pal.muted)
                        }
                        .padding(.bottom, poses.count > 1 ? 40 : 0)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: poses.count > 1 ? .always : .never))
                .aspectRatio(3.0 / 4.4, contentMode: .fit)
            }
            Card { measures(e) }
            HStack(spacing: 10) {
                Button("Editar") { editing = true }.buttonStyle(.secondary)
                if !poses.isEmpty { Button("Guardar en Fotos") { sharing = true }.buttonStyle(.secondary) }
            }
            if !poses.isEmpty { Button("Borrar fotos") { deleting = true }.buttonStyle(.danger) }
            if !error.isEmpty { Text(error).font(.footnote.weight(.semibold)).foregroundStyle(pal.danger) }
        }
        .sheet(isPresented: $editing) { FotosForm(date: date) }
        .sheet(isPresented: $sharing) { ShareSheet(items: poses.compactMap { fotos.image(date, $0.id) }) }
        .confirmationDialog("¿Borrar las fotos del \(BodySummary.longDate(date))? Solo están en este teléfono.", isPresented: $deleting, titleVisibility: .visible) {
            Button("Borrar fotos", role: .destructive) {
                do { try fotos.delete(date: date); dismiss() } catch { self.error = "No se pudo borrar: \(error.localizedDescription)" }
            }
            Button("Cancelar", role: .cancel) {}
        }
    }
    @ViewBuilder private func measures(_ e: PhotoLog.Entry) -> some View {
        ForEach(PhotoLog.fields, id: \.key) { f in line(f.label, BodyMeasures.text(e.values[f.key])) }
        if let kg = PhotoLog.weight(near: date, store.db.bodyweight) { line("Peso", store.units.full(kg)) }
    }
    private func line(_ label: String, _ value: String) -> some View {
        HStack { Text(label).foregroundStyle(pal.muted); Spacer(); Text(value).bold().monospacedDigit() }.font(.subheadline)
    }
}

// ---------- Comparar dos fechas ----------
struct FotosComparar: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var fotos = Fotos.shared
    @Environment(\.pal) private var pal
    @State private var a = ""
    @State private var b = ""
    @State private var pose = "frente"
    @State private var slide = Demo.on && Demo.screen.hasSuffix("encima")
    @State private var cut: CGFloat = 0.5

    var body: some View {
        let entries = fotos.entries
        let dates = entries.map(\.date).sorted()
        // De entrada, la primera y la última fecha; si hay dos con fotos, esas.
        let shot = entries.filter { !$0.poses.isEmpty }, start = shot.count > 1 ? shot : entries
        let first = entries.first { $0.date == a } ?? start.last, second = entries.first { $0.date == b } ?? start.first
        SheetPage("Comparar") {
            if let first, let second {
                HStack(spacing: 10) {
                    picker("Antes", dates, first.date) { a = $0 }
                    picker("Después", dates, second.date) { b = $0 }
                }
                images(first, second)
                table(first, second)
            } else { EmptyNote("Todavía no hay registros para comparar.") }
        }
    }
    private func picker(_ label: String, _ dates: [String], _ sel: String, _ set: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.footnote).foregroundStyle(pal.muted)
            Menu {
                Picker(label, selection: Binding(get: { sel }, set: set)) {
                    ForEach(dates, id: \.self) { Text(BodySummary.longDate($0)).tag($0) }
                }
            } label: {
                HStack {
                    Text(BodySummary.longDate(sel)).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(pal.muted)
                }
                .foregroundStyle(pal.text).box()
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func images(_ x: PhotoLog.Entry, _ y: PhotoLog.Entry) -> some View {
        let avail = PhotoLog.poses.filter { x.poses.contains($0.id) || y.poses.contains($0.id) }
        let current = avail.contains { $0.id == pose } ? pose : (avail.first?.id ?? "")
        if !avail.isEmpty {
            if avail.count > 1 { Segments(options: avail.map { ($0.id, $0.label) }, selection: Binding(get: { current }, set: { pose = $0 })) }
            let both = x.poses.contains(current) && y.poses.contains(current)
            if both && slide { slider(x.date, y.date, current) } else {
                HStack(alignment: .top, spacing: 8) { side(x, current); side(y, current) }
            }
            if both { Segments(options: [(false, "Lado a lado"), (true, "Encima")], selection: $slide) }
        }
    }
    private func side(_ e: PhotoLog.Entry, _ pose: String) -> some View {
        VStack(spacing: 5) {
            FotoView(date: e.date, pose: e.poses.contains(pose) ? pose : nil).aspectRatio(3.0 / 4, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12))
            Text(BodySummary.shortDate(e.date)).font(.footnote).foregroundStyle(pal.muted)
        }
    }
    // Una encima de la otra: la raya se mueve con el dedo.
    private func slider(_ x: String, _ y: String, _ pose: String) -> some View {
        GeometryReader { g in
            let at = g.size.width * cut
            ZStack(alignment: .topLeading) {
                FotoView(date: y, pose: pose)
                FotoView(date: x, pose: pose).mask(alignment: .leading) { Rectangle().frame(width: at) }
                Rectangle().fill(.white).frame(width: 2).offset(x: at - 1)
                Image(systemName: "arrow.left.and.right").font(.footnote.bold()).foregroundStyle(.black)
                    .frame(width: 36, height: 36).background(.white, in: Circle()).offset(x: at - 18, y: g.size.height / 2 - 18)
                HStack { tag(x); Spacer(); tag(y) }.padding(8)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 6).onChanged { v in
                if abs(v.translation.width) > abs(v.translation.height) { cut = min(0.97, max(0.03, v.location.x / max(1, g.size.width))) }
            })
        }
        .aspectRatio(3.0 / 4, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement().accessibilityLabel("Comparación de las dos fotos")
        .accessibilityAdjustableAction { d in cut = d == .increment ? min(0.97, cut + 0.1) : max(0.03, cut - 0.1) }
    }
    private func tag(_ d: String) -> some View {
        Text(BodySummary.shortDate(d)).font(.caption.bold()).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 4).background(.black.opacity(0.55), in: Capsule())
    }

    @ViewBuilder private func table(_ x: PhotoLog.Entry, _ y: PhotoLog.Entry) -> some View {
        let rows = PhotoLog.compare(x, y, weights: store.db.bodyweight, units: store.units), days = abs(PhotoLog.days(x.date, y.date))
        if rows.isEmpty { EmptyNote("Estas fechas no tienen medidas anotadas.") } else {
            Card {
                Text("\(days) día\(days == 1 ? "" : "s") entre una fecha y otra").font(.footnote).foregroundStyle(pal.muted)
                Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading); Text("Antes"); Text("Después"); Text("Cambio")
                    }
                    .font(.caption).foregroundStyle(pal.muted)
                    ForEach(rows) { r in
                        GridRow {
                            Text(r.label).foregroundStyle(pal.muted).frame(maxWidth: .infinity, alignment: .leading)
                            Text(r.before); Text(r.after)
                            Text(r.change).bold().foregroundStyle(r.good == nil ? pal.text : r.good == true ? pal.green : pal.orange)
                        }
                        .font(.subheadline.monospacedDigit())
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}
