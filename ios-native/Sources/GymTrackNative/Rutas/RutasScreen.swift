// Rutas: como otra app dentro de GymTrack. Un solo mapa de fondo y tres
// pantallas: inicio, una ruta guardada y la grabación.
import GymTrackCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class RutasModel: ObservableObject {
    static let shared = RutasModel()
    enum Screen: Equatable { case home, detail(String), record }
    @Published var screen: Screen = .home
    @Published var filter: Sport?
    @Published var offerMaps = false          // recién importada: ofrecer el mapa sin señal
    @Published var problem: String?
    @Published var busy = false

    func enter() {
        RouteStore.shared.open()
        let s = RouteSession.shared
        if s.isOn || s.ready { screen = .record }
        else if case .detail(let id) = screen, id != DemoRoutes.colorsId, id != DemoRoutes.photosId, RouteStore.shared.full(id) == nil { screen = .home }
        Task { await RouteStore.shared.sync() }
        if screen == .home { Task { await s.askPermission() } }          // por si no contestó al abrir la app
    }
    func open(_ id: String, offerMaps offer: Bool = false) { offerMaps = offer; screen = .detail(id) }
    func newRoute(following g: RouteGuide? = nil) { RouteSession.shared.prepare(guide: g); screen = .record }

    // La ruta para la pantalla de detalle (también las de prueba).
    func route(_ id: String) async -> Route? {
        if id == DemoRoutes.colorsId { return RutaDemo.route }
        if id == DemoRoutes.photosId {
            let list = RouteStore.shared.items.map(\.route)
            guard let base = DemoRoutes.photosBase(list), let whole = await RouteStore.shared.load(base.id) else { return nil }
            return DemoRoutes.withPhotos(whole)
        }
        return await RouteStore.shared.load(id)
    }

    // ---------- Importar ----------
    func importFiles(_ urls: [URL]) async {
        busy = true
        defer { busy = false }
        RouteStore.shared.open()
        var lastId: String?, bad: [String] = []
        for u in urls {
            let name = u.lastPathComponent
            let own = u.startAccessingSecurityScopedResource()
            defer { if own { u.stopAccessingSecurityScopedResource() } }
            do {
                let r = try await Task.detached(priority: .userInitiated) { () throws -> Route in
                    let size = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    guard size <= RouteFiles.maxBytes else { throw RouteFileError("El archivo es muy grande.") }
                    return try RouteFiles.parse(data: Data(contentsOf: u), name: name)
                }.value
                RouteStore.shared.save(r, soon: true)
                lastId = r.id
            } catch { bad.append("\(name): \(error.localizedDescription)") }
        }
        if let lastId { open(lastId, offerMaps: urls.count == 1) }
        if !bad.isEmpty { problem = bad.joined(separator: "\n") }
    }
    static let types: [UTType] = {
        var t = ["com.topografix.gpx", "com.google.earth.kml", "com.google.earth.kmz", "com.garmin.fit"].compactMap { UTType($0) }
        t += RouteFiles.extensions.compactMap { UTType(filenameExtension: $0) }
        return Array(Set(t)) + [.xml, .zip, .gzip]
    }()
}

// "Abrir con GymTrack" desde Archivos, Mail o WhatsApp.
@MainActor enum RutasEntrada {
    static func open(_ url: URL) {
        guard url.isFileURL else { return }
        Router.shared.sheet = nil
        Task {
            // Si había otra ventana arriba, que termine de cerrarse.
            try? await Task.sleep(nanoseconds: 350_000_000)
            await RutasModel.shared.importFiles([url])
            Router.shared.full = .rutas
            // La copia que deja iOS en la carpeta de entrada ya no hace falta.
            if url.path.contains("/Inbox/") { try? FileManager.default.removeItem(at: url) }
        }
    }
}

struct RutasScreen: View {
    @StateObject private var model = RutasModel.shared
    @ObservedObject private var route = RouteSession.shared
    @ObservedObject private var router = Router.shared
    @Environment(\.pal) private var pal

