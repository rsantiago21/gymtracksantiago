// Una ruta guardada, en el orden que pidió Santiago: mapa con el perfil de
// altura en el borde, nombre y tres números, pendientes, fotos, estadísticas,
// dificultad, notas, clima, puntos y acciones.
import GymTrackCore
import PhotosUI
import SwiftUI

struct RutaDetalle: View {
    @ObservedObject var model: RutasModel
    let id: String
    @State private var route: Route?
    @State private var info: RouteInfo?
    @State private var gone = false

    var body: some View {
        Group {
            if let route, let info { Detalle(model: model, route: Binding(get: { self.route ?? route }, set: { self.route = $0 }), info: info) }
            else {
                ZStack {
                    MapaView().ignoresSafeArea()
                    Color.black.opacity(0.35).ignoresSafeArea()
                    if gone {
                        VStack(spacing: 14) { Text("Esta ruta ya no está en el teléfono.").foregroundStyle(.white); Button { model.screen = .home } label: { MapPill(title: "Volver a Rutas", symbol: "chevron.left") }.buttonStyle(.plain) }
                    } else { ProgressView().tint(.white).controlSize(.large) }
                }
            }
        }
        .task {
            guard let r = await model.route(id) else { gone = true; return }
            let i = await Task.detached(priority: .userInitiated) { RouteInfo(r) }.value
            info = i; route = r
        }
        // La dificultad estimada y las velocidades dependen del deporte.
        .onChange(of: route?.sport) { old, new in
            guard old != nil, new != nil, let r = route else { return }
            Task { info = await Task.detached(priority: .userInitiated) { RouteInfo(r) }.value }
        }
    }
}

private struct Detalle: View {
    @ObservedObject var model: RutasModel
    @Binding var route: Route
    let info: RouteInfo
    @ObservedObject private var store = RouteStore.shared
    @ObservedObject private var map = RutasMapa.shared
    @Environment(\.pal) private var pal
    @State private var full = false
    @State private var scrolled: CGFloat = 0
    @State private var sheet: Sheet?
    @State private var share = false
    @State private var confirm: Confirm?
    @State private var shot: RouteShot?
    @State private var picked: [PhotosPickerItem] = []
    @State private var adding: String?
    @State private var failedPhotos = 0
    @State private var forecast: (f: Forecast, old: Bool)?
    enum Sheet: String, Identifiable { case name, notes, follow, offline; var id: String { rawValue } }
    enum Confirm { case delete, hide }

    private var profile: CGFloat { info.profile == nil ? 0 : 104 }

