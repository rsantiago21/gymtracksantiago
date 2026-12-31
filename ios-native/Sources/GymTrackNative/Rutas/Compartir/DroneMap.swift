// El vuelo de dron sobre el satélite 3D de Apple. La vista previa y el video
// salen del mismo mapa: lo que se ve es lo que queda grabado. La línea la pega
// el propio mapa al terreno, y los cerros la tapan cuando toca.
//
// El mapa redibuja la línea a su ritmo, así que solo se le pide cada tanto. El
// último pedazo y el punto los dibuja la app juntos (DroneTrail): por eso la
// línea nunca queda atrás del punto, ni en la vista previa ni en el video.
import GymTrackCore
import MapKit
import UIKit

private final class DroneMark: NSObject, MKAnnotation {
    enum Kind { case start, end, head, trail, point(WaypointType) }
    @objc dynamic var coordinate: CLLocationCoordinate2D
    let kind: Kind
    init(_ c: CLLocationCoordinate2D, _ kind: Kind) { coordinate = c; self.kind = kind }
}

// El último pedazo de la línea y el punto, en medidas del lienzo de 1080.
struct DroneTrail: @unchecked Sendable {
    var runs: [[CGPoint]] = []
    var icons: [(at: CGPoint, image: CGImage)] = []       // los que la línea taparía
    var head: CGPoint?
    static let width = 5.5                                // puntos, igual que la línea del mapa
    static let scale = ShareScene.width / 360             // de los puntos del mapa a los del lienzo
    func draw(_ c: CGContext, _ color: String) {
        guard let head else { return }
        let k = Self.scale
        c.saveGState()
        c.setLineJoin(.round); c.setLineCap(.round)
        c.setStrokeColor(Lienzo.color(color)); c.setLineWidth(Self.width * k)
        for run in runs { c.beginPath(); c.addLines(between: run); c.strokePath() }
        c.restoreGState()
        for i in icons {
            let w = Double(i.image.width), h = Double(i.image.height), z = k * 22 / max(w, 1)
            Lienzo.image(c, i.image, CGRect(x: i.at.x - w * z / 2, y: i.at.y - h * z / 2, width: w * z, height: h * z))
        }
        c.setFillColor(Lienzo.white(0.3)); c.fillEllipse(in: CGRect(x: head.x - 13 * k, y: head.y - 13 * k, width: 26 * k, height: 26 * k))
        Lienzo.dot(c, head, 7 * k, Lienzo.color(color), width: 2.6 * k)
    }
}

