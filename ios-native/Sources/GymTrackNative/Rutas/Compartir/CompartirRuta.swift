// Compartir una ruta. Primero el sticker transparente, después el video (vuelo
// 3D o mapa plano) y la imagen para Instagram; el GPX, que casi no se usa, va
// chico abajo. Cada opción se ve antes de compartirla.
import AVFoundation
import GymTrackCore
import SwiftUI
import UIKit

struct CompartirRuta: View {
    @StateObject private var model: CompartirModel
    init(route: Route) { _model = StateObject(wrappedValue: CompartirModel(route)) }
    var body: some View {
        CompartirBody(model: model)
            .themed()
            .interactiveDismissDisabled(model.progress != nil)
            .task { await model.start(); await CompartirDemo.run(model) }
            .onDisappear { model.close() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in model.wentAway() }
    }
}

private struct CompartirBody: View {
    @ObservedObject var model: CompartirModel
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    @State private var sharing: SharedFile?

    var body: some View {
        VStack(spacing: 12) {
            top
            Segments(options: ShareKind.allCases.map { ($0, $0.rawValue) }, selection: $model.kind)
                .frame(maxWidth: 340).padding(.horizontal, 24)
                .disabled(model.progress != nil)
            CompartirPreview(model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 20)
                .contentShape(Rectangle())
                .gesture(swipe)
            CompartirFoot(model: model) { sharing = SharedFile(url: $0) }
        }
        .padding(.top, 12).padding(.bottom, 6)
        .background(pal.bg.ignoresSafeArea())
        // Con letra muy grande la vista previa quedaría sin lugar.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sheet(item: $sharing) { f in ShareSheet(items: [f.url]).presentationDetents([.medium, .large]) }
    }
    private var top: some View {
        ZStack {
            Text("Compartir").font(.headline)
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.subheadline.bold()).frame(width: 36, height: 36).background(pal.panel2, in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Cerrar")
                .disabled(model.progress != nil).opacity(model.progress != nil ? 0.4 : 1)
            }
        }
        .padding(.horizontal, 14)
    }
    // Pasar de lado también cambia de opción.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 30).onEnded { g in
            let all = ShareKind.allCases
            guard model.progress == nil, abs(g.translation.width) > 60, abs(g.translation.width) > abs(g.translation.height) * 1.5,
                  let i = all.firstIndex(of: model.kind), let next = all[safe: i + (g.translation.width < 0 ? 1 : -1)] else { return }
            model.kind = next
            Haptics.tap()
        }
    }
}

// ---------- Vista previa ----------
private struct CompartirPreview: View {
    @ObservedObject var model: CompartirModel
    var body: some View {
        if model.failed {
            EmptyNote("Esta ruta no tiene línea para dibujar.")
        } else {
            switch model.kind {
            case .sticker: StickerBox(image: model.sticker, name: model.route.name)
            case .image: StoryBox { imageContent }
            case .video: StoryBox { videoContent }
            }
        }
    }
    @ViewBuilder private var imageContent: some View {
        if let i = model.image {
            Image(uiImage: i).resizable().scaledToFit().accessibilityLabel("Imagen de \(model.route.name) para una historia")
        } else { Waiting(text: "Cargando el satélite…") }
    }
    @ViewBuilder private var videoContent: some View {
        if let u = model.videoURL {
            LoopPlayer(url: u).accessibilityLabel("Video de \(model.route.name)")
        } else if model.video == .drone {
            if let d = model.drone {
                DronePreview(drone: d).accessibilityLabel("Así se ve el vuelo 3D")
                if !model.droneReady { Waiting(text: "Cargando el satélite…") }
            } else { Waiting(text: "Preparando el vuelo…") }
        } else if let f = model.flat {
            FlatPreview(art: f, seconds: Double(model.seconds), paused: model.progress != nil).accessibilityLabel("Así se ve el video")
        } else { Waiting(text: "Cargando el satélite…") }
    }
}

