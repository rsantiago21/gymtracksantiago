// El vuelo de dron sobre el satélite 3D de Apple. La vista previa y el video
// salen del mismo mapa: lo que se ve es lo que queda grabado. La línea la pega
// el propio mapa al terreno, y los cerros la tapan cuando toca.
import GymTrackCore
import MapKit
import UIKit

private final class DroneMark: NSObject, MKAnnotation {
    enum Kind { case start, end, head, point(WaypointType) }
    @objc dynamic var coordinate: CLLocationCoordinate2D
    let kind: Kind
    init(_ c: CLLocationCoordinate2D, _ kind: Kind) { coordinate = c; self.kind = kind }
}

// Lo que cambia en cada cuadro de la vista previa: números, perfil y fotos.
private final class DroneNumbers: UIView {
    var paint: ((CGContext) -> Void)?
    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        let k = bounds.width / Lienzo.W
        c.scaleBy(x: k, y: k)
        paint?(c)
    }
}

@MainActor
final class DroneMap: NSObject, MKMapViewDelegate {
    // En un iPhone de pantalla 3x son justo 1080×1920.
    static let size = CGSize(width: 360, height: 640)

    let box = UIView(frame: CGRect(origin: .zero, size: size))
    private(set) var ready = false               // ya se vio el terreno completo una vez
    private(set) var recording = false
    var onReady: (() -> Void)?

    private let map = MKMapView(frame: CGRect(origin: .zero, size: size))
    private let art: ShareArt, scene: ShareScene
    private var flight: DroneFlight
    private var cards: [ShareCard] = []
    private let images: [String: UIImage]
    private let route: Route
    private let over: CGImage?, prof: CGImage?
    private let overView = UIImageView(), numbers = DroneNumbers()
    private let head: DroneMark
    private var pending = false, failed = false
    private var link: CADisplayLink?, started = 0.0, shown = -1.0

    // La línea por tramos: la parte ya recorrida va con los colores por pendiente.
    private struct Part { let line: MKPolyline; let from: Double, to: Double; let d: [Double], at: [Double]; var renderer: MKGradientPolylineRenderer? }
    private var parts: [Part] = []
    private var under: [ObjectIdentifier: Bool] = [:]        // true: borde oscuro, false: línea clara

    init(_ route: Route, _ art: ShareArt, images: [String: UIImage], seconds: Double) {
        self.route = route; self.art = art; scene = art.scene; self.images = images
        flight = DroneFlight(art.scene, seconds: seconds)
        over = art.frameOverlay(credit: nil, light: true)
        prof = art.profileImage()
        let s = flight.shots[0]
        head = DroneMark(CLLocationCoordinate2D(latitude: s.headLat, longitude: s.headLon), .head)
        super.init()
        makeCards()
        setUpMap()
        overView.frame = box.bounds
        overView.image = over.map { UIImage(cgImage: $0) }
        numbers.frame = box.bounds
        numbers.isOpaque = false; numbers.backgroundColor = .clear
        box.addSubview(map); box.addSubview(overView); box.addSubview(numbers)
        box.isUserInteractionEnabled = false
        box.clipsToBounds = true
        box.backgroundColor = UIColor(hexRGB: "#0e1116")
        show(0)
    }

    func set(seconds: Double) {
        guard seconds != flight.seconds, !recording else { return }
        flight = DroneFlight(scene, seconds: seconds)
        makeCards()
        restart()
    }
    private func makeCards() {
        let f = flight
        cards = ShareMoment.plan(route, total: scene.total, intro: DroneFlight.intro, end: f.seconds - DroneFlight.outro, time: { f.time(of: $0) })
            .compactMap { ShareArt.cardImage($0, photo: images[$0.id]) }
    }