    var body: some View {
        GeometryReader { g in
            let whole = g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom
            // Corrida en pista: no hay línea ni mapa, solo el espacio de los botones de arriba.
            let mapHeight = !route.hasLine ? g.safeAreaInsets.top + 60 : full ? whole : max(360, whole * 0.56)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) {
                        Group { if route.hasLine { mapBox(top: g.safeAreaInsets.top, bottom: full ? g.safeAreaInsets.bottom : 0) } else { Color.clear } }.frame(height: mapHeight)
                        if !full { content(scroll).padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 40 + g.safeAreaInsets.bottom) }
                    }
                    .background(ScrollYOld { scrolled = $0 })
                }
                .scrollDisabled(full)
                .modifier(ScrollY { scrolled = $0 })
                .overlay(alignment: .top) { bar(top: g.safeAreaInsets.top, solid: !full && scrolled > (route.hasLine ? mapHeight - profile - 190 : 4), named: scrolled > mapHeight - g.safeAreaInsets.top - 40) }
                .ignoresSafeArea()
                .onAppear { if Demo.screen.hasSuffix("abajo") { Task { try? await Task.sleep(nanoseconds: 3_000_000_000); scroll.scrollTo("fin", anchor: .bottom) } }
                            if Demo.screen.hasSuffix("medio") { Task { try? await Task.sleep(nanoseconds: 3_000_000_000); scroll.scrollTo("numeros", anchor: .top) } } }
            }
            .onAppear { paint(g.safeAreaInsets.top) }
            .onChange(of: full) { _, _ in Task { try? await Task.sleep(nanoseconds: 380_000_000); fit(g.safeAreaInsets.top) } }
        }
        .background(pal.bg.ignoresSafeArea())
        .statusBarHidden(full)
        .onChange(of: route) { _, r in map.points(r.waypoints, r.photos) }
        .task { await weather() }
        .task {
            if model.offerMaps { model.offerMaps = false; try? await Task.sleep(nanoseconds: 700_000_000); sheet = .offline }
            if Demo.screen.hasPrefix("rutas-compartir") { share = true }
        }
        .sheet(item: $sheet) { s in
            switch s {
            case .name: NombreSheet(route: route) { n, d in
                route.name = n; route.sport = d; save()
            }
            case .notes: NotasSheet(text: route.notes) { route.notes = $0; save() }
            case .follow: SeguirSheet(route: route) { model.newRoute(following: $0) }
            case .offline: MapaDeRuta(route: route)
            }
        }
        .fullScreenCover(isPresented: $share) { CompartirRuta(route: route) }
        .sheet(item: $shot) { s in RutaFotoSheet(route: route, shot: s, remove: route.demo ? nil : { remove(s) }) }
        .alert(confirm == .hide ? "¿Quitar la ruta de prueba?" : "¿Borrar esta ruta?", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), presenting: confirm) { c in
            Button("Cancelar", role: .cancel) {}
            Button(c == .hide ? "Quitar" : "Borrar", role: .destructive) {
                if c == .hide { RutaDemo.setVisible(false, route.id) } else { store.delete(route) }
                model.screen = .home
            }
        } message: { c in Text(c == .hide ? "Deja de aparecer en Abrir ruta." : "Se borra de este teléfono y de tu cuenta.") }
        .alert("Faltaron fotos", isPresented: Binding(get: { failedPhotos > 0 }, set: { if !$0 { failedPhotos = 0 } })) { Button("Ok", role: .cancel) {} } message: {
            Text(failedPhotos == 1 ? "Una foto no se pudo abrir." : "\(failedPhotos) fotos no se pudieron abrir.")
        }
        .onChange(of: picked) { _, p in if !p.isEmpty { add(p) } }
    }

    private func save() { store.save(route) }
    private func paint(_ top: CGFloat) {
        guard route.hasLine else { return }
        map.show(route, runs: info.runs) { p in
            shot = RoutePhotos.list(route).first { $0.id == p.id }
        }
        fit(top)
        Task { try? await Task.sleep(nanoseconds: 250_000_000); fit(top) }        // cuando el mapa ya tiene su tamaño
    }
    private func fit(_ top: CGFloat) {
        map.fit(Geo.bounds(route.segments, waypoints: route.waypoints), UIEdgeInsets(top: top + 66, left: 34, bottom: profile + 26, right: 76), animated: false)
    }

    // ---------- Mapa ----------
    private func mapBox(top: CGFloat, bottom: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            MapaView(insets: EdgeInsets(top: top + 50, leading: 10, bottom: profile + bottom + 4, trailing: 10))
            if let p = info.profile { PerfilAltura(profile: p, runs: info.runs, bottom: bottom) { map.setProbe($0.lat, $0.lon) }.frame(height: profile + bottom) }
            VStack(alignment: .trailing, spacing: 10) {
                LayerButton()
                Button { Haptics.tap(); withAnimation(.easeInOut(duration: 0.3)) { full.toggle() } } label: {
                    MapIcon(symbol: full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(.plain).accessibilityLabel(full ? "Achicar el mapa" : "Mapa en pantalla completa")
            }
            .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 10).padding(.bottom, profile + bottom + 30)
        }
        .clipped()
    }
    private func bar(top: CGFloat, solid: Bool, named: Bool) -> some View {
        HStack {
            Button { if full { withAnimation(.easeInOut(duration: 0.3)) { full = false } } else { model.screen = .home } } label: { MapIcon(symbol: "chevron.left") }
                .buttonStyle(.plain).accessibilityLabel(full ? "Achicar el mapa" : "Volver a Rutas")
            Spacer(minLength: 8)
            Text(route.name).font(.headline).lineLimit(1).opacity(solid && named ? 1 : 0)
            Spacer(minLength: 8)
            if route.hasLine { Button { share = true } label: { MapIcon(symbol: "square.and.arrow.up") }.buttonStyle(.plain).accessibilityLabel("Compartir") }
            else { Color.clear.frame(width: 44, height: 44) }
        }
        .padding(.horizontal, 12).padding(.top, top + 4).padding(.bottom, 8)
        .background { if solid { Rectangle().fill(.ultraThinMaterial).overlay(alignment: .bottom) { Rectangle().fill(pal.line).frame(height: 1) } } }
        .animation(.easeOut(duration: 0.18), value: solid && named)
    }

    // ---------- Lo de abajo ----------
    @ViewBuilder private func content(_ scroll: ScrollViewProxy) -> some View {
        let d = info.difficulty(of: route)
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                Label(route.sport.label, systemImage: route.sport.symbol).font(.footnote.weight(.bold)).foregroundStyle(pal.muted)
                if route.demo { Text(route.name).font(.title2.bold()) }
                else {
                    Button { sheet = .name } label: {
                        (Text(route.name).font(.title2.bold()) + Text("  editar").font(.footnote.weight(.semibold)).foregroundStyle(pal.muted)).multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain).accessibilityHint("Cambiar el nombre y el deporte")
                }
                if route.demo {
                    Text(route.id == DemoRoutes.photosId ? "Copia de prueba de tu ruta, con fotos dibujadas de ejemplo. No se guarda."
                         : "No es un sendero grabado: las alturas son reales; los tiempos y las fotos, de ejemplo.").font(.footnote).foregroundStyle(pal.muted)
                }
            }
            HStack(alignment: .top) {
                StatCell(label: "Distancia", value: RouteFormat.km(route.stats.distance))
                if !route.hasLine {
                    StatCell(label: "Tiempo", value: RouteFormat.duration(route.stats.totalTime))
                    StatCell(label: "Ritmo", value: RouteFormat.paceOrSpeed(distance: route.stats.distance, seconds: route.stats.movingTime, pace: true))
                } else {
                StatCell(label: "Subida", value: info.hasEle ? RouteFormat.meters(route.stats.gain) : "–")
                Button { withAnimation { scroll.scrollTo("dificultad", anchor: .center) } } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Dificultad").font(.caption).foregroundStyle(pal.muted)
                        DificultadChip(level: d.level)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                }
            }
            if let r = route.run, !r.laps.isEmpty { TablaVueltas(run: r) }
            if let m = info.slopeMeters { Pendientes(meters: m) }
            photos
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("Estadísticas").id("numeros")
                Numeros(route: route, info: info)
                if route.hasLine { DificultadBox(route: route, info: info) { route.difficulty = $0; save() }.id("dificultad") }
            }
            if !route.demo { notes }
            if let w = forecast { Clima(forecast: w.f, old: w.old) }
            if !route.waypoints.isEmpty { points }
            actions.id("fin")
        }
        .foregroundStyle(pal.text)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var photos: some View {
        let list = RoutePhotos.list(route)
        if !list.isEmpty || !route.demo {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Fotos").font(.title3.bold())
                    Spacer()
                    if !route.demo, !list.isEmpty { picker { Text(adding ?? "Agregar").font(.subheadline.weight(.semibold)).foregroundStyle(pal.accent).frame(minHeight: 44) } }
                }
                if list.isEmpty {
                    picker { Label(adding ?? "Agregar fotos", systemImage: "photo.on.rectangle.angled").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
                        .background(pal.panel2, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(pal.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))) }
                } else { RutaFotos(route: route, list: list) { shot = $0 } }
            }
        }
    }
    private func picker<L: View>(@ViewBuilder _ label: () -> L) -> some View {
        PhotosPicker(selection: $picked, maxSelectionCount: 30, selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .current) { label() }
            .buttonStyle(.plain).disabled(adding != nil)
    }
    private var notes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Notas").font(.title3.bold())
            if route.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button("Escribir una nota de esta ruta") { sheet = .notes }.buttonStyle(.secondary)
            } else {
                Text(route.notes).font(.body).textSelection(.enabled)
                Button("Editar") { sheet = .notes }.buttonStyle(.plain).font(.subheadline.weight(.semibold)).foregroundStyle(pal.accent).frame(minHeight: 40)
            }
        }
    }
    private var points: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Puntos").font(.title3.bold())
            ForEach(route.waypoints) { w in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: w.type.symbol).font(.subheadline.bold()).foregroundStyle(Color(hex: "#0b0d10")).frame(width: 34, height: 34).background(Color(hex: w.type.hex), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(w.name.isEmpty ? w.type.label : w.name).font(.subheadline.bold())
                        if !w.desc.isEmpty { Text(w.desc).font(.footnote).foregroundStyle(pal.muted) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
    @ViewBuilder private var actions: some View {
        if route.demo {
            VStack(spacing: 10) {
                Button { share = true } label: { Label("Compartir", systemImage: "square.and.arrow.up") }.buttonStyle(.secondary)
                Button { confirm = .hide } label: { Label("Quitar ruta de prueba", systemImage: "trash") }.buttonStyle(.danger)
            }
        } else {
            VStack(spacing: 10) {
                if route.hasLine { HStack(spacing: 10) {
                    Button { sheet = .follow } label: { Label("Seguir", systemImage: "location.north.fill") }.buttonStyle(.primary).disabled(RouteSession.shared.isOn)
                    Button { sheet = .offline } label: { Label("Mapa sin señal", systemImage: "square.and.arrow.down").frame(minHeight: 50) }.buttonStyle(.secondary)
                } }
                HStack(spacing: 10) {
                    if route.hasLine { Button { share = true } label: { Label("Compartir", systemImage: "square.and.arrow.up") }.buttonStyle(.secondary) }
                    Button { confirm = .delete } label: { Label("Borrar", systemImage: "trash") }.buttonStyle(.danger)
                }
                Text(state).font(.footnote).foregroundStyle(pal.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 4)
            }
        }
    }
    private var state: String {
        let ok = store.items.first { $0.id == route.id }?.route.synced ?? route.synced
        return (ok ? "Guardada en tu cuenta." : "Solo en este teléfono por ahora." + (store.note.map { " " + $0 } ?? ""))
            + (route.light ? " Línea simplificada: no se pudo bajar el archivo completo." : "")
    }

    // ---------- Fotos ----------
    private func add(_ list: [PhotosPickerItem]) {
        picked = []
        Task {
            var bad = 0
            for (i, p) in list.enumerated() {
                adding = list.count > 1 ? "Agregando \(i + 1) de \(list.count)…" : "Agregando…"
                guard let data = try? await p.loadTransferable(type: Data.self) else { bad += 1; continue }
                let segs = route.segments
                let got = await Task.detached { () -> (UIImage, RoutePhoto)? in
                    guard let img = PhotoMeta.image(data) else { return nil }
                    let m = PhotoMeta.read(data)
                    return (img, RoutePhotos.entry(lat: m.lat, lon: m.lon, time: m.time, in: segs))
                }.value
                guard let (img, entry) = got, store.savePhoto(img, id: entry.id) else { bad += 1; continue }
                // Se guarda de una en una, sobre lo último guardado: salir de la pantalla no pierde ninguna.
                guard var now = store.full(route.id) else { store.dropPhotos([entry.id]); break }
                now.photos.append(entry)
                store.save(now)
                route.photos = now.photos
            }
            adding = nil; failedPhotos = bad
        }
    }
    private func remove(_ s: RouteShot) {
        if s.own { route.photos.removeAll { $0.id == s.id } }
        else if let i = route.waypoints.firstIndex(where: { $0.id == s.id }) { route.waypoints[i].photo = false; route.waypoints[i].photoSynced = false }
        store.removePhoto(s.id, from: route)
        save()
    }

    // El clima va por su cuenta: si tarda o falla, no se nota.
    private func weather() async {
        guard let p = route.segments.first?.first else { return }
        forecast = await RutasClima.get(p)
    }
}

// Lugar y hora que guarda la cámara en la foto.
enum PhotoMeta {
    // Achicada al leerla: una foto de 48 MP entera ocupa casi 200 MB de memoria.
    static func image(_ data: Data, side: Int = 1600) -> UIImage? {
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: side]
        guard let s = CGImageSourceCreateWithData(data as CFData, nil), let g = CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary) else { return UIImage(data: data) }
        return UIImage(cgImage: g)
    }
    static func read(_ data: Data) -> (lat: Double?, lon: Double?, time: Double?) {
        guard let s = CGImageSourceCreateWithData(data as CFData, nil), let m = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] else { return (nil, nil, nil) }
        var lat: Double?, lon: Double?, time: Double?
        if let g = m[kCGImagePropertyGPSDictionary] as? [CFString: Any], let a = g[kCGImagePropertyGPSLatitude] as? Double, let o = g[kCGImagePropertyGPSLongitude] as? Double {
            lat = (g[kCGImagePropertyGPSLatitudeRef] as? String) == "S" ? -a : a
            lon = (g[kCGImagePropertyGPSLongitudeRef] as? String) == "W" ? -o : o
        }
        if let e = m[kCGImagePropertyExifDictionary] as? [CFString: Any], let t = e[kCGImagePropertyExifDateTimeOriginal] as? String {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy:MM:dd HH:mm:ss"
            if let z = e[kCGImagePropertyExifOffsetTimeOriginal] as? String { f.dateFormat += "ZZZZZ"; time = f.date(from: t + z).map { $0.timeIntervalSince1970 * 1000 } }
            else { time = f.date(from: t).map { $0.timeIntervalSince1970 * 1000 } }
        }
        return (lat, lon, time)
    }
}