private struct Waiting: View {
    let text: String
    var body: some View {
        VStack(spacing: 10) {
            ProgressView().tint(.white)
            Text(text).font(.footnote.weight(.semibold)).foregroundStyle(.white)
        }
        .padding(16).background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
private struct StoryBox<C: View>: View {
    @ViewBuilder var content: C
    var body: some View {
        ZStack { Color(hex: "#0e1116"); content }
            .aspectRatio(9 / 16, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.16), lineWidth: 1))
    }
}
// Cuadritos: lo que se ve detrás es transparente.
private struct StickerBox: View {
    let image: UIImage?
    let name: String
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().background { Checker() }
                    .clipShape(RoundedRectangle(cornerRadius: 22))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.16), lineWidth: 1))
                    .accessibilityLabel("Sticker de \(name): la línea y los números, sin fondo")
            } else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
private struct Checker: View {
    var body: some View {
        Canvas { c, size in
            let s: CGFloat = 11
            c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: "#2c323a")))
            var p = Path()
            for y in 0...Int(size.height / s) { for x in 0...Int(size.width / s) where (x + y) % 2 == 0 { p.addRect(CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: s, height: s)) } }
            c.fill(p, with: .color(Color(hex: "#3a414b")))
        }
    }
}

// ---------- Botones ----------
private struct CompartirFoot: View {
    @ObservedObject var model: CompartirModel
    @Environment(\.pal) private var pal
    let share: (URL) -> Void
    @State private var copied = false

    var body: some View {
        VStack(spacing: 10) {
            if model.kind == .video { VideoOptions(model: model) }
            Text(model.note).font(.subheadline).foregroundStyle(model.message == nil ? pal.muted : pal.text)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 20)
                .fixedSize(horizontal: false, vertical: true)
            if let p = model.progress { VideoProgress(model: model, value: p) } else { buttons }
            Button("Exportar GPX") { if let u = model.gpxFile() { share(u) } }
                .buttonStyle(.plain).font(.footnote.weight(.semibold)).foregroundStyle(pal.muted)
                .frame(minHeight: 44).padding(.horizontal, 16).contentShape(Rectangle())
                .disabled(model.progress != nil)
        }
        .padding(.horizontal, 16).frame(maxWidth: 480)
    }
    @ViewBuilder private var buttons: some View {
        if model.kind == .video && model.videoURL == nil {
            Button { Haptics.thump(); model.createVideo() } label: { Label("Crear video", systemImage: "film") }
                .buttonStyle(.primary).disabled(!model.canCreate)
        } else {
            Button { if let u = model.file { share(u) } } label: { Label("Compartir", systemImage: "square.and.arrow.up") }
                .buttonStyle(.primary).disabled(model.file == nil)
            HStack(spacing: 10) {
                if model.kind == .sticker {
                    Button { model.copySticker() } label: { Label("Copiar", systemImage: "doc.on.doc") }.buttonStyle(.secondary)
                }
                if model.kind == .video {
                    Button { model.watchAgain() } label: { Label("Hacer otro", systemImage: "arrow.counterclockwise") }.buttonStyle(.secondary)
                }
                Button { Task { await model.save() } } label: { Label("Guardar en Fotos", systemImage: "square.and.arrow.down") }.buttonStyle(.secondary)
            }
            .disabled(model.file == nil)
            if model.kind == .video && model.video == .flat && !RutasPrefs.shared.videoCredit {
                Button("Copiar el crédito para la descripción") { UIPasteboard.general.string = SatImage.caption; Haptics.success(); copied = true }
                    .buttonStyle(.secondary)
                if copied { Text("Copiado").font(.footnote).foregroundStyle(pal.muted) }
            }
        }
    }
}
private struct VideoOptions: View {
    @ObservedObject var model: CompartirModel
    @Environment(\.pal) private var pal
    @State private var choosing = false
    var body: some View {
        VStack(spacing: 8) {
            Segments(options: [(VideoKind.drone, "Vuelo 3D"), (VideoKind.flat, "Mapa plano")], selection: $model.video)
            HStack(spacing: 8) {
                Segments(options: CompartirModel.lengths.map { ($0, "\($0) s") }, selection: $model.seconds)
                    .accessibilityLabel("Duración del video")
                Button { Haptics.tap(); choosing = true } label: {
                    Label("Datos", systemImage: "checklist").font(.footnote.weight(.bold)).lineLimit(1).fixedSize()
                        .foregroundStyle(pal.text)
                        .padding(.horizontal, 14).frame(minHeight: 40)
                        .background(pal.panel2, in: Capsule()).overlay(Capsule().stroke(pal.line, lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).disabled(model.offered.isEmpty)
                .accessibilityLabel("Datos del video: \(model.shownCount) de \(model.offered.count) marcados")
            }
        }
        .sheet(isPresented: $choosing) { VideoDataSheet(model: model) }
        .disabled(model.progress != nil).opacity(model.progress != nil ? 0.5 : 1)
    }
}
// La lista para marcar qué datos salen. Lo que se marca se ve de una vez en la
// vista previa, que queda a la vista arriba.
private struct VideoDataSheet: View {
    @ObservedObject var model: CompartirModel
    @Environment(\.pal) private var pal
    var body: some View {
        SheetPage("Datos del video", detents: [.medium, .large]) {
            VStack(spacing: 0) {
                ForEach(model.offered) { k in
                    let on = model.shows(k)
                    Button { Haptics.tap(); model.toggle(k) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? pal.accent : pal.muted)
                            Text(model.title(k)).font(.body.weight(.medium)).foregroundStyle(pal.text).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    if k != model.offered.last { Rectangle().fill(pal.line).frame(height: 1).padding(.leading, 36) }
                }
            }
            Text("Solo cambia el video. El sticker y la imagen quedan igual.").font(.footnote).foregroundStyle(pal.muted)
        }
    }
}
private struct VideoProgress: View {
    @ObservedObject var model: CompartirModel
    @Environment(\.pal) private var pal
    let value: Double
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Creando… \(Int(value * 100)) %").font(.subheadline.weight(.semibold).monospacedDigit())
                Spacer()
                if let s = model.left { Text(s < 60 ? "Faltan \(max(1, s)) s" : "Faltan \(Int((Double(s) / 60).rounded(.up))) min").font(.footnote.monospacedDigit()).foregroundStyle(pal.muted) }
            }
            Bar(value: value)
            Button("Cancelar") { model.cancelVideo() }.buttonStyle(.secondary)
        }
    }
}

