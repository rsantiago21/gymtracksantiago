// El vuelo de dron sobre el satélite 3D de Apple. La vista previa y el video
// salen del mismo mapa: lo que se ve es lo que queda grabado. El mapa dice dónde
// cae cada marca de la ruta sobre el terreno, y la línea se dibuja encima.
import GymTrackCore
import MapKit
import UIKit

// Marca invisible: solo sirve para saber dónde cae ese lugar en la pantalla.
private final class DroneMark: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    init(_ lat: Double, _ lon: Double) { coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

// Dónde quedó todo en un cuadro, en el lienzo de 1080×1920.
private struct DroneLayout {
    var marks: [CGPoint?] = [], points: [CGPoint?] = []
    var head: CGPoint?
    var progress = 0.0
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
    // El mapa se dibuja más grande y se achica: Apple deja inclinar la cámara
    // según el tamaño, y así se puede volar inclinado desde más lejos.
    private static let zoom = 1.5

    let box = UIView(frame: CGRect(origin: .zero, size: size))
    private(set) var ready = false               // ya se vio el terreno completo una vez
    private(set) var recording = false
    var onReady: (() -> Void)?

    private let map = MKMapView(frame: CGRect(x: 0, y: 0, width: size.width * zoom, height: size.height * zoom))
    private let art: ShareArt, scene: ShareScene
    private var flight: DroneFlight
    private var cards: [ShareCard] = []
    private let images: [String: UIImage]
    private let route: Route
    private let over: CGImage?, prof: CGImage?
    private let overView = UIImageView(), numbers = DroneNumbers(), lineView = DroneNumbers()
    private let head: DroneMark
    private var pending = false, failed = false
    private var link: CADisplayLink?, started = 0.0

    private let trace: RouteTrace
    private let marks: [DroneMark], points: [DroneMark], icons: [CGImage?]
    private var last: DroneShot?