// ---------- Perfil de altura ----------
// Un dedo sobre el perfil muestra la altura ahí y marca el lugar en el mapa.
private struct PerfilAltura: View {
    let profile: ElevationProfile, runs: [SlopeRun], bottom: CGFloat
    let probe: (ElevationProfile.P) -> Void
    @State private var at: ElevationProfile.P?
    private let points: [ElevationProfile.P]
    init(profile: ElevationProfile, runs: [SlopeRun], bottom: CGFloat, probe: @escaping (ElevationProfile.P) -> Void) {
        self.profile = profile; self.runs = runs; self.bottom = bottom; self.probe = probe
        points = profile.thinned()
    }
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height - bottom
            ZStack(alignment: .topLeading) {
                // Casi opaco: los senderos del mapa no se confunden con el perfil.
                LinearGradient(stops: [.init(color: Color(hex: "#0b0d10").opacity(0), location: 0), .init(color: Color(hex: "#0b0d10").opacity(0.9), location: 0.16), .init(color: Color(hex: "#0b0d10").opacity(0.96), location: 1)], startPoint: .top, endPoint: .bottom)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h)); points.forEach { p.addLine(to: point($0, w, h)) }; p.addLine(to: CGPoint(x: w, y: h)); p.closeSubpath()
                }
                .fill(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom))
                Path { p in for (i, q) in points.enumerated() { let c = point(q, w, h); if i == 0 { p.move(to: c) } else { p.addLine(to: c) } } }
                    .stroke(colors, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
                tag("Máx. \(RouteFormat.meters(profile.max))").position(x: 44, y: 20)
                tag("Mín. \(RouteFormat.meters(profile.min))").position(x: 44, y: h - 10)
                tag(RouteFormat.km(profile.total)).position(x: w - 34, y: h - 10)
                if let a = at {
                    let c = point(a, w, h)
                    Rectangle().fill(.white.opacity(0.7)).frame(width: 1, height: h - 12).position(x: c.x, y: h / 2 + 6)
                    Circle().fill(.white).frame(width: 11, height: 11).overlay(Circle().stroke(Color(hex: "#0b0d10"), lineWidth: 2.5)).position(c)
                    Text("\(RouteFormat.meters(a.ele)) · \(RouteFormat.km(a.d))").font(.footnote.bold().monospacedDigit()).foregroundStyle(.white)
                        .padding(.horizontal, 11).padding(.vertical, 6).background(Color(hex: "#0b0d10").opacity(0.85), in: Capsule()).fixedSize()
                        .position(x: min(max(c.x, 66), w - 66), y: -6)
                }
            }
            .contentShape(Rectangle())
            // De lado mueve el dedo por el perfil; hacia arriba o abajo sigue corriendo la página.
            .gesture(DragGesture(minimumDistance: 4).onChanged { v in if at != nil || abs(v.translation.width) >= abs(v.translation.height) { touch(v.location.x / w) } })
            .simultaneousGesture(SpatialTapGesture().onEnded { touch($0.location.x / w) })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Perfil de altura: de \(RouteFormat.meters(profile.min)) a \(RouteFormat.meters(profile.max)) en \(RouteFormat.km(profile.total))")
    }
    private func tag(_ t: String) -> some View { Text(t).font(.system(size: 11, weight: .bold)).foregroundStyle(.white).shadow(color: .black, radius: 2).fixedSize() }
    private func touch(_ f: CGFloat) { let p = profile.at(profile.total * Double(max(0, min(1, f)))); at = p; probe(p) }
    private func point(_ p: ElevationProfile.P, _ w: CGFloat, _ h: CGFloat) -> CGPoint {
        let span = max(20, profile.max - profile.min)
        return CGPoint(x: p.d / profile.total * w, y: h - 14 - (p.ele - profile.min) / span * (h - 40))
    }
    // Los mismos colores por pendiente que la línea del mapa.
    private var colors: LinearGradient {
        let sum = max(1, runs.reduce(0) { $0 + $1.length })
        var at = 0.0, stops: [Gradient.Stop] = []
        for r in runs {
            let c = Color(hex: SlopeClass.all[r.cls].hex)
            stops.append(.init(color: c, location: at / sum)); at += r.length; stops.append(.init(color: c, location: min(1, at / sum)))
        }
        return LinearGradient(stops: stops.isEmpty ? [.init(color: Color(hex: "#ff9f4a"), location: 0)] : stops, startPoint: .leading, endPoint: .trailing)
    }
}