// ---------- Vistas de UIKit ----------
// El vuelo se dibuja siempre a 360×640 puntos y acá solo se achica para verlo.
private struct DronePreview: UIViewRepresentable {
    let drone: DroneMap
    final class Host: UIView {
        var inner: UIView?
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let v = inner, bounds.width > 1 else { return }
            let k = min(bounds.width / DroneMap.size.width, bounds.height / DroneMap.size.height)
            v.transform = CGAffineTransform(scaleX: k, y: k)
            v.center = CGPoint(x: bounds.midX, y: bounds.midY)
        }
    }
    func makeUIView(context: Context) -> Host {
        let h = Host()
        h.isUserInteractionEnabled = false
        h.addSubview(drone.box); h.inner = drone.box
        return h
    }
    func updateUIView(_ h: Host, context: Context) {
        if h.inner !== drone.box { h.inner?.removeFromSuperview(); h.addSubview(drone.box); h.inner = drone.box; h.setNeedsLayout() }
    }
    func sizeThatFits(_ p: ProposedViewSize, uiView: Host, context: Context) -> CGSize? { p.replacingUnspecifiedDimensions(by: DroneMap.size) }
}

private struct FlatPreview: UIViewRepresentable {
    let art: FlatArt
    let seconds: Double
    let paused: Bool
    final class Screen: UIView {
        var art: FlatArt?, seconds = 15.0, started = CACurrentMediaTime()
        private var link: CADisplayLink?
        func run(_ on: Bool) {
            if on, link == nil {
                let l = CADisplayLink(target: self, selector: #selector(tick))
                l.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
                l.add(to: .main, forMode: .common)
                link = l
            } else if !on { link?.invalidate(); link = nil }
        }
        @objc private func tick() { setNeedsDisplay() }
        // Al salir de la ventana se apaga el reloj.
        override func didMoveToWindow() { super.didMoveToWindow(); if window == nil { run(false) } }
        override func draw(_ rect: CGRect) {
            guard let c = UIGraphicsGetCurrentContext(), let art else { return }
            let k = bounds.width / Lienzo.W, t = (CACurrentMediaTime() - started).truncatingRemainder(dividingBy: seconds + 0.6)
            c.scaleBy(x: k, y: k)
            art.draw(c, min(t, seconds), seconds: seconds)
        }
    }
    func makeUIView(context: Context) -> Screen {
        let s = Screen()
        s.isOpaque = true; s.isUserInteractionEnabled = false; s.contentScaleFactor = 2
        return s
    }
    func updateUIView(_ s: Screen, context: Context) {
        if s.seconds != seconds { s.seconds = seconds; s.started = CACurrentMediaTime() }
        s.art = art
        s.run(!paused)
    }
}

// El video hecho, sin sonido y en repetición. Un toque lo pausa.
private struct LoopPlayer: UIViewRepresentable {
    let url: URL
    final class Screen: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        private let player = AVQueuePlayer()
        private var loop: AVPlayerLooper?
        private(set) var url: URL?
        func show(_ u: URL) {
            guard u != url else { return }
            url = u
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: u))
            if let l = layer as? AVPlayerLayer { l.player = player; l.videoGravity = .resizeAspect }
            player.play()
        }
        @objc func toggle() { if player.rate == 0 { halted = false; player.play() } else { halted = true; player.pause() } }
        // Al volver a la app el video queda en pausa: sigue si estaba andando.
        @objc private func back() { if window != nil, !halted { player.play() } }
        private var halted = false
        override func didMoveToWindow() {
            super.didMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if window != nil { NotificationCenter.default.addObserver(self, selector: #selector(back), name: UIApplication.willEnterForegroundNotification, object: nil) }
        }
        func stop() { NotificationCenter.default.removeObserver(self); player.pause(); loop?.disableLooping(); player.removeAllItems() }
    }
    func makeUIView(context: Context) -> Screen {
        let s = Screen()
        s.addGestureRecognizer(UITapGestureRecognizer(target: s, action: #selector(Screen.toggle)))
        s.show(url)
        return s
    }
    func updateUIView(_ s: Screen, context: Context) { s.show(url) }
    static func dismantleUIView(_ s: Screen, coordinator: ()) { s.stop() }
}

// ---------- Fotos de prueba (iPhone simulado) ----------
// rutas-compartir, rutas-compartir-imagen, rutas-compartir-dron,
// rutas-compartir-plano; con -video al final también hace el video.
@MainActor
enum CompartirDemo {
    static func run(_ m: CompartirModel) async {
        guard Demo.on else { return }
        let p = Demo.screen.split(separator: "-").map(String.init)
        guard p.count > 2, p[1] == "compartir" else { return }
        switch p[2] {
        case "imagen": m.kind = .image
        case "dron": m.video = .drone; m.kind = .video
        case "plano": m.video = .flat; m.kind = .video
        default: return
        }
        guard p.last == "video" else { return }
        m.seconds = 10
        for _ in 0..<300 where !(m.video == .drone ? m.droneReady : m.flat != nil) { try? await Task.sleep(nanoseconds: 100_000_000) }
        m.createVideo()
        while m.progress != nil { try? await Task.sleep(nanoseconds: 300_000_000) }
        if let u = m.videoURL { await sheet(u, "\(p[2])") } else { fputs("Sin video: \(m.message ?? "")\n", stderr) }
    }
    // Doce cuadros del video en una sola imagen, para revisarlo de un vistazo.
    private static func sheet(_ u: URL, _ name: String) async {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: u))
        g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
        let W = 405.0, H = 720.0
        guard let c = Lienzo.make(W * 4, H * 3, opaque: true) else { return }
        for i in 0..<12 {
            guard let f = try? await g.image(at: CMTime(seconds: Double(i) * 0.9, preferredTimescale: 600)).image else { continue }
            Lienzo.image(c, f, CGRect(x: Double(i % 4) * W, y: Double(i / 4) * H, width: W, height: H))
        }
        guard let img = c.makeImage(), let d = UIImage(cgImage: img).jpegData(compressionQuality: 0.8) else { return }
        try? d.write(to: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("video-\(name).jpg"))
    }
}