    var body: some View {
        ZStack {
            Color(hex: "#0e1116").ignoresSafeArea()
            switch model.screen {
            case .home: RutasHome(model: model)
            case .detail(let id): RutaDetalle(model: model, id: id).id(id)
            case .record: if route.isOn { RutaGrabando(model: model) } else { RutaLista(model: model) }
            }
            if model.busy { ProgressView("Abriendo…").padding(20).glass(RoundedRectangle(cornerRadius: 18)) }
        }
        .onAppear { hook(); model.enter(); demo() }
        .onDisappear {
            RouteSession.shared.leaveReady()             // en "Listo" no hay nada grabado
            if model.screen == .record, !route.isOn { model.screen = .home }
            RutasMapa.shared.left()
        }
        // Los avisos cortos de la app quedan tapados por esta pantalla: se muestran también acá.
        .overlay(alignment: .top) {
            if let t = router.toast {
                Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(pal.text).multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 12).background(pal.panel2, in: RoundedRectangle(cornerRadius: 22))
                    .padding(.horizontal, 24).padding(.top, 60).onTapGesture { router.toast = nil }
            }
        }
        .alert("No se pudo importar", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("Ok", role: .cancel) {}
        } message: { Text(model.problem ?? "") }
    }
    private func hook() {
        RutaFuentes.photo = { r, id in await RouteStore.shared.photo(r, id) }
        RutaFuentes.satTile = { z, x, y in MapTiles.local(.sat, TileId(z, x, y)) }
        RutaFuentes.usesPace = { RutasPrefs.shared.pace($0) }
    }
    // Estados para las fotos de prueba.
    private func demo() {
        guard Demo.on else { return }
        let parts = Demo.screen.split(separator: "-").map(String.init)
        guard parts.first == "rutas", parts.count > 1 else { return }
        if parts.contains("mapa") { RutasMapa.shared.satellite = false } else { RutasMapa.shared.satellite = true }
        switch parts[1] {
        case "detalle", "fotos", "compartir": model.open(parts[1] == "fotos" ? DemoRoutes.photosId : DemoRoutes.colorsId)
        case "propia": model.open(RouteStore.shared.items.first?.id ?? DemoRoutes.colorsId)
        case "lista": route.demo(recording: false); model.screen = .record
        // Correr: rutas-correr-lista[-pista], rutas-carrera, rutas-editar, rutas-pista,
        // rutas-correr-series, rutas-correr-pista, rutas-correr-pistaseries, rutas-correr-guardada[-series].
        case "carrera", "editar", "pista", "correr":
            let p = RutasPrefs.shared, what = parts.count > 2 ? parts[2] : "lista"
            p.sport = .correr; p.runId = parts[1] == "pista" || parts.contains("pista") ? nil : "8x400"; p.runTrack = parts.contains("pista"); p.runLap = 400
            switch what {
            case "series": route.demo(recording: true, run: "8x400"); model.screen = .record
            case "pista": route.demo(recording: true, track: 400); model.screen = .record
            case "pistaseries": route.demo(recording: true, run: "8x400", track: 400); model.screen = .record
            case "guardada": let r = RutaDemo.carrera(series: parts.contains("series")); RouteStore.shared.save(r); model.open(r.id)
            default: route.demo(recording: false); model.screen = .record
            }
        case "grabando": route.demo(recording: true, guide: parts.contains("guia") ? Self.guideDemo : nil); model.screen = .record
        default: break
        }
    }
    private static var guideDemo: RouteGuide { RouteGuide(routeId: "x", name: "Prueba", segments: DemoRoutes.colors.segments, meters: 25, seconds: 10) }
}

// ---------- Botones sobre el mapa ----------
// Vidrio oscuro con letra blanca: se leen igual sobre el satélite y el mapa.
// Sobre el mapa de senderos, que es claro, llevan más fondo.
private struct MapGlass<S: Shape>: ViewModifier {
    @ObservedObject private var map = RutasMapa.shared
    let shape: S
    func body(content: Content) -> some View {
        content.glass(shape, tint: .black.opacity(0.5), interactive: true)
            .background(Color.black.opacity(map.satellite ? 0 : 0.42), in: shape)
    }
}
private extension View { func mapGlass<S: Shape>(_ s: S) -> some View { modifier(MapGlass(shape: s)) } }
struct MapPill: View {
    let title: String
    var symbol: String?
    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.subheadline.bold()) }
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
        .foregroundStyle(.white).shadow(color: .black.opacity(0.4), radius: 1, y: 1)
        .padding(.horizontal, 14).frame(minHeight: 44)
        .mapGlass(Capsule())
        .contentShape(Capsule())
        .environment(\.colorScheme, .dark)
    }
}
struct MapIcon: View {
    let symbol: String
    var on = false
    var size: CGFloat = 44
    var body: some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .bold))
            .foregroundStyle(on ? Color(hex: "#7cc4ff") : .white).shadow(color: .black.opacity(0.4), radius: 1, y: 1)
            .frame(width: size, height: size)
            .mapGlass(Circle())
            .contentShape(Circle())
            .environment(\.colorScheme, .dark)
    }
}
// Cambia entre la foto satelital y el mapa de senderos: dice a cuál va.
struct LayerButton: View {
    @ObservedObject private var map = RutasMapa.shared
    var body: some View {
        Button { Haptics.tap(); map.satellite.toggle() } label: { MapPill(title: map.satellite ? "Mapa" : "Satélite", symbol: map.satellite ? "map" : "globe.americas.fill") }
            .buttonStyle(.plain)
            .accessibilityLabel(map.satellite ? "Ver el mapa de senderos" : "Ver el satélite")
    }
}
struct FollowButton: View {
    @ObservedObject private var map = RutasMapa.shared
    var body: some View {
        Button { Haptics.tap(); map.setFollowing(!map.following) } label: { MapIcon(symbol: map.following ? "location.fill" : "location", on: map.following) }
            .buttonStyle(.plain).accessibilityLabel("Seguir mi posición").accessibilityAddTraits(map.following ? .isSelected : [])
    }
}

