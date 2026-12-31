// Prepara cada opción de Compartir: los archivos se hacen antes de tocar el
// botón, así el menú del iPhone abre de una vez.
import GymTrackCore
import Photos
import SwiftUI
import UIKit

enum ShareKind: String, CaseIterable { case sticker = "Sticker", video = "Video", image = "Imagen" }
enum VideoKind: String { case drone, flat }

struct SharedFile: Identifiable { let id = UUID(); let url: URL }

@MainActor
final class CompartirModel: ObservableObject {
    static let lengths = [10, 15, 30, 60]
    let route: Route

    @Published var kind = ShareKind.sticker { didSet { if kind != oldValue { say(nil); open() } } }
    @Published var video = VideoKind.drone { didSet { if video != oldValue { Local.d.set(video.rawValue, forKey: Self.videoKey); dropVideo(); open() } } }
    @Published var seconds = 15 { didSet { if seconds != oldValue { Local.d.set(seconds, forKey: Self.secondsKey); dropVideo(); drone?.set(seconds: Double(seconds)); open() } } }
    // Los datos que muestra el video. Hasta que él toque la lista, los de siempre.
    @Published private var picked: Set<VideoDatum>?
    @Published private(set) var offered: [VideoDatum] = []   // los que esta ruta tiene
    @Published private(set) var sticker: UIImage?
    @Published private(set) var image: UIImage?
    @Published private(set) var flat: FlatArt?
    @Published private(set) var drone: DroneMap?
    @Published private(set) var droneReady = false
    @Published private(set) var videoURL: URL?
    @Published private(set) var progress: Double?            // haciendo el video
    @Published private(set) var left: Int?                   // segundos que faltan
    @Published private(set) var message: String?
    @Published private(set) var failed = false               // la ruta no tiene línea

    private static let secondsKey = "gymtrack_rutas_video_seg", videoKey = "gymtrack_rutas_video_tipo", dataKey = "gymtrack_rutas_video_datos"
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("compartir-\(UUID().uuidString)", isDirectory: true)
    private var art: ShareArt?
    private var photos: [String: UIImage] = [:]
    private var photosJob: Task<Void, Never>?, imageJob: Task<Void, Never>?, flatJob: Task<Void, Never>?, droneJob: Task<Void, Never>?
    private var videoJob: Task<Void, Never>?
    private var leftApp = false
    private let color = Themed.videoAccent()
    private var mark: (p: Double, at: Date)?                 // desde dónde se calcula lo que falta
    private var noSatellite: Set<ShareKind> = []