    // ---------- Mapa ----------
    private func setUpMap() {
        map.delegate = self
        map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        map.showsCompass = false; map.showsScale = false; map.showsUserLocation = false
        map.isUserInteractionEnabled = false
        map.overrideUserInterfaceStyle = .dark

        var seg: [ShareScene.Pt] = []
        func close() {
            if seg.count > 1 { add(seg) }
            seg = []
        }
        for p in scene.path { if p.gap { close() }; seg.append(p) }
        close()

        func at(_ p: ShareScene.Pt) -> CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon) }
        map.addAnnotation(DroneMark(at(scene.path[0]), .start))
        map.addAnnotation(DroneMark(at(scene.path[scene.path.count - 1]), .end))
        for w in route.waypoints { map.addAnnotation(DroneMark(CLLocationCoordinate2D(latitude: w.lat, longitude: w.lon), .point(w.type))) }
        map.addAnnotation(head)
    }
    private func add(_ seg: [ShareScene.Pt]) {
        let c = seg.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        let edge = MKPolyline(coordinates: c, count: c.count), pale = MKPolyline(coordinates: c, count: c.count), line = MKPolyline(coordinates: c, count: c.count)
        under[ObjectIdentifier(edge)] = true
        under[ObjectIdentifier(pale)] = false
        let at = line.locations(at: IndexSet(integersIn: 0..<c.count)).map(Double.init)
        parts.append(Part(line: line, from: seg[0].d, to: seg[seg.count - 1].d, d: seg.map(\.d), at: at, renderer: gradient(line, seg, at)))
        map.addOverlay(edge, level: .aboveRoads)
        map.addOverlay(pale, level: .aboveRoads)
        map.addOverlay(line, level: .aboveRoads)
    }
    private func gradient(_ line: MKPolyline, _ seg: [ShareScene.Pt], _ at: [Double]) -> MKGradientPolylineRenderer {
        let r = MKGradientPolylineRenderer(polyline: line)
        var colors: [UIColor] = [], stops: [CGFloat] = []
        func put(_ color: Int, _ a: Double) { colors.append(UIColor(hexRGB: ShareScene.hex(color))); stops.append(CGFloat(a)) }
        put(seg[1].color, 0)
        for i in 1..<seg.count {
            let last = i == seg.count - 1
            if last { put(seg[i].color, 1) } else if seg[i + 1].color != seg[i].color {
                put(seg[i].color, at[i]); put(seg[i + 1].color, min(1, at[i] + 0.0001))
            }
        }
        r.setColors(colors, locations: stops)
        r.lineWidth = 5.5; r.lineJoin = .round; r.lineCap = .round
        r.strokeEnd = 0
        r.alpha = 0
        return r
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let p = parts.first(where: { $0.line === overlay }), let r = p.renderer { return r }
        guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
        let r = MKPolylineRenderer(polyline: line), edge = under[ObjectIdentifier(line)] ?? true
        r.lineJoin = .round; r.lineCap = .round
        r.lineWidth = edge ? 8.5 : 3
        r.strokeColor = edge ? UIColor(hexRGB: "#0b0d10", alpha: 0.55) : UIColor(white: 1, alpha: 0.75)
        return r
    }
    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        guard let m = annotation as? DroneMark else { return nil }
        let v = MKAnnotationView(annotation: m, reuseIdentifier: nil)
        v.displayPriority = .required
        v.collisionMode = .none
        v.image = Self.icon(m.kind)
        if case .head = m.kind { v.zPriority = .max } else { v.zPriority = .min }
        return v
    }
    private static func icon(_ k: DroneMark.Kind) -> UIImage {
        func disc(_ side: CGFloat, _ draw: @escaping (CGContext, CGRect) -> Void) -> UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { draw($0.cgContext, CGRect(x: 0, y: 0, width: side, height: side)) }
        }
        func plain(_ hex: String) -> UIImage { disc(14) { c, r in Lienzo.dot(c, CGPoint(x: r.midX, y: r.midY), 5, Lienzo.color(hex), width: 1.8) } }
        switch k {
        case .start: return plain("#4ade80")
        case .end: return plain("#ff6464")
        case .head:
            return disc(26) { c, r in
                let m = CGPoint(x: r.midX, y: r.midY)
                c.setFillColor(Lienzo.white(0.3)); c.fillEllipse(in: r)
                Lienzo.dot(c, m, 7, Lienzo.color("#0ee8e1"), width: 2.6)
            }
        case .point(let t):
            return disc(22) { c, r in
                Lienzo.dot(c, CGPoint(x: r.midX, y: r.midY), 9.5, Lienzo.color(t.hex), width: 1.6)
                let s = UIImage(systemName: t.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .bold))?.withTintColor(UIColor(hexRGB: "#0b0d10"), renderingMode: .alwaysOriginal)
                if let s { s.draw(at: CGPoint(x: r.midX - s.size.width / 2, y: r.midY - s.size.height / 2)) }
            }
        }
    }

    func mapViewWillStartRenderingMap(_ mapView: MKMapView) { pending = true }
    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        pending = false
        if fullyRendered && !ready { ready = true; started = CACurrentMediaTime(); onReady?() }
    }
    func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: Error) { failed = true }

    // ---------- Un momento del vuelo ----------
    private func show(_ t: Double) {
        let s = flight.shot(t)
        shown = t
        map.camera = MKMapCamera(lookingAtCenter: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon), fromDistance: s.distance, pitch: s.pitch, heading: s.heading)
        head.coordinate = CLLocationCoordinate2D(latitude: s.headLat, longitude: s.headLon)
        let d = s.progress * scene.total
        for p in parts {
            guard let r = p.renderer else { continue }
            let end: Double
            if d >= p.to { end = 1 } else if d <= p.from { end = 0 } else {
                var lo = 0, hi = p.d.count - 1
                while hi - lo > 1 { let m = (lo + hi) / 2; if p.d[m] <= d { lo = m } else { hi = m } }
                let f = p.d[hi] > p.d[lo] ? (d - p.d[lo]) / (p.d[hi] - p.d[lo]) : 0
                end = p.at[lo] + (p.at[hi] - p.at[lo]) * f
            }
            if abs(Double(r.strokeEnd) - end) > 1e-6 {
                r.strokeEnd = CGFloat(end)
                r.alpha = end > 0 ? 1 : 0
                r.setNeedsDisplay()
            }
        }
        guard !recording else { return }
        numbers.paint = { [weak self] c in self?.paint(c, t, s.progress) }
        numbers.setNeedsDisplay()
    }
    private func paint(_ c: CGContext, _ t: Double, _ p: Double) {
        ShareArt.draw(c, cards, at: t)
        art.progress(c, p, profile: prof, cells: art.liveCells(p))
    }

    // ---------- Vista previa ----------
    func play() {
        guard link == nil, !recording else { return }
        started = CACurrentMediaTime()
        let l = CADisplayLink(target: Ticker(self), selector: #selector(Ticker.tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)
        l.add(to: .main, forMode: .common)
        link = l
    }
    func stop() { link?.invalidate(); link = nil }
    func restart() { started = CACurrentMediaTime(); show(0) }
    fileprivate func tick() {
        guard ready, !recording else { return }
        let t = (CACurrentMediaTime() - started).truncatingRemainder(dividingBy: flight.seconds + 0.6)
        show(min(t, flight.seconds))
    }
    // El reloj guarda su destino: así la ventana se puede cerrar sin que quede prendido.
    @MainActor private final class Ticker: NSObject {
        weak var owner: DroneMap?
        init(_ o: DroneMap) { owner = o }
        @objc func tick(_ l: CADisplayLink) { if let owner { owner.tick() } else { l.invalidate() } }
    }

    // ---------- Grabar ----------
    // Primero recorre la ruta a saltos para que el teléfono baje el terreno, y
    // después graba cuadro por cuadro, esperando a que cada uno esté completo.
    func record(to url: URL, progress: @MainActor (Double) -> Void) async throws {
        guard box.window != nil else { throw ShareError("Abrí la vista previa y probá otra vez.") }
        let wasPlaying = link != nil
        stop()
        recording = true; failed = false
        numbers.isHidden = true
        defer { recording = false; numbers.isHidden = false; if wasPlaying { play() } }
        let seconds = flight.seconds, total = Int((seconds * Double(VideoFile.fps)).rounded())

        show(0)
        if !ready { try await settle(12) }
        if !ready { throw ShareError(failed ? "El satélite no cargó. Revisá la señal o hacé el video del mapa plano." : "El satélite está tardando mucho. Probá con mejor señal o hacé el video del mapa plano.") }
        let stops = max(10, min(40, Int(seconds * 1.2)))
        for k in 0...stops {
            show(seconds * Double(k) / Double(stops))
            try await wait(0.05)
            try await settle(k == 0 ? 5 : 2.5)
            progress(0.2 * Double(k) / Double(stops))
        }

        let file = try VideoFile(url, seconds: seconds)
        let over = self.over, prof = self.prof, art = self.art, cards = self.cards
        var writing: Task<Void, Error>?
        do {
            show(0)
            try await wait(0.2); try await settle(3)
            var step = 1, i = 0, last: CGImage?
            let t0 = CACurrentMediaTime()
            while i < total {
                if i % step == 0 || last == nil {
                    show(Double(i) / Double(VideoFile.fps))
                    CATransaction.flush()
                    try await wait(0.034)                       // que la pantalla ya tenga este cuadro
                    try await settle(0.5)
                    last = try grab(check: i == 0)
                }
                let img = last, n = i, t = Double(i) / Double(VideoFile.fps), p = flight.shot(t).progress
                try await writing?.value                         // de a uno: en orden y sin llenar la memoria
                writing = Task.detached(priority: .userInitiated) {
                    try await file.add(n) { c in
                        let all = CGRect(x: 0, y: 0, width: Lienzo.W, height: Lienzo.H)
                        if let img { Lienzo.image(c, img, all) }
                        if let over { Lienzo.image(c, over, all) }
                        ShareArt.draw(c, cards, at: t)
                        art.progress(c, p, profile: prof, cells: art.liveCells(p))
                    }
                }
                i += 1
                // Teléfonos lentos o videos largos: menos posiciones de cámara por segundo.
                if i == 20 { step = max(1, min(3, Int(((CACurrentMediaTime() - t0) / 20 * Double(total) / 200).rounded(.up)))) }
                if i % 5 == 0 { progress(0.2 + 0.8 * Double(i) / Double(total)) }
            }
            try await writing?.value
            try await file.finish()
        } catch {
            writing?.cancel()
            _ = try? await writing?.value
            file.cancel()
            throw error
        }
    }
    // PRUEBA-INICIO
    func probe() async throws -> CGImage? {
        stop(); recording = true
        defer { recording = false }
        let w = 270.0, h = 480.0
        guard let c = Lienzo.make(w * 7, h * 4, opaque: true) else { return nil }
        let s = flight.shot(4.2)
        let here = CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon), sf = CLLocationCoordinate2D(latitude: 37.7955, longitude: -122.3937)
        let alps = CLLocationCoordinate2D(latitude: 45.9763, longitude: 7.6586)
        let configs: [(String, MKMapConfiguration)] = [
            ("img-real", MKImageryMapConfiguration(elevationStyle: .realistic)), ("img-flat", MKImageryMapConfiguration(elevationStyle: .flat)),
            ("hyb-real", MKHybridMapConfiguration(elevationStyle: .realistic)), ("std-real", MKStandardMapConfiguration(elevationStyle: .realistic)),
            ("flyover", MKImageryMapConfiguration(elevationStyle: .realistic)), ("alpes", MKImageryMapConfiguration(elevationStyle: .realistic)), ("sf", MKImageryMapConfiguration(elevationStyle: .realistic)),
        ]
        for (k, (name, conf)) in configs.enumerated() {
            if name == "flyover" { map.mapType = .satelliteFlyover } else { map.preferredConfiguration = conf }
            let at = name == "sf" ? sf : name == "alpes" ? alps : here
            for (row, d) in [4246.0, 1200, 400].enumerated() {
                let cam = MKMapCamera(lookingAtCenter: at, fromDistance: d, pitch: 62, heading: 30)
                map.camera = cam
                try await wait(0.1); try await settle(5); try await wait(1.2)
                map.camera = cam
                try await wait(0.5); try await settle(3)
                fputs("prueba \(name) d=\(Int(d)) da d=\(Int(map.camera.centerCoordinateDistance)) p=\(Int(map.camera.pitch)) alt=\(Int(map.camera.altitude))\n", stderr)
                Lienzo.image(c, try grab(check: false), CGRect(x: Double(k) * w, y: Double(row) * h, width: w, height: h))
            }
            let o = MKMapSnapshotter.Options()
            o.preferredConfiguration = conf
            if name == "flyover" { o.mapType = .satelliteFlyover }
            o.camera = MKMapCamera(lookingAtCenter: at, fromDistance: 4246, pitch: 62, heading: 30)
            o.size = Self.size
            if let snap = try? await MKMapSnapshotter(options: o).start(), let g = snap.image.cgImage {
                let a = snap.point(for: at)
                fputs("foto \(name) centro \(Int(a.x)),\(Int(a.y))\n", stderr)
                Lienzo.image(c, g, CGRect(x: Double(k) * w, y: 3 * h, width: w, height: h))
            }
        }
        return c.makeImage()
    }
    // PRUEBA-FIN
    private func wait(_ s: Double) async throws { try await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    // Hasta que el mapa termine de cargar lo que se ve.
    private func settle(_ limit: Double) async throws {
        let end = CACurrentMediaTime() + limit
        while (pending || !ready) && CACurrentMediaTime() < end { try await wait(0.016) }
    }
    private func grab(check: Bool) throws -> CGImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 3; f.opaque = true; f.preferredRange = .standard
        var ok = false
        let img = UIGraphicsImageRenderer(size: Self.size, format: f).image { _ in ok = map.drawHierarchy(in: map.bounds, afterScreenUpdates: false) }
        guard ok, let g = img.cgImage else { throw ShareError("No se pudo grabar el vuelo. Probá otra vez o hacé el video del mapa plano.") }
        if check && Self.blank(g) { throw ShareError("No se pudo grabar el vuelo en este teléfono. Hacé el video del mapa plano.") }
        return g
    }
    // Todo de un color: el teléfono no entregó la imagen del mapa.
    private static func blank(_ g: CGImage) -> Bool {
        guard let c = Lienzo.make(16, 28, opaque: true) else { return false }
        c.draw(g, in: CGRect(x: 0, y: 0, width: 16, height: 28))
        guard let d = c.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        var lo = 255, hi = 0
        for y in 8..<22 { for x in 2..<14 { let v = Int(d[y * c.bytesPerRow + x * 4 + 1]); lo = min(lo, v); hi = max(hi, v) } }
        return hi - lo < 6
    }
}