// ---------- Pedazos ----------
private struct DificultadChip: View {
    @Environment(\.pal) private var pal
    let level: Difficulty?
    var body: some View {
        Text(level?.label ?? "Elegir").font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(Color(hex: "#0b0d10")).padding(.horizontal, 11).padding(.vertical, 5)
            .background(level.map { Color(hex: $0.hex) } ?? pal.muted, in: Capsule())
    }
}
private struct Pendientes: View {
    @Environment(\.pal) private var pal
    let meters: [Double]
    var body: some View {
        let sum = max(1, meters.reduce(0, +))
        VStack(spacing: 9) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(meters.indices, id: \.self) { i in if meters[i] > 0 { Rectangle().fill(Color(hex: SlopeClass.all[i].hex)).frame(width: max(3, (g.size.width - 6) * meters[i] / sum)) } }
                }
            }
            .frame(height: 8).clipShape(Capsule())
            HStack(alignment: .top) {
                ForEach(meters.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) { Circle().fill(Color(hex: SlopeClass.all[i].hex)).frame(width: 8, height: 8); Text(RouteFormat.km(meters[i])).font(.footnote.bold().monospacedDigit()) }
                        Text(SlopeClass.all[i].range).font(.caption2).foregroundStyle(pal.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
        .accessibilityElement(children: .combine).accessibilityLabel("Pendiente de la ruta")
    }
}
private struct Numeros: View {
    let route: Route, info: RouteInfo
    @Environment(\.pal) private var pal
    private struct Cell: Identifiable { let id: Int; let label: String, value: String; var sub = "" }
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)], alignment: .leading, spacing: 16) {
            ForEach(cells) { c in StatCell(label: c.label, value: c.value, sub: c.sub.isEmpty ? nil : c.sub) }
        }
    }
    private var cells: [Cell] {
        let s = route.stats, t = info.time
        func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }
        var out: [(String, String, String)] = []
        let type = route.run?.lapM != nil ? ("Dónde", "Pista", "") : ("Tipo de ruta", info.type ?? "–", ""), dist = ("Distancia", RouteFormat.km(s.distance), "")
        if let t, let avg = info.avg {
            let pace = RouteFormat.paceOrSpeed(distance: s.distance, seconds: t.moving, pace: true)
            out += [dist, ("Velocidad media", RouteFormat.kmh(avg), pace.hasPrefix("–") ? "" : pace)]
        } else { out += [dist, type] }
        if info.hasEle { out += [("Subida", RouteFormat.meters(s.gain), ""), ("Bajada", RouteFormat.meters(s.loss), "")] }
        if info.hasEle, let hi = s.maxEle, let lo = s.minEle { out += [("Altura máx.", RouteFormat.meters(hi), ""), ("Altura mín.", RouteFormat.meters(lo), "")] }
        var hours = ""
        if let t, let a = t.start { hours = Dates.hour(date(a)) + (t.total < 86400 ? t.end.map { " – " + Dates.hour(date($0)) } ?? "" : "") }
        if let t { out += [("En movimiento", t.moving > 0 ? RouteFormat.duration(t.moving) : "–", ""), ("Tiempo total", RouteFormat.duration(t.total), "")] }
        if t != nil, info.avg != nil { out += [type, info.vmax.map { ("Velocidad máx.", RouteFormat.kmh($0), "") } ?? ("Hora", hours.isEmpty ? "–" : hours, "")] }
        if route.hasLine { out.append(("Dificultad", info.difficulty(of: route).level?.label ?? "–", "")) }
        // La fecha es la del recorrido. Si el archivo no la trae, se dice cuándo se importó.
        if let a = t?.start { out.append(("Fecha", Dates.long(date(a)), info.vmax != nil || info.avg == nil ? hours : "")) }
        else if route.source == .imported { out.append(("Importada", Dates.long(date(route.createdAt)), "")) }
        else { out.append(("Fecha", route.startedAt.map { Dates.long(date($0)) } ?? "–", "")) }
        return out.enumerated().map { Cell(id: $0.offset, label: $0.element.0, value: $0.element.1, sub: $0.element.2) }
    }
}
private struct DificultadBox: View {
    @Environment(\.pal) private var pal
    let route: Route, info: RouteInfo
    let set: (Difficulty?) -> Void
    var body: some View {
        let d = info.difficulty(of: route)
        Card {
            if d.own {
                HStack {
                    Text("La elegiste vos.").font(.footnote).foregroundStyle(pal.muted)
                    if let e = info.estimate { Button("Usar la estimada (\(e.level.label))") { Haptics.tap(); set(nil) }.buttonStyle(.plain).font(.footnote.weight(.semibold)).foregroundStyle(pal.accent).frame(minHeight: 36) }
                }
            } else if let e = info.estimate {
                VStack(alignment: .leading, spacing: 6) { ForEach(e.reasons, id: \.text) { Label($0.text, systemImage: $0.symbol).font(.subheadline) } }
                Text("Estimada con la distancia, la subida y la pendiente. No dice cómo está el sendero.").font(.caption).foregroundStyle(pal.muted)
            } else { Text("Sin alturas en el archivo no se puede estimar.").font(.footnote).foregroundStyle(pal.muted) }
            HStack(spacing: 6) {
                ForEach(Difficulty.allCases) { k in
                    let on = d.level == k
                    Button { Haptics.tap(); set(k) } label: {
                        Text(k.label).font(.footnote.weight(on ? .bold : .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                            .foregroundStyle(on ? Color(hex: "#0b0d10") : pal.text).padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 44)
                            .background(on ? Color(hex: k.hex) : pal.panel2, in: RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).stroke(on ? .clear : Color(hex: k.hex).opacity(0.6), lineWidth: 1))
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .accessibilityElement(children: .contain).accessibilityLabel("Cambiar la dificultad")
        }
    }
}
private struct Clima: View {
    @Environment(\.pal) private var pal
    let forecast: Forecast, old: Bool
    var body: some View {
        let now = Date().timeIntervalSince1970 * 1000, days = forecast.usable(now: now)
        if !days.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Clima en el inicio, próximos días").font(.title3.bold())
                HStack {
                    ForEach(days) { d in
                        let k = Forecast.kind(d.code)
                        VStack(spacing: 6) {
                            Text(forecast.name(d, now: now)).font(.caption.weight(.semibold)).foregroundStyle(pal.muted)
                            Image(systemName: k.symbol).symbolRenderingMode(.palette).foregroundStyle(k.symbol.contains("cloud") ? pal.muted : pal.orange, k.symbol.contains("sun") ? pal.orange : pal.blue)
                                .font(.title2).frame(height: 30).accessibilityLabel(k.label)
                            Text("\(Int(d.max.rounded()))°").font(.subheadline.bold())
                            Text("\(Int(d.min.rounded()))°").font(.footnote).foregroundStyle(pal.muted)
                            Text(d.rain.map { "\(Int($0.rounded())) %" } ?? "–").font(.caption.weight(.semibold)).foregroundStyle(pal.blue)
                        }
                        .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
                    }
                }
                Text(LocalizedStringKey((old ? "Sin señal: es el del \(Dates.long(Date(timeIntervalSince1970: forecast.at / 1000))), \(Dates.hour(Date(timeIntervalSince1970: forecast.at / 1000))). " : "")
                     + "Máxima, mínima y probabilidad de lluvia. Datos de [Open-Meteo](https://open-meteo.com/).")).font(.caption).foregroundStyle(pal.muted).tint(pal.accent)
            }
        }
    }
}
@MainActor
enum RutasClima {
    private static let file = "rutas-clima.json"
    static func get(_ p: GeoPoint) async -> (Forecast, Bool)? {
        let now = Date().timeIntervalSince1970 * 1000, key = Forecast.key(p.lat, p.lon, p.ele)
        let saved = (Disk.read([String: Forecast].self, file) ?? [:])[key]
        if let s = saved, now - s.at < 3_600_000, !s.usable(now: now).isEmpty { return (s, false) }
        if let u = Forecast.url(p.lat, p.lon, p.ele) {
            var r = URLRequest(url: u); r.timeoutInterval = 8; r.cachePolicy = .reloadIgnoringLocalCacheData
            if let (d, resp) = try? await MapTiles.session.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200,
               let j = try? JSONDecoder().decode(JSON.self, from: d), let f = Forecast(j, now: now) {
                var all = Disk.read([String: Forecast].self, file) ?? [:]
                all[key] = f
                if all.count > 12, let oldest = all.min(by: { $0.value.at < $1.value.at }) { all[oldest.key] = nil }
                Disk.write(all, file)
                return (f, false)
            }
        }
        guard let s = saved, !s.usable(now: now).isEmpty else { return nil }
        return (s, true)
    }
}

// Fotos para pasar de lado, "1 de 6".
private struct RutaFotos: View {
    let route: Route, list: [RouteShot]
    let open: (RouteShot) -> Void
    @State private var at: String?
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(list) { s in
                    Button { open(s) } label: { RutaFoto(route: route, shot: s) }.buttonStyle(.plain)
                        .containerRelativeFrame(.horizontal).id(s.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging).scrollPosition(id: $at)
        .frame(height: 250).clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(alignment: .topTrailing) {
            Text("\((list.firstIndex { $0.id == at } ?? 0) + 1) de \(list.count)").font(.footnote.bold().monospacedDigit()).foregroundStyle(.white)
                .padding(.horizontal, 11).padding(.vertical, 5).background(.black.opacity(0.5), in: Capsule()).padding(10)
        }
    }
}
private struct RutaFoto: View {
    @Environment(\.pal) private var pal
    let route: Route, shot: RouteShot
    @State private var image: UIImage?
    @State private var missing = false
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            pal.panel2
            if let image { Image(uiImage: image).resizable().scaledToFill().frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity).clipped() }
            else if missing { Label("La foto no está en este teléfono", systemImage: "photo").font(.footnote).foregroundStyle(pal.muted).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            if !shot.label.isEmpty {
                Text(shot.label).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(2).shadow(color: .black.opacity(0.7), radius: 3)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom))
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(shot.label.isEmpty ? "Foto" : "Foto: \(shot.label)").accessibilityAddTraits(.isButton)
        .task(id: shot.id) { image = await RutaFuentes.image(route, shot.id); missing = image == nil }
        .onDisappear { image = nil }                     // con muchas fotos no se quedan todas en memoria
    }
}
private struct RutaFotoSheet: View {
    let route: Route, shot: RouteShot
    let remove: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var ask = false
    var body: some View {
        SheetPage(shot.label.isEmpty || shot.own ? (shot.time.map { Dates.long(Date(timeIntervalSince1970: $0 / 1000)) } ?? "Foto") : shot.label) {
            if let image { Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 14)) } else { ProgressView().frame(maxWidth: .infinity, minHeight: 240) }
            if shot.own, shot.onMap { Text(shot.label).font(.subheadline) }
            if remove != nil { Button { ask = true } label: { Label("Quitar", systemImage: "trash") }.buttonStyle(.danger) }
        }
        .task { image = await RutaFuentes.image(route, shot.id) }
        .alert("¿Quitar esta foto?", isPresented: $ask) {
            Button("Cancelar", role: .cancel) {}
            Button("Quitar", role: .destructive) { dismiss(); remove?() }
        } message: { Text("Se borra de la ruta, en este teléfono y en tu cuenta. En tu galería no cambia nada.") }
    }
}

