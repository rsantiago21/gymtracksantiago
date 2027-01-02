// "Listo para empezar" y la grabación.
import GymTrackCore
import PhotosUI
import SwiftUI

// GPS listo ±5 m
private struct GpsState: View {
    @ObservedObject private var route = RouteSession.shared
    @Environment(\.pal) private var pal
    var body: some View {
        let a = route.last.map { Int($0.acc.rounded()) }
        let color: Color = route.bySteps ? pal.green : a == nil ? pal.muted : a! < 10 ? pal.green : a! <= Int(RouteTrack.maxAccuracy) ? pal.orange : pal.danger
        let text: String = route.bySteps ? "Contando tus pasos" : a == nil ? "Buscando GPS…" : a! <= Int(RouteTrack.maxAccuracy) ? "GPS listo ±\(a!) m" : "GPS débil ±\(a!) m"
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(color)
        }
        .lineLimit(1)
    }
}
private struct SinPermiso: View {
    @Environment(\.pal) private var pal
    var imprecise = false
    private var reason: String {
        imprecise ? "Está apagada la «Ubicación precisa» y así no se puede grabar. Activala en Ajustes › GymTrack › Ubicación."
                  : "Sin permiso de ubicación. Activalo en Ajustes › GymTrack › Ubicación."
    }
    var body: some View {
        VStack(spacing: 8) {
            Text(reason).font(.footnote.weight(.medium)).foregroundStyle(pal.danger).multilineTextAlignment(.center)
            Button("Abrir Ajustes del iPhone") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.buttonStyle(.secondary)
        }
    }
}
private struct Panel<C: View>: View {
    @Environment(\.pal) private var pal
    @ViewBuilder var content: C
    var body: some View {
        VStack(spacing: 14) { content }
            .foregroundStyle(pal.text).padding(16)
            .background(pal.bg.opacity(0.9), in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(pal.line, lineWidth: 1))
            .padding(.horizontal, 10).padding(.bottom, 14)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

// Todavía no graba nada: posición, GPS, deporte y el botón grande Empezar.
struct RutaLista: View {
    @ObservedObject var model: RutasModel
    @ObservedObject private var route = RouteSession.shared
    @ObservedObject private var map = RutasMapa.shared
    @State private var sport = RutasPrefs.shared.sport
    @State private var centered = false
    @ObservedObject private var prefs = RutasPrefs.shared
    @Environment(\.pal) private var pal
    private var track: Bool { sport == .correr && prefs.runTrack && route.guide == nil }

    var body: some View {
        ZStack {
            MapaView(insets: EdgeInsets(top: 60, leading: 12, bottom: 300, trailing: 12)).ignoresSafeArea()
            if track { pal.bg.ignoresSafeArea() }
            VStack {
                HStack(alignment: .top) {
                    Button { route.leaveReady(); model.screen = .home } label: { MapPill(title: "Rutas", symbol: "chevron.left") }.buttonStyle(.plain)
                    Spacer()
                    if !track { VStack(alignment: .trailing, spacing: 10) { LayerButton(); FollowButton() } }
                }
                .padding(.horizontal, 12).padding(.top, 6)
                Spacer()
                Panel {
                    ViewThatFits(in: .horizontal) {
                        HStack { title; Spacer(); GpsState() }
                        VStack(spacing: 6) { title; GpsState() }
                    }
                    if let g = route.guide { Label(g.name, systemImage: "location.north.fill").font(.subheadline.weight(.semibold)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
                    DeportePicker(sport: $sport)
                    if sport == .correr { CarreraOpciones(guided: route.guide != nil) }
                    if !route.canStart(sport) { SinPermiso(imprecise: route.imprecise) }
                    Button { Haptics.thump(); route.start(sport) } label: { Label("Empezar", systemImage: "play.fill").font(.title3.bold()).frame(minHeight: 60) }
                        .buttonStyle(.primary).disabled(!route.canStart(sport))
                }
            }
        }
        .onChange(of: sport) { _, s in RutasPrefs.shared.sport = s }
        .onAppear {
            map.warm(); map.clear()
            if let g = route.guide {
                map.guide(g.segments)
                map.fit(Geo.bounds(g.segments), UIEdgeInsets(top: 120, left: 40, bottom: 330, right: 70))
                map.showMe(true)
            } else { map.setFollowing(true) }
            if Demo.fakeRoute, let l = route.last { map.setDemoMe(l.lat, l.lon); if route.guide == nil { map.setFollowing(true) } }
        }
        // Con la primera posición se acerca a donde estás.
        .onChange(of: route.last != nil) { _, has in if has, !centered, route.guide == nil { centered = true; map.setFollowing(true) } }
    }
    private var title: some View { Text(route.guide == nil ? "Listo para empezar" : "Listo para seguir la ruta").font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.8) }
}

struct RutaGrabando: View {
    @ObservedObject var model: RutasModel
    @ObservedObject private var route = RouteSession.shared
    @ObservedObject private var prefs = RutasPrefs.shared
    @ObservedObject private var map = RutasMapa.shared
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var leave = false
    @State private var sheet: Sheet?
    @State private var wasRunning = false
    @State private var drawn = -1
    enum Sheet: String, Identifiable { case point, finish; var id: String { rawValue } }

    var body: some View {
        Group { if route.run?.track != nil { pista } else { mapa } }
        .alert("¿Volver a GymTrack?", isPresented: $leave) {
            Button("Cancelar", role: .cancel) {}
            Button("Volver") { dismiss() }
        } message: { Text(route.paused ? "La ruta queda en pausa. La ves en la barra de abajo y con un toque volvés." : "La ruta sigue grabando. La ves en la barra de abajo y con un toque volvés.") }
        .sheet(item: $sheet) { s in
            switch s {
            case .point: PuntoSheet()
            case .finish: TerminarSheet(back: { if wasRunning { route.resume() } }) { r in model.screen = r.map { .detail($0.id) } ?? .home }
            }
        }
    }
    private var state: some View {
        Text("\(route.sport.label) · \(route.paused ? "En pausa" : route.autoPaused ? "Auto-pausa" : "Grabando")").font(.footnote.bold()).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(route.paused || route.autoPaused ? pal.muted : pal.orange)
    }
    // En pista el botón de color es Vuelta: Pausar queda aparte, para no confundirlos corriendo.
    @ViewBuilder private var pauseButton: some View {
        let b = Button { Haptics.thump(); route.paused ? route.resume() : route.pause() } label: {
            Label(route.paused ? "Seguir" : "Pausar", systemImage: route.paused ? "play.fill" : "pause.fill").font(.headline).frame(minHeight: 60)
        }
        if route.run?.track != nil, !route.paused { b.buttonStyle(.secondary) } else { b.buttonStyle(.primary) }
    }
    private var finishButton: some View { side("Terminar", "stop.fill") { wasRunning = !route.paused; route.pause(); sheet = .finish } }

    // En pista no hay mapa: números grandes y el botón Vuelta.
    private var pista: some View {
        VStack(spacing: 14) {
            HStack {
                Button { leave = true } label: { MapPill(title: "GymTrack", symbol: "chevron.left") }.buttonStyle(.plain).accessibilityLabel("Volver a GymTrack")
                Spacer(); state; VoiceButton(place: .run)
            }
            PistaNumeros()
            HStack(spacing: 10) { pauseButton; finishButton }
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 14)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .background(pal.bg.ignoresSafeArea())
    }

    private var mapa: some View {
        ZStack {
            MapaView(insets: EdgeInsets(top: 60, leading: 12, bottom: route.run?.workout == nil ? 280 : 470, trailing: 12)).ignoresSafeArea()
            VStack {
                HStack(alignment: .top) {
                    Button { leave = true } label: { MapPill(title: "GymTrack", symbol: "chevron.left") }.buttonStyle(.plain).accessibilityLabel("Volver a GymTrack")
                    Spacer()
                    VStack(alignment: .trailing, spacing: 10) { LayerButton(); FollowButton() }
                }
                .padding(.horizontal, 12).padding(.top, 6)
                Spacer()
                Panel {
                    HStack { GpsState(); Spacer(); state; if route.run != nil { VoiceButton(place: .run) } }
                    PasoCarrera()
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        cell("Tiempo") { RouteClockText() }
                        cell("Distancia") { Text(RouteFormat.km(route.stats.distance)) }
                        Button { Haptics.tap(); prefs.setPace(route.sport, !prefs.pace(route.sport)) } label: {
                            cell(prefs.pace(route.sport) ? "Ritmo" : "Velocidad") { Text(RouteFormat.paceOrSpeed(distance: route.stats.distance, seconds: route.stats.movingTime, pace: prefs.pace(route.sport))) }
                        }
                        .buttonStyle(.plain).accessibilityHint("Cambia entre ritmo y velocidad")
                        cell("Subida") { Text(RouteFormat.meters(route.stats.gain)) }
                    }
                    if route.guide != nil {
                        let off = route.offRoute, d = route.lineDistance.map { "\(Int($0.rounded()))" } ?? "–"
                        Label(off ? "Fuera de la ruta: a \(d) m de la línea" : "Faltan \(RouteFormat.km(route.remaining ?? 0)) · a \(d) m de la línea", systemImage: off ? "exclamationmark.triangle.fill" : "location.north.fill")
                            .font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(off ? Color(hex: "#0b0d10") : pal.text).lineLimit(2)
                            .frame(maxWidth: .infinity).padding(.vertical, 9).padding(.horizontal, 10)
                            .background(off ? pal.orange : pal.panel2, in: RoundedRectangle(cornerRadius: 12))
                    }
                    if route.denied || route.imprecise { SinPermiso(imprecise: route.imprecise) }
                    HStack(spacing: 10) {
                        side("Punto", "mappin.and.ellipse") { sheet = .point }
                        pauseButton
                        finishButton
                    }
                }
            }
        }
        .onAppear { paint(); map.setFollowing(true) }
        .onChange(of: route.last?.time) { _, _ in line() }
        .onChange(of: route.waypoints) { _, w in map.points(w) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in line() }
    }
    private func cell<T: View>(_ label: String, @ViewBuilder _ value: () -> T) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption).foregroundStyle(pal.muted)
            value().font(.title.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
    private func side(_ t: String, _ s: String, _ run: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); run() } label: {
            VStack(spacing: 4) { Image(systemName: s).font(.headline); Text(t).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7) }
                .frame(width: 78, height: 60).background(pal.panel2, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(pal.line, lineWidth: 1)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    private func paint() {
        map.warm(); map.clear()
        if let g = route.guide { map.guide(g.segments) }
        map.points(route.waypoints)
        drawn = -1; line(); map.showMe(true)
        if Demo.fakeRoute, let l = route.last { map.setDemoMe(l.lat, l.lon) }
    }
    private func line() {
        // Con la pantalla apagada no hay nada que dibujar: gasta batería.
        guard route.revision != drawn, UIApplication.shared.applicationState != .background else { return }
        drawn = route.revision; map.setLive(route.segments)
    }
}

private struct PuntoSheet: View {
    @ObservedObject private var route = RouteSession.shared
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var type = WaypointType.otro
    @State private var name = ""
    @State private var note = ""
    @State private var photo: UIImage?
    @State private var picked: PhotosPickerItem?
    @State private var camera = false
    @State private var failed = false

    var body: some View {
        SheetPage("Nuevo punto") {
            if let l = route.last {
                Text("Se marca donde estás ahora (±\(Int(l.acc.rounded())) m).").font(.subheadline).foregroundStyle(pal.muted)
            } else { Text("Todavía no hay posición para marcar el punto.").font(.subheadline).foregroundStyle(pal.orange) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 10) {
                ForEach(WaypointType.allCases) { t in
                    Button { Haptics.tap(); type = t } label: {
                        VStack(spacing: 5) {
                            Image(systemName: t.symbol).font(.headline).foregroundStyle(Color(hex: "#0b0d10")).frame(width: 44, height: 44).background(Color(hex: t.hex), in: Circle())
                            Text(t.label).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .padding(.vertical, 8).frame(maxWidth: .infinity)
                        .background(type == t ? pal.panel2 : .clear, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(type == t ? pal.accent : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(type == t ? .isSelected : [])
                }
            }
            TextField("Nombre (ej. árbol grande)", text: $name).box()
            TextField("Nota (opcional)", text: $note, axis: .vertical).lineLimit(2...5).box()
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill().frame(height: 160).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 14))
                Button("Quitar la foto") { self.photo = nil; picked = nil }.buttonStyle(.secondary)
            } else {
                HStack(spacing: 10) {
                    if Camara.available, !Camara.denied { Button { camera = true } label: { Label("Tomar foto", systemImage: "camera") }.buttonStyle(.secondary) }
                    PhotosPicker(selection: $picked, matching: .images) { Label("De la galería", systemImage: "photo") }.buttonStyle(.secondary)
                }
            }
        }
        // Siempre a la vista, también con el teclado abierto.
        .safeAreaInset(edge: .bottom) {
            Button("Guardar punto") {
                if route.addPoint(type, name: name.trimmingCharacters(in: .whitespacesAndNewlines), note: note.trimmingCharacters(in: .whitespacesAndNewlines), photo: photo) { Haptics.success(); dismiss() } else { failed = true }
            }
            .buttonStyle(.primary).disabled(route.last == nil)
            .padding(.horizontal, 18).padding(.vertical, 10).background(pal.bg)
        }
        .onChange(of: picked) { _, p in
            Task { if let d = try? await p?.loadTransferable(type: Data.self) { photo = await Task.detached { PhotoMeta.image(d) }.value } }
        }
        .fullScreenCover(isPresented: $camera) { Camara { i in camera = false; if let i { photo = i } }.ignoresSafeArea() }
        .alert("Sin GPS", isPresented: $failed) { Button("Ok", role: .cancel) {} } message: { Text("No se pudo marcar el punto todavía.") }
    }
}
private struct TerminarSheet: View {
    @ObservedObject private var route = RouteSession.shared
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    let back: () -> Void
    let done: (Route?) -> Void
    @State private var name = ""
    @State private var saving = false
    @State private var over = false
    @State private var ask = false
    @State private var full = false                 // no hay espacio en el teléfono
    private var suggested: String { "\(route.sport.label) \(Dates.weekDayMonth(Date(timeIntervalSince1970: (route.startedAt ?? Date().timeIntervalSince1970 * 1000) / 1000)).split(separator: " ").dropFirst().joined(separator: " "))" }

    var body: some View {
        SheetPage("Terminar ruta", detents: [.medium, .large]) {
            Text(route.run?.track != nil ? "\(RouteFormat.km(route.stats.distance)) · \(RouteFormat.duration(route.elapsed()))\(route.run!.lapCount > 0 ? " · \(route.run!.lapCount) \(route.run!.lapCount == 1 ? "vuelta" : "vueltas")" : "")"
                 : "\(RouteFormat.km(route.stats.distance)) · \(RouteFormat.duration(route.stats.movingTime)) en movimiento · ↑ \(RouteFormat.meters(route.stats.gain))").font(.subheadline.monospacedDigit()).foregroundStyle(pal.muted)
            TextField("Nombre", text: $name).box()
            Button {
                guard !saving else { return }
                saving = true; over = true
                let n = name.trimmingCharacters(in: .whitespacesAndNewlines), s = suggested
                Task {
                    let r = await route.finish(name: n.isEmpty ? s : String(n.prefix(120)))
                    if r == nil, route.isOn { saving = false; over = false; full = true; return }
                    dismiss(); done(r)
                    if r == nil { Router.shared.say("No había nada grabado para guardar") }
                }
            } label: { if saving { ProgressView() } else { Text("Guardar") } }
            .buttonStyle(.primary)
            if full { Text("No se pudo guardar: el teléfono no tiene espacio. Liberá un poco y tocá Guardar otra vez. La grabación sigue acá, en pausa.").font(.footnote.weight(.medium)).foregroundStyle(pal.danger) }
            Button("Seguir grabando") { dismiss() }.buttonStyle(.secondary).disabled(saving)
            Button("Descartar ruta") { ask = true }.buttonStyle(.plain).font(.subheadline.weight(.semibold)).foregroundStyle(pal.danger).frame(maxWidth: .infinity, minHeight: 44).disabled(saving)
        }
        .interactiveDismissDisabled(saving)
        .onAppear { name = suggested }
        .onDisappear { if !over { back() } }
        .alert("¿Descartar la ruta?", isPresented: $ask) {
            Button("Cancelar", role: .cancel) {}
            Button("Descartar", role: .destructive) { over = true; route.discard(); dismiss(); done(nil) }
        } message: { Text("No se guarda nada de esta grabación.") }
    }
}