    init(_ route: Route) {
        self.route = route
        if let s = Local.d.object(forKey: Self.secondsKey) as? Int, Self.lengths.contains(s) { seconds = s }
        if let v = (Local.d.string(forKey: Self.videoKey)).flatMap(VideoKind.init(rawValue:)) { video = v }
        picked = Local.d.string(forKey: Self.dataKey).map(VideoDatum.parse)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    func start() async {
        guard art == nil, !failed else { return }
        let r = route, pace = RutaFuentes.usesPace(route.sport)
        let made = await Task.detached(priority: .userInitiated) { () -> (ShareArt, CGImage?)? in
            guard let s = ShareScene(r, info: RouteInfo(r), usesPace: pace) else { return nil }
            let a = ShareArt(s)
            return (a, a.sticker())
        }.value
        guard let made else { failed = true; return }
        art = made.0
        offered = made.0.scene.available(places: !ShareMoment.plan(route, total: made.0.scene.total, intro: 0, end: 60).isEmpty)
        if let g = made.1 {
            sticker = UIImage(cgImage: g)
            write(sticker?.pngData(), "png")
        }
        if sticker == nil { say("No se pudo hacer el sticker. Volvé a entrar.") }
        photosJob = Task { await loadPhotos() }
        open()
        if kind == .sticker { try? await Task.sleep(nanoseconds: 400_000_000); makeImage() }   // ya lista al pasar
    }
    func close() {
        [imageJob, flatJob, droneJob, videoJob, photosJob].forEach { $0?.cancel() }
        drone?.stop()
        KeepAwake.set("video", false)
        // El menú de compartir puede seguir copiando el archivo un momento.
        let f = folder
        DispatchQueue.global().asyncAfter(deadline: .now() + 60) { try? FileManager.default.removeItem(at: f) }
    }
    func say(_ t: String?) { message = t }

    private func path(_ ext: String) -> URL { folder.appendingPathComponent(RouteFiles.fileName(route, ext)) }
    private func write(_ d: Data?, _ ext: String) { try? d?.write(to: path(ext), options: .atomic) }

    private func open() {
        guard art != nil else { return }
        switch kind {
        case .sticker: drone?.stop()
        case .image: drone?.stop(); makeImage()
        case .video: if video == .drone { makeDrone() } else { drone?.stop(); makeFlat() }
        }
    }
    private func loadPhotos() async {
        var ids = route.waypoints.filter { $0.photo || $0.sample != nil }.map(\.id)
        ids += route.photos.filter { $0.lat != nil }.map(\.id)
        for id in ids.prefix(40) {
            if Task.isCancelled { return }
            guard let i = await RutaFuentes.image(route, id) else { continue }
            photos[id] = i.preparingThumbnail(of: Self.fit(i.size, 800)) ?? i
        }
    }
    private static func fit(_ s: CGSize, _ side: CGFloat) -> CGSize {
        let k = min(1, side / max(s.width, s.height, 1))
        return CGSize(width: max(1, s.width * k), height: max(1, s.height * k))
    }

    // ---------- Imagen ----------
    private func makeImage() {
        guard image == nil, imageJob == nil, let art else { return }
        imageJob = Task {
            let v = art.scene.view(in: FlatFlight.rect(mapTop: art.mapTop), minMpp: 1.2)
            var bg: SatImage?
            if Store.shared.online { bg = await SatImage.apple(v) }
            if bg == nil, !Task.isCancelled { bg = await SatImage.eox(v, scale: 1) }
            guard !Task.isCancelled else { return }
            let back = bg
            let g = await Task.detached(priority: .userInitiated) { art.card(back) }.value
            imageJob = nil
            guard !Task.isCancelled else { return }
            guard let g else { say("No se pudo hacer la imagen. Volvé a entrar."); return }
            let u = UIImage(cgImage: g)
            write(u.jpegData(compressionQuality: 0.92), "jpg")
            if back == nil { noSatellite.insert(.image) }
            image = u
        }
    }

    // ---------- Datos del video ----------
    private func look(_ k: VideoKind) -> VideoLook { VideoLook(color: color, data: picked ?? VideoDatum.initial(drone: k == .drone)) }
    func shows(_ k: VideoDatum) -> Bool { look(video).data.contains(k) }
    var shownCount: Int { offered.filter(shows).count }
    func title(_ k: VideoDatum) -> String { art?.scene.title(k) ?? "" }
    func toggle(_ k: VideoDatum) {
        guard progress == nil else { return }
        var s = look(video).data
        if s.remove(k) == nil { s.insert(k) }
        picked = s
        Local.d.set(VideoDatum.text(s), forKey: Self.dataKey)
        dropVideo()
        drone?.set(data: s)
        restyle()
        open()
    }
    private func restyle() { if let f = flat, f.look != look(.flat) { flat = f.with(look(.flat)) } }

    // ---------- Video ----------
    private func makeFlat() {
        guard flat == nil, flatJob == nil, let art else { return }
        flatJob = Task {
            await photosJob?.value
            let bg = await SatImage.eox(FlatFlight(art.scene, mapTop: art.mapTop).base)
            guard !Task.isCancelled else { return }
            if bg == nil { noSatellite.insert(.video) }
            let pics = photos, r = route, lengths = Self.lengths, credit = RutasPrefs.shared.videoCredit, style = look(.flat)
            flat = await Task.detached(priority: .userInitiated) {
                FlatArt(art, r, bg: bg, photos: pics, lengths: lengths, credit: credit, look: style)
            }.value
            flatJob = nil
            restyle()                                       // si marcó algo mientras cargaba
        }
    }
    private func makeDrone() {
        if let drone { drone.play(); return }
        guard droneJob == nil, let art else { return }
        droneJob = Task {
            await photosJob?.value
            guard !Task.isCancelled else { return }
            let d = DroneMap(route, art, images: photos, seconds: Double(seconds), look: look(.drone))
            d.onReady = { [weak self] in self?.droneReady = true }
            drone = d
            droneJob = nil
            if kind == .video && video == .drone { d.play() }
        }
    }
    private func dropVideo() {
        videoURL = nil
        say(nil)
        try? FileManager.default.removeItem(at: path("mp4"))
    }

    func createVideo() {
        guard progress == nil else { return }
        dropVideo()
        progress = 0; left = nil; leftApp = false; mark = nil
        KeepAwake.set("video", true)
        let began = Date(), url = path("mp4")
        let advance: @MainActor (Double) -> Void = { [weak self] p in
            guard let self, self.progress != nil else { return }
            self.progress = p
            // El vuelo primero recorre la ruta (hasta 0,2) y después graba, a otro ritmo:
            // lo que falta se calcula solo con lo grabado.
            if self.mark == nil, p >= (self.video == .drone ? 0.2 : 0) { self.mark = (p, Date()) }
            guard let m = self.mark else { return }
            let spent = Date().timeIntervalSince(m.at)
            if p - m.p > 0.04 && spent > 4 { self.left = Int((spent / (p - m.p) * (1 - p)).rounded()) }
        }
        videoJob = Task {
            do {
                if video == .drone {
                    guard let drone else { throw ShareError("Esperá a que cargue la vista previa.") }
                    try await drone.record(to: url, progress: advance)
                } else {
                    guard let flat else { throw ShareError("Esperá a que cargue la vista previa.") }
                    let s = Double(seconds)
                    let job = Task.detached(priority: .userInitiated) {
                        try await VideoFile.flat(flat, seconds: s, to: url) { p in Task { @MainActor in advance(p) } }
                    }
                    try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
                }
                try Task.checkCancellation()
                drone?.stop()
                videoURL = url
                Haptics.success()
                if Demo.on { fputs("Video de \(seconds) s (\(video.rawValue)) hecho en \(Int(Date().timeIntervalSince(began))) s\n", stderr) }
            } catch is CancellationError {
                say(leftApp ? "Se cortó al salir de GymTrack. Tocá Crear video otra vez." : nil)
            } catch {
                if Demo.on { fputs("Video: \(error)\n", stderr) }
                say((error as? ShareError)?.message ?? (leftApp ? "Se cortó al salir de GymTrack. Tocá Crear video otra vez." : "No se pudo crear el video. Probá otra vez o con uno más corto."))
            }
            progress = nil; left = nil; videoJob = nil
            KeepAwake.set("video", false)
        }
    }
    func cancelVideo() { videoJob?.cancel() }
    // Fuera de la app el iPhone no deja dibujar el mapa ni el video.
    func wentAway() {
        guard progress != nil else { return }
        leftApp = true
        videoJob?.cancel()
    }
    func watchAgain() { dropVideo(); open() }

    // ---------- Compartir y guardar ----------
    var file: URL? {
        switch kind {
        case .sticker: return sticker == nil ? nil : path("png")
        case .image: return image == nil ? nil : path("jpg")
        case .video: return videoURL
        }
    }
    func gpxFile() -> URL? {
        let u = path("gpx")
        do { try Data(RouteFiles.gpx(route).utf8).write(to: u, options: .atomic); return u } catch { say("No se pudo hacer el GPX."); return nil }
    }
    func copySticker() {
        guard let d = try? Data(contentsOf: path("png")) else { say("No se pudo copiar. Usá Compartir."); return }
        UIPasteboard.general.setData(d, forPasteboardType: "public.png")
        Haptics.success()
        say("Copiado. Pegalo en tu historia, sobre la foto.")
    }
    func save() async {
        guard let u = file else { return }
        let ok = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard ok == .authorized || ok == .limited else { say("Falta el permiso de Fotos: Ajustes del iPhone > GymTrack > Fotos."); return }
        let type: PHAssetResourceType = kind == .video ? .video : .photo
        do {
            try await Self.addToPhotos(u, type)
            Haptics.success()
            say("Guardado en Fotos.")
        } catch { say("No se pudo guardar en Fotos.") }
    }

    private nonisolated static func addToPhotos(_ u: URL, _ type: PHAssetResourceType) async throws {
        try await PHPhotoLibrary.shared().performChanges { PHAssetCreationRequest.forAsset().addResource(with: type, fileURL: u, options: nil) }
    }

    // Lo que se lee debajo de la vista previa.
    var note: String {
        if let message { return message }
        switch kind {
        case .sticker: return "Sin fondo, para poner sobre tu foto."
        case .image: return image == nil ? "Cargando el satélite…" : noSatellite.contains(.image) ? "El satélite no cargó, por eso sale sin él." : "Para una historia de Instagram."
        case .video:
            if progress != nil { return video == .drone ? "Dejá GymTrack abierto mientras vuela." : "Dejá GymTrack abierto." }
            if videoURL != nil { return "Listo." }
            if video == .drone { return !Store.shared.online && !droneReady ? "El vuelo 3D necesita internet. Sin señal, usá el mapa plano." : droneReady ? "Un dron sigue la ruta sobre el satélite." : "Cargando el satélite…" }
            return noSatellite.contains(.video) ? "El satélite no cargó, por eso sale sin él." : flat == nil ? "Cargando el satélite…" : "La ruta vista desde arriba."
        }
    }
    var canCreate: Bool { video == .drone ? drone != nil && (droneReady || Store.shared.online) : flat != nil }
}