// ---------- Ventanas ----------
struct DeportePicker: View {
    @Environment(\.pal) private var pal
    @Binding var sport: Sport
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(Sport.allCases) { s in
                let on = s == sport
                Button { Haptics.tap(); sport = s } label: {
                    Label(s.label, systemImage: s.symbol).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(on ? pal.onAccent : pal.text)
                        .frame(maxWidth: .infinity, minHeight: 46).background(on ? pal.accent : pal.panel2, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(pal.line, lineWidth: on ? 0 : 1))
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
private struct NombreSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var sport: Sport
    let old: String
    let done: (String, Sport) -> Void
    init(route: Route, done: @escaping (String, Sport) -> Void) { old = route.name; _name = State(initialValue: route.name); _sport = State(initialValue: route.sport); self.done = done }
    var body: some View {
        SheetPage("Nombre de la ruta", detents: [.medium, .large]) {
            TextField("Nombre", text: $name).box().onChange(of: name) { _, v in if v.count > 120 { name = String(v.prefix(120)) } }
            DeportePicker(sport: $sport)
            Button("Guardar") { let n = name.trimmingCharacters(in: .whitespacesAndNewlines); done(n.isEmpty ? old : n, sport); dismiss() }.buttonStyle(.primary)
        }
    }
}
private struct NotasSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var text: String
    let done: (String) -> Void
    init(text: String, done: @escaping (String) -> Void) { _text = State(initialValue: text); self.done = done }
    var body: some View {
        SheetPage("Notas") {
            TextField("Cómo estuvo, dónde parquear, qué llevar…", text: $text, axis: .vertical).lineLimit(8...16).box()
                .onChange(of: text) { _, v in if v.count > RouteFiles.notesMax { text = String(v.prefix(RouteFiles.notesMax)) } }
            Button("Guardar") { done(text.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() }.buttonStyle(.primary)
        }
    }
}
private struct SeguirSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pal) private var pal
    @ObservedObject private var prefs = RutasPrefs.shared
    let route: Route
    let go: (RouteGuide) -> Void
    var body: some View {
        SheetPage("Seguir \u{201C}\(route.name)\u{201D}", detents: [.medium, .large]) {
            Text("Avisa con sonido, vibración y en la pantalla bloqueada si te salís de la línea.").font(.subheadline).foregroundStyle(pal.muted)
            Card { FueraDeRuta() }
            Button("Elegir deporte") {
                dismiss()
                go(RouteGuide(routeId: route.id, name: route.name, segments: route.segments, meters: Double(prefs.offMeters), seconds: Double(prefs.offSeconds)))
            }
            .buttonStyle(.primary)
        }
    }
}
// Cuándo avisar que te saliste (también en Ajustes).
struct FueraDeRuta: View {
    @ObservedObject private var prefs = RutasPrefs.shared
    var body: some View {
        AjustesStepper(title: "Avisar a más de", value: prefs.offMeters, range: 10...200, step: 5, text: { "\($0) m" }) { prefs.offMeters = $0 }
        AjustesLine()
        AjustesStepper(title: "Durante", value: prefs.offSeconds, range: 3...120, step: prefs.offSeconds < 10 ? 1 : 5, text: { "\($0) s" }) { prefs.offSeconds = $0 }
    }
}