// ---------- Inicio ----------
struct RutasHome: View {
    @ObservedObject var model: RutasModel
    @ObservedObject private var store = RouteStore.shared
    @ObservedObject private var map = RutasMapa.shared
    @Environment(\.dismiss) private var dismiss
    @State private var sheet: Sheet?
    @State private var picking = false
    enum Sheet: String, Identifiable { case open, info, zones; var id: String { rawValue } }

    var body: some View {
        ZStack {
            MapaView(insets: EdgeInsets(top: 60, leading: 12, bottom: 84, trailing: 12)).ignoresSafeArea()
            VStack(spacing: 10) {
                HStack(alignment: .top) {
                    Button { dismiss() } label: { MapPill(title: "GymTrack", symbol: "chevron.left") }.buttonStyle(.plain).accessibilityLabel("Volver a GymTrack")
                    Spacer()
                    VStack(alignment: .trailing, spacing: 10) {
                        LayerButton()
                        Button { sheet = .info } label: { MapIcon(symbol: "info") }.buttonStyle(.plain).accessibilityLabel("Información de Rutas")
                        FollowButton()
                        Button { sheet = .zones } label: { MapIcon(symbol: "square.and.arrow.down") }.buttonStyle(.plain).accessibilityLabel("Mapas sin señal")
                        Text("Sin señal").font(.caption2.bold()).foregroundStyle(.white).shadow(color: .black, radius: 2).accessibilityHidden(true).padding(.top, -7)
                    }
                }
                if let n = store.note {
                    Text(n).font(.footnote.weight(.medium)).foregroundStyle(.white).multilineTextAlignment(.center)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(Color(hex: "#0b0d10").opacity(0.78), in: RoundedRectangle(cornerRadius: 14))
                }
                Spacer()
                HStack(spacing: 12) {
                    big("Abrir ruta", "list.bullet") { sheet = .open }
                    big("Nueva ruta", "play.fill") { model.newRoute() }
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 22)
        }
        .onAppear { map.home(); if Demo.screen == "rutas-abrir" { sheet = .open }; if Demo.screen == "rutas-zonas" { sheet = .zones }; if Demo.screen == "rutas-info" { sheet = .info } }
        .sheet(item: $sheet) { s in
            switch s {
            case .open: AbrirRuta(model: model) {
                sheet = nil
                Task { try? await Task.sleep(nanoseconds: 450_000_000); picking = true }      // cuando termina de bajar la ventana
            }
            case .info: RutasInfo { sheet = .open }
            case .zones: ZonasSheet(view: map.visibleBox)
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: RutasModel.types, allowsMultipleSelection: true) { r in
            switch r {
            case .success(let u): Task { await model.importFiles(u) }
            case .failure(let e): model.problem = e.localizedDescription
            }
        }
    }
    private func big(_ t: String, _ s: String, _ run: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); run() } label: {
            HStack(spacing: 9) { Image(systemName: s).font(.headline); Text(t).font(.headline).lineLimit(1).minimumScaleFactor(0.7) }
                .foregroundStyle(.white).shadow(color: .black.opacity(0.4), radius: 1, y: 1)
                .frame(maxWidth: .infinity, minHeight: 58)
                .mapGlass(Capsule()).contentShape(Capsule())
                .environment(\.colorScheme, .dark)
        }
        .buttonStyle(.plain)
    }
}

private struct AbrirRuta: View {
    @ObservedObject var model: RutasModel
    @ObservedObject private var store = RouteStore.shared
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    let pick: () -> Void