// Lo que cambia en cada cuadro de la vista previa: la línea, números, perfil y fotos.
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
    private(set) var look: VideoLook
    private var over: CGImage?, prof: CGImage?
    private let overView = UIImageView(), numbers = DroneNumbers(), front = DroneNumbers()
    private let head: DroneMark, tail: [DroneMark]        // el punto, y lugares fijos en la línea justo detrás de él
    private var places: [DroneMark] = []
    private var trail = DroneTrail()
    private var pending = false, failed = false, seen = false
    private var link: CADisplayLink?, started = 0.0, born = 0.0
    private var lineD = -1.0, lineAt = 0.0, lineFrame = 0  // hasta dónde se le pidió la línea al mapa, y cuándo

    // La línea por tramos: el mapa pinta la parte ya recorrida.
    private struct Part { let line: MKPolyline; let from: Double, to: Double; let d: [Double], at: [Double]; var renderer: MKGradientPolylineRenderer? }
    private var parts: [Part] = []
    private var under: [ObjectIdentifier: Bool] = [:]        // true: borde oscuro, false: línea clara

    init(_ route: Route, _ art: ShareArt, images: [String: UIImage], seconds: Double, look: VideoLook) {
        self.route = route; self.art = art; scene = art.scene; self.images = images; self.look = look
        flight = DroneFlight(art.scene, seconds: seconds)
        over = art.frameOverlay(credit: nil, light: true, look: look)
        prof = art.profileImage(look)
        let s = flight.shots[0], at = CLLocationCoordinate2D(latitude: s.headLat, longitude: s.headLon)
        head = DroneMark(at, .head)
        tail = (0..<Self.anchors).map { _ in DroneMark(at, .trail) }
        super.init()
        makeCards()
        setUpMap()
        overView.frame = box.bounds
        overView.image = over.map { UIImage(cgImage: $0) }
        for v in [front, numbers] { v.frame = box.bounds; v.isOpaque = false; v.backgroundColor = .clear }
        front.paint = { [weak self] c in if let self { self.trail.draw(c, self.look.color) } }
        box.addSubview(map); box.addSubview(front); box.addSubview(overView); box.addSubview(numbers)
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
    // Otros datos marcados: el vuelo sigue por donde iba.
    func set(data: Set<VideoDatum>) {
        guard data != look.data, !recording else { return }
        let had = look.data.contains(.places)
        look.data = data
        over = art.frameOverlay(credit: nil, light: true, look: look)
        prof = art.profileImage(look)
        overView.image = over.map { UIImage(cgImage: $0) }
        if had != data.contains(.places) {
            makeCards()
            if had { map.removeAnnotations(places) } else { map.addAnnotations(places) }
        }
    }
    private func makeCards() {
        let f = flight
        guard look.data.contains(.places) else { cards = []; return }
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
        places = route.waypoints.map { DroneMark(CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon), .point($0.type)) }
        if look.data.contains(.places) { map.addAnnotations(places) }
        map.addAnnotations(tail)
        map.addAnnotation(head)
    }
    private func add(_ seg: [ShareScene.Pt]) {
        let c = seg.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        let edge = MKPolyline(coordinates: c, count: c.count), pale = MKPolyline(coordinates: c, count: c.count), line = MKPolyline(coordinates: c, count: c.count)
        under[ObjectIdentifier(edge)] = true
        under[ObjectIdentifier(pale)] = false
        let at = line.locations(at: IndexSet(integersIn: 0..<c.count)).map(Double.init)
        parts.append(Part(line: line, from: seg[0].d, to: seg[seg.count - 1].d, d: seg.map(\.d), at: at, renderer: colored(line)))
        map.addOverlay(edge, level: .aboveRoads)
        map.addOverlay(pale, level: .aboveRoads)
        map.addOverlay(line, level: .aboveRoads)
    }
    // Un solo color. Es el dibujo de línea que ya sabía cortarse por la mitad en el vuelo.
    private func colored(_ line: MKPolyline) -> MKGradientPolylineRenderer {
        let r = MKGradientPolylineRenderer(polyline: line), color = UIColor(hexRGB: look.color)
        r.setColors([color, color], locations: [0, 1])
        r.lineWidth = DroneTrail.width; r.lineJoin = .round; r.lineCap = .round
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
        v.zPriority = .min
        switch m.kind {
        case .trail: v.frame.size = CGSize(width: 1, height: 1)              // solo dice dónde queda ese lugar en la pantalla
        case .head:
            // De respaldo, por si no se sabe dónde quedó: normalmente el punto va en DroneTrail.
            v.zPriority = .max
            let i = UIImageView(image: Self.icon(.head, look.color))
            v.frame.size = i.bounds.size
            v.addSubview(i)
            i.isHidden = trail.head != nil
        default: v.image = Self.icon(m.kind, look.color)
        }
        return v
    }
    private static func icon(_ k: DroneMark.Kind, _ accent: String) -> UIImage {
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
                Lienzo.dot(c, m, 7, Lienzo.color(accent), width: 2.6)
            }
        case .trail: return UIImage()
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
        pending = false; seen = true
        if fullyRendered { isReady() }
    }
    func mapViewDidFinishLoadingMap(_ mapView: MKMapView) { seen = true }
    private func isReady() {
        guard !ready else { return }
        ready = true; started = CACurrentMediaTime(); onReady?()
    }
    // A veces el mapa ya se ve pero nunca avisa que terminó del todo.
    private func checkReady() { if !ready, seen, born > 0, CACurrentMediaTime() - born > 7 { isReady() } }
    func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: Error) { failed = true }

    // ---------- Un momento del vuelo ----------
    private func show(_ t: Double) {
        let s = flight.shot(t)
        map.camera = MKMapCamera(lookingAtCenter: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon), fromDistance: s.distance, pitch: s.pitch, heading: s.heading)
        head.coordinate = CLLocationCoordinate2D(latitude: s.headLat, longitude: s.headLon)
        let d = s.progress * scene.total, back = backwards(t)
        for (i, m) in tail.enumerated() {
            let q = scene.at(back + (d - back) * Double(i) / Double(tail.count)), p = MKMapPoint(x: q.x * MKMapSize.world.width, y: q.y * MKMapSize.world.height).coordinate
            m.coordinate = p
        }
        stretch(to: d)
        guard !recording else { return }
        follow(t)
        numbers.paint = { [weak self] c in self?.paint(c, t, s.progress) }
        numbers.setNeedsDisplay()
    }
    // La línea del mapa: pedirla en cada cuadro lo atrasa más. Con unas pocas
    // veces por segundo alcanza, porque lo que falta lo pone DroneTrail.
    private func stretch(to d: Double) {
        lineFrame += 1
        let now = CACurrentMediaTime(), edge = d <= 0 || d >= scene.total || d < lineD
        guard d != lineD, edge || (recording ? lineFrame >= 3 : now - lineAt > 0.12) else { return }
        lineD = d; lineAt = now; lineFrame = 0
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
    }
    private func paint(_ c: CGContext, _ t: Double, _ p: Double) {
        ShareArt.draw(c, cards, at: t)
        art.progress(c, p, profile: prof, cells: scene.cells(p, look.data))
    }

    // ---------- La línea hasta el punto ----------
    private static let anchors = 5, cover = 0.7           // lugares de referencia, y segundos de vuelo que se dibujan acá
    // Metros recorridos hace un momento: desde ahí se dibuja.
    private func backwards(_ t: Double) -> Double { flight.shot(max(0, t - Self.cover)).progress * scene.total }
    // Dónde puso el mapa una marca, ya con el terreno.
    private func spot(_ m: DroneMark) -> CGPoint? {
        guard let v = map.view(for: m), v.superview != nil else { return nil }
        let p = map.convert(CGPoint(x: v.bounds.midX, y: v.bounds.midY), from: v)
        // Recién puestas pueden no tener lugar todavía.
        guard p.x.isFinite, p.y.isFinite, p != .zero, box.bounds.insetBy(dx: -400, dy: -400).contains(p) else { return nil }
        return p
    }
    // Los lugares de referencia dicen cuánto corre el terreno a cada punto de la
    // línea: así cae justo encima de la que pinta el mapa.
    private func follow(_ t: Double) {
        let s = flight.shot(t), total = scene.total, d = s.progress * total, back = backwards(t), k = DroneTrail.scale
        func flat(_ lat: Double, _ lon: Double) -> CGPoint { map.convert(CLLocationCoordinate2D(latitude: lat, longitude: lon), toPointTo: map) }
        var made = DroneTrail()
        if let h = spot(head) {
            made.head = CGPoint(x: h.x * k, y: h.y * k)
            let f = flat(s.headLat, s.headLon)
            if d > back, f.x.isFinite, f.y.isFinite {
                var known: [(d: Double, x: Double, y: Double)] = []
                for (i, m) in tail.enumerated() {
                    guard let p = spot(m) else { continue }
                    let q = flat(m.coordinate.latitude, m.coordinate.longitude)
                    if q.x.isFinite, q.y.isFinite { known.append((back + (d - back) * Double(i) / Double(tail.count), p.x - q.x, p.y - q.y)) }
                }
                known.append((d, h.x - f.x, h.y - f.y))
                func place(_ lat: Double, _ lon: Double, _ x: Double) -> CGPoint? {
                    let q = flat(lat, lon)
                    guard q.x.isFinite, q.y.isFinite, let o = ShareScene.blend(known, at: x) else { return nil }
                    return CGPoint(x: (q.x + o.x) * k, y: (q.y + o.y) * k)
                }
                made.runs = scene.trail(back, d).map { $0.compactMap { place($0.lat, $0.lon, $0.d) } }.filter { $0.count > 1 }
                // Donde hubo una pausa el punto pasa volando y la línea lo espera.
                if let l = made.runs.last?.last, let e = made.head, hypot(l.x - e.x, l.y - e.y) < 24 * k { made.runs[made.runs.count - 1].append(e) }
                if look.data.contains(.places) {
                    let all = made.runs.flatMap { $0 }
                    for m in places {
                        guard let p = spot(m), let i = icons[ObjectIdentifier(m)] ?? cacheIcon(m) else { continue }
                        let at = CGPoint(x: p.x * k, y: p.y * k)
                        if all.contains(where: { hypot($0.x - at.x, $0.y - at.y) < 40 * k }) { made.icons.append((at, i)) }
                    }
                }
            }
        }
        if (trail.head == nil) != (made.head == nil), let v = map.view(for: head)?.subviews.first { v.isHidden = made.head != nil }
        trail = made
        front.setNeedsDisplay()
    }
    private var icons: [ObjectIdentifier: CGImage] = [:]
    private func cacheIcon(_ m: DroneMark) -> CGImage? {
        let i = Self.icon(m.kind, look.color).cgImage
        icons[ObjectIdentifier(m)] = i
        return i
    }

    // ---------- Vista previa ----------
    func play() {
        guard link == nil, !recording else { return }
        started = CACurrentMediaTime()
        if born == 0 { born = started }
        let l = CADisplayLink(target: Ticker(self), selector: #selector(Ticker.tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)
        l.add(to: .main, forMode: .common)
        link = l
    }
    func stop() { link?.invalidate(); link = nil }
    func restart() { started = CACurrentMediaTime(); show(0) }
    fileprivate func tick() {
        checkReady()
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
        for v in [numbers, front] { v.isHidden = true }
        defer { recording = false; for v in [numbers, front] { v.isHidden = false }; if wasPlaying { play() } }
        let seconds = flight.seconds, total = Int((seconds * Double(VideoFile.fps)).rounded())

        show(0)
        if !ready { try await settle(12) }
        if !ready { throw ShareError(failed ? "El satélite no cargó. Revisá la señal o hacé el video del mapa plano." : "El satélite está tardando mucho. Probá con mejor señal o hacé el video del mapa plano.") }
        let stops = max(16, min(60, Int(seconds * 1.6)))
        for k in 0...stops {
            show(seconds * Double(k) / Double(stops))
            try await wait(0.05)
            try await settle(k == 0 ? 5 : 2)
            progress(0.2 * Double(k) / Double(stops))
        }

        let file = try VideoFile(url, seconds: seconds)
        let over = self.over, prof = self.prof, art = self.art, cards = self.cards, look = self.look, scene = self.scene
        var writing: Task<Void, Error>?
        do {
            show(0)
            try await wait(0.2); try await settle(3)
            var step = 1, i = 0, last: CGImage?, slow = 0
            let t0 = CACurrentMediaTime()
            while i < total {
                if i % step == 0 || last == nil {
                    show(Double(i) / Double(VideoFile.fps))
                    CATransaction.flush()
                    try await wait(0.034)                       // que la pantalla ya tenga este cuadro
                    // Si el mapa nunca dice que terminó, no se le espera tanto en cada cuadro.
                    let done = try await settle(slow > 5 ? 0.06 : 0.4)
                    slow = done ? 0 : slow + 1
                    follow(Double(i) / Double(VideoFile.fps))   // la línea y el punto, donde el mapa los tiene ahora
                    last = try grab(check: i == 0)
                }
                let img = last, trail = self.trail, n = i, t = Double(i) / Double(VideoFile.fps), p = flight.shot(t).progress
                try await writing?.value                         // de a uno: en orden y sin llenar la memoria
                writing = Task.detached(priority: .userInitiated) {
                    try await file.add(n) { c in
                        let all = CGRect(x: 0, y: 0, width: Lienzo.W, height: Lienzo.H)
                        if let img { Lienzo.image(c, img, all) }
                        trail.draw(c, look.color)
                        if let over { Lienzo.image(c, over, all) }
                        ShareArt.draw(c, cards, at: t)
                        art.progress(c, p, profile: prof, cells: scene.cells(p, look.data))
                    }
                }
                i += 1
                // Teléfonos lentos o videos largos: menos posiciones de cámara por segundo.
                if i == 20 { step = max(1, min(2, Int(((CACurrentMediaTime() - t0) / 20 * Double(total) / 240).rounded(.up)))) }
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
    private func wait(_ s: Double) async throws { try await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    // Hasta que el mapa termine de cargar lo que se ve.
    @discardableResult
    private func settle(_ limit: Double) async throws -> Bool {
        let end = CACurrentMediaTime() + limit
        while pending || !ready {
            checkReady()
            if CACurrentMediaTime() >= end { return false }
            try await wait(0.016)
        }
        return true
    }
    private var afterUpdates = false
    private func grab(check: Bool) throws -> CGImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 3; f.opaque = true; f.preferredRange = .standard
        func shot() -> CGImage? {
            var ok = false
            let img = UIGraphicsImageRenderer(size: Self.size, format: f).image { _ in ok = map.drawHierarchy(in: map.bounds, afterScreenUpdates: afterUpdates) }
            return ok ? img.cgImage : nil
        }
        var g = shot()
        // Si así el teléfono no entrega el mapa, se prueba de la otra forma (más lenta).
        if check, !afterUpdates, g.map(Self.blank) ?? true { afterUpdates = true; g = shot() }
        guard let g else { throw ShareError("No se pudo grabar el vuelo. Probá otra vez o hacé el video del mapa plano.") }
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