    init(_ route: Route, _ art: ShareArt, images: [String: UIImage], seconds: Double) {
        self.route = route; self.art = art; scene = art.scene; self.images = images
        flight = DroneFlight(art.scene, seconds: seconds)
        over = art.frameOverlay(credit: nil, light: true)
        prof = art.profileImage()
        let s = flight.shots[0]
        head = DroneMark(s.headLat, s.headLon)
        trace = RouteTrace(art.scene, step: DroneFlight(art.scene, seconds: 60).distance * 0.06)   // sirve para todas las duraciones
        marks = trace.marks.map { DroneMark($0.lat, $0.lon) }
        points = route.waypoints.map { DroneMark($0.lat, $0.lon) }
        icons = route.waypoints.map { Self.icon($0.type).cgImage }
        super.init()
        makeCards()
        setUpMap()
        overView.frame = box.bounds
        overView.image = over.map { UIImage(cgImage: $0) }
        for v in [numbers, lineView] { v.frame = box.bounds; v.isOpaque = false; v.backgroundColor = .clear }
        map.transform = CGAffineTransform(scaleX: 1 / Self.zoom, y: 1 / Self.zoom)
        map.center = CGPoint(x: box.bounds.midX, y: box.bounds.midY)
        box.addSubview(map); box.addSubview(lineView); box.addSubview(overView); box.addSubview(numbers)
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
        // La marca y el aviso legal de Apple, lejos de las esquinas redondas.
        map.insetsLayoutMarginsFromSafeArea = false
        map.layoutMargins = UIEdgeInsets(top: 8, left: 26, bottom: 16, right: 26)
        map.addAnnotations(marks); map.addAnnotations(points); map.addAnnotation(head)
    }
    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        guard annotation is DroneMark else { return nil }
        let v = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
        v.frame = CGRect(x: 0, y: 0, width: 2, height: 2)
        v.displayPriority = .required
        v.collisionMode = .none
        v.isAccessibilityElement = false
        return v
    }
    private static func icon(_ t: WaypointType) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1; f.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 66, height: 66), format: f).image { r in
            Lienzo.dot(r.cgContext, CGPoint(x: 33, y: 33), 28, Lienzo.color(t.hex), width: 5)
            let s = UIImage(systemName: t.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 26, weight: .bold))?.withTintColor(UIColor(hexRGB: "#0b0d10"), renderingMode: .alwaysOriginal)
            if let s { s.draw(at: CGPoint(x: 33 - s.size.width / 2, y: 33 - s.size.height / 2)) }
        }
    }

    // ---------- La línea sobre el terreno ----------
    // Las marcas a la vista ya vienen con la altura del terreno; para las que
    // quedan afuera se usa el corrimiento de la vecina más cercana.
    private func layout(_ s: DroneShot) -> DroneLayout {
        let k = CGFloat(Lienzo.W) / map.bounds.width
        func flat(_ m: DroneMark) -> CGPoint? {
            guard DroneFlight.depth(s, lat: m.coordinate.latitude, lon: m.coordinate.longitude) > 0.15 else { return nil }
            let p = map.convert(m.coordinate, toPointTo: map)
            return p.x.isFinite && p.y.isFinite && abs(p.x) < 20000 && abs(p.y) < 20000 ? p : nil
        }
        func seen(_ m: DroneMark) -> CGPoint? {
            guard let v = map.view(for: m), let up = v.superview else { return nil }
            return map.convert(v.center, from: up)
        }
        func scaled(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * k, y: p.y * k) }
        let base = marks.map(flat)
        var shift: [CGPoint?] = marks.indices.map { i in
            guard let b = base[i], let v = seen(marks[i]), abs(v.x - b.x) < 300, abs(v.y - b.y) < 500 else { return nil }
            return CGPoint(x: v.x - b.x, y: v.y - b.y)
        }
        // Una marca suelta mal puesta no debe hacer un pico en la línea.
        let raw = shift
        func mid(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat) -> CGFloat { max(min(a, b), min(max(a, b), c)) }
        if raw.count > 2 {
            for i in 1..<(raw.count - 1) {
                if let a = raw[i - 1], let b = raw[i], let c = raw[i + 1] { shift[i] = CGPoint(x: mid(a.x, b.x, c.x), y: mid(a.y, b.y, c.y)) }
            }
        }
        var before: (Int, CGPoint)?, fromBefore = [(Int, CGPoint)?](repeating: nil, count: shift.count)
        for i in shift.indices { if let v = shift[i] { before = (i, v) }; fromBefore[i] = before }
        var after: (Int, CGPoint)?
        var out = DroneLayout()
        out.progress = s.progress
        out.marks = [CGPoint?](repeating: nil, count: marks.count)
        for i in shift.indices.reversed() {
            if let v = shift[i] { after = (i, v) }
            guard let b = base[i] else { continue }
            var d = CGPoint.zero
            if let p = fromBefore[i], let n = after { d = i - p.0 <= n.0 - i ? p.1 : n.1 } else if let one = fromBefore[i] ?? after { d = one.1 }
            out.marks[i] = scaled(CGPoint(x: b.x + d.x, y: b.y + d.y))
        }
        out.points = points.map { m in flat(m) == nil ? nil : seen(m).map(scaled) }
        out.head = (seen(head) ?? flat(head)).map(scaled)
        return out
    }
    nonisolated private static func draw(_ c: CGContext, _ l: DroneLayout, _ trace: RouteTrace, _ total: Double, _ icons: [CGImage?]) {
        guard !l.marks.isEmpty else { return }
        let parts = trace.strokes(l.marks, done: total * l.progress), w = 13.0
        c.saveGState()
        c.setLineJoin(.round); c.setLineCap(.round)
        c.beginPath()
        parts.rest.forEach { c.addLines(between: $0) }; parts.done.forEach { c.addLines(between: $0.points) }
        c.setStrokeColor(Lienzo.dark(0.6)); c.setLineWidth(w + 9); c.strokePath()
        c.beginPath(); parts.rest.forEach { c.addLines(between: $0) }
        c.setStrokeColor(Lienzo.white(0.85)); c.setLineWidth(w * 0.55); c.strokePath()
        c.setLineWidth(w)
        for cap in [CGLineCap.round, .butt] {
            c.setLineCap(cap)
            for s in parts.done { c.setStrokeColor(Lienzo.color(ShareScene.hex(s.color))); c.beginPath(); c.addLines(between: s.points); c.strokePath() }
        }
        c.restoreGState()
        if let a = l.marks.first ?? nil { Lienzo.dot(c, a, 13, Lienzo.color("#4ade80")) }
        if let z = l.marks.last ?? nil { Lienzo.dot(c, z, 13, Lienzo.color("#ff6464")) }
        for (i, p) in l.points.enumerated() { if let p, let img = icons[i] { Lienzo.image(c, img, CGRect(x: p.x - 33, y: p.y - 33, width: 66, height: 66)) } }
        if let h = l.head {
            c.setFillColor(Lienzo.white(0.3)); c.fillEllipse(in: CGRect(x: h.x - 38, y: h.y - 38, width: 76, height: 76))
            Lienzo.dot(c, h, 20, Lienzo.color("#0ee8e1"), width: 7)
        }
    }
    private func showLine(_ l: DroneLayout) {
        let trace = self.trace, total = scene.total, icons = self.icons
        lineView.paint = { Self.draw($0, l, trace, total, icons) }
        lineView.setNeedsDisplay()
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
        map.camera = MKMapCamera(lookingAtCenter: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon), fromDistance: s.distance, pitch: s.pitch, heading: s.heading)
        head.coordinate = CLLocationCoordinate2D(latitude: s.headLat, longitude: s.headLon)
        last = s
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
        // El mapa todavía muestra el cuadro anterior: la línea va con ese.
        if let last { showLine(layout(last)) }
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
        let over = self.over, prof = self.prof, art = self.art, cards = self.cards, trace = self.trace, icons = self.icons, length = scene.total
        var writing: Task<Void, Error>?
        do {
            show(0)
            try await wait(0.2); try await settle(3)
            var step = 1, i = 0, last: CGImage?, line = DroneLayout(), spare = 25.0       // segundos de espera extra en total
            let t0 = CACurrentMediaTime()
            while i < total {
                if i % step == 0 || last == nil {
                    show(Double(i) / Double(VideoFile.fps))
                    CATransaction.flush()
                    try await wait(0.034)                       // que la pantalla ya tenga este cuadro
                    try await settle(0.5)
                    var got = try grab(check: i == 0)
                    // Pedazos del satélite sin cargar (se ven grises): se espera un poco más.
                    let from = CACurrentMediaTime(), most = min(spare, 2)
                    while Self.hasHoles(got) && CACurrentMediaTime() - from < most { try await wait(0.15); got = try grab(check: false) }
                    spare -= max(0, CACurrentMediaTime() - from)
                    last = got
                    line = layout(flight.shot(Double(i) / Double(VideoFile.fps)))
                    showLine(line)
                }
                let img = last, l = line, n = i, t = Double(i) / Double(VideoFile.fps), p = flight.shot(t).progress
                try await writing?.value                         // de a uno: en orden y sin llenar la memoria
                writing = Task.detached(priority: .userInitiated) {
                    try await file.add(n) { c in
                        let all = CGRect(x: 0, y: 0, width: Lienzo.W, height: Lienzo.H)
                        if let img { Lienzo.image(c, img, all) }
                        Self.draw(c, l, trace, length, icons)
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
        let img = UIGraphicsImageRenderer(size: Self.size, format: f).image { _ in ok = map.drawHierarchy(in: CGRect(origin: .zero, size: Self.size), afterScreenUpdates: false) }
        guard ok, let g = img.cgImage else { throw ShareError("No se pudo grabar el vuelo. Probá otra vez o hacé el video del mapa plano.") }
        if check && Self.blank(g) { throw ShareError("No se pudo grabar el vuelo en este teléfono. Hacé el video del mapa plano.") }
        return g
    }
    // Todo de un color: el teléfono no entregó la imagen del mapa.
    private static func blank(_ g: CGImage) -> Bool {
        var lo = 255, hi = 0
        sample(g) { _, y, _, v, _ in if y > 14 && y < 38 { lo = min(lo, v); hi = max(hi, v) } }
        return hi - lo < 6
    }
    // El mapa pinta de gris parejo lo que todavía no bajó.
    private static func hasHoles(_ g: CGImage) -> Bool {
        var n = 0
        sample(g) { _, _, r, g, b in if max(r, g, b) - min(r, g, b) <= 3 && g > 62 && g < 94 { n += 1 } }
        return n > 27 * 48 / 60
    }
    private static func sample(_ g: CGImage, _ each: (Int, Int, Int, Int, Int) -> Void) {
        let w = 27, h = 48
        guard let c = Lienzo.make(Double(w), Double(h), opaque: true) else { return }
        c.interpolationQuality = .none
        c.draw(g, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let d = c.data?.assumingMemoryBound(to: UInt8.self) else { return }
        for y in 0..<h { for x in 0..<w { let i = y * c.bytesPerRow + x * 4; each(x, y, Int(d[i + 2]), Int(d[i + 1]), Int(d[i])) } }
    }
}