    var body: some View {
        let shown = store.items.filter { model.filter == nil || $0.route.sport == model.filter }
        SheetPage("Abrir ruta") {
            Button(action: pick) { Label("Importar ruta (GPX, KML o FIT)", systemImage: "square.and.arrow.up") }.buttonStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("Todas", nil)
                    ForEach(Sport.allCases) { chip($0.label, $0) }
                }
            }
            LazyVStack(spacing: 10) {
                if model.filter == nil || model.filter == .senderismo, RutaDemo.visible() { demo(RutaDemo.route, "Hecha para ver los colores por pendiente. No es un sendero grabado.") }
                if RutaDemo.visible(DemoRoutes.photosId), let r = RutaDemo.withPhotos(shown.map(\.route)) { demo(r, "Copia de tu ruta con fotos de ejemplo.") }
                ForEach(shown) { card($0) }
            }
            if shown.isEmpty {
                EmptyNote(store.items.isEmpty ? "Todavía no hay rutas. Importá un GPX de Wikiloc, Strava o Garmin, o grabá una nueva." : "No hay rutas de este deporte.")
            }
        }
    }
    private func chip(_ t: String, _ s: Sport?) -> some View {
        let on = model.filter == s
        return Button { Haptics.tap(); model.filter = s } label: {
            Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(on ? pal.onAccent : pal.text)
                .padding(.horizontal, 14).frame(minHeight: 40)
                .background(on ? pal.accent : pal.panel2, in: Capsule()).overlay(Capsule().stroke(pal.line, lineWidth: on ? 0 : 1))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func open(_ id: String) { dismiss(); model.open(id) }
    private func card(_ i: RouteItem) -> some View {
        let r = i.route
        return Button { open(i.id) } label: {
            Card {
                HStack(alignment: .firstTextBaseline) {
                    Text(r.name).font(.headline).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Label(r.sport.label, systemImage: r.sport.symbol).font(.caption.weight(.semibold)).foregroundStyle(pal.muted).labelStyle(.titleAndIcon)
                }
                Text(i.dateText + (r.synced ? "" : " · solo en este teléfono")).font(.caption).foregroundStyle(pal.muted).padding(.top, -6)
                HStack(spacing: 14) {
                    Text(RouteFormat.km(r.stats.distance)).fontWeight(.bold)
                    if let m = i.moving { Text(RouteFormat.duration(m)) }
                    if r.stats.gain > 0 || r.stats.loss > 0 { Text("↑ \(RouteFormat.meters(r.stats.gain))") }
                    if !r.waypoints.isEmpty { Text(r.waypoints.count == 1 ? "1 punto" : "\(r.waypoints.count) puntos") }
                }
                .font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .buttonStyle(.plain)
    }
    private func demo(_ r: Route, _ note: String) -> some View {
        Button { open(r.id) } label: {
            Card {
                HStack(alignment: .firstTextBaseline) {
                    Text(r.id == DemoRoutes.colorsId ? "Ruta de prueba (colores)" : r.name).font(.headline).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Text("Prueba").font(.caption.weight(.semibold)).padding(.horizontal, 9).padding(.vertical, 3).background(pal.panel2, in: Capsule())
                }
                Text(note).font(.caption).foregroundStyle(pal.muted).multilineTextAlignment(.leading).padding(.top, -6)
                HStack(spacing: 14) {
                    if r.id == DemoRoutes.colorsId { HStack(spacing: 3) { ForEach(SlopeClass.all, id: \.hex) { Capsule().fill(Color(hex: $0.hex)).frame(width: 14, height: 5) } } }
                    Text(RouteFormat.km(r.stats.distance)).fontWeight(.bold)
                    Text("↑ \(RouteFormat.meters(r.stats.gain))")
                }
                .font(.subheadline.monospacedDigit())
            }
        }
        .buttonStyle(.plain)
    }
}

private struct RutasInfo: View {
    @ObservedObject private var map = RutasMapa.shared
    @Environment(\.pal) private var pal
    let openList: () -> Void
    var body: some View {
        SheetPage("Rutas", detents: [.medium, .large]) {
            Group {
                Text("Grabá tus caminatas, senderos, carreras y vueltas en bici, o importá un GPX, KML o FIT de Wikiloc, Strava o Garmin.")
                Text("Graba con la pantalla apagada y usa el barómetro del iPhone para medir cuánto subís y bajás.")
                Text("El botón Satélite / Mapa cambia entre la foto satelital y el mapa de senderos con curvas de nivel.")
            }
            .font(.subheadline).foregroundStyle(pal.muted)
            if ZonasMapa.shared.hasSatellite {
                Toggle(isOn: $map.forceOffline) { AjustesLabel(title: "Usar el satélite bajado", note: "Sin señal se usa solo. Prendelo si la señal es mala y el mapa no carga.") }.tint(pal.heat)
            }
            if !RutaDemo.visible() || !RutaDemo.visible(DemoRoutes.photosId) {
                Button("Mostrar las rutas de prueba") { RutaDemo.setVisible(true); RutaDemo.setVisible(true, DemoRoutes.photosId); openList() }.buttonStyle(.secondary)
            }
            Text(map.credit).font(.caption2).foregroundStyle(pal.muted)
        }
    }
}
