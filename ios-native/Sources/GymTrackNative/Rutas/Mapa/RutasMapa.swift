// El mapa de Rutas. Hay uno solo: las pantallas se lo pasan entre ellas y
// cambian lo que tiene dibujado, así nunca se ve en blanco. Al salir de Rutas
// se guarda unos minutos y después se suelta.
import GymTrackCore
import MapKit
import Network
import SwiftUI

final class PuntoMapa: NSObject, MKAnnotation {
    enum Kind { case waypoint(Waypoint), photo(RoutePhoto), start, end, probe, me }
    @objc dynamic var coordinate: CLLocationCoordinate2D
    let kind: Kind
    init(_ lat: Double, _ lon: Double, _ kind: Kind) { coordinate = .init(latitude: lat, longitude: lon); self.kind = kind }
}

private final class Linea: MKMultiPolyline {
    var color = UIColor.orange, width: CGFloat = 4.5, alpha: CGFloat = 1, routeId: String?
    static func make(_ segments: [[GeoPoint]], _ color: UIColor, width: CGFloat, alpha: CGFloat = 1, id: String? = nil) -> Linea {
        let l = Linea(segments.filter { $0.count > 1 }.map { s in
            let c = s.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
            return MKPolyline(coordinates: c, count: c.count)
        })
        l.color = color; l.width = width; l.alpha = alpha; l.routeId = id
        return l
    }
}

// La línea que se está grabando: crece con cada lectura sin parpadear.
private final class LineaViva: NSObject, MKOverlay {
    let coordinate = CLLocationCoordinate2D(latitude: 0, longitude: 0)
    let boundingMapRect = MKMapRect.world
}
private final class DibujoVivo: MKOverlayRenderer {
    private let lock = NSLock()
    private var parts: [[MKMapPoint]] = []
    func set(_ segments: [[GeoPoint]]) {
        let new = segments.map { $0.map { MKMapPoint(CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)) } }
        lock.lock(); let old = parts; parts = new; lock.unlock()
        // Se vuelve a dibujar solo donde cambió (el final de la línea).
        var r = MKMapRect.null
        for i in 0..<max(old.count, new.count) {
            let a = i < old.count ? old[i] : [], b = i < new.count ? new[i] : []
            guard a.count != b.count || a.last?.x != b.last?.x || a.last?.y != b.last?.y else { continue }
            var k = 0
            while k < min(a.count, b.count), a[k].x == b[k].x, a[k].y == b[k].y { k += 1 }
            for p in a[max(0, min(k - 1, a.count))...] + b[max(0, min(k - 1, b.count))...] { r = r.union(MKMapRect(x: p.x, y: p.y, width: 1, height: 1)) }
        }
        if !r.isNull { let m = 40 * MKMapPointsPerMeterAtLatitude(10); setNeedsDisplay(r.insetBy(dx: -m, dy: -m)) }
    }
    override func draw(_ rect: MKMapRect, zoomScale: MKZoomScale, in c: CGContext) {
        lock.lock(); let parts = parts; lock.unlock()
        let near = rect.insetBy(dx: -20 / zoomScale, dy: -20 / zoomScale), p = CGMutablePath()
        for s in parts where s.count > 1 {
            var on = false
            for i in 1..<s.count {
                let box = MKMapRect(x: min(s[i - 1].x, s[i].x), y: min(s[i - 1].y, s[i].y), width: abs(s[i].x - s[i - 1].x), height: abs(s[i].y - s[i - 1].y))
                guard near.intersects(box) else { on = false; continue }
                if !on { p.move(to: point(for: s[i - 1])); on = true }
                p.addLine(to: point(for: s[i]))
            }
        }
        c.setLineJoin(.round); c.setLineCap(.round)
        for (w, col) in [(8.0, UIColor(hexRGB: "#0b0d10", alpha: 0.6)), (4.5, UIColor(hexRGB: "#ff9f4a"))] {
            c.addPath(p); c.setStrokeColor(col.cgColor); c.setLineWidth(w / zoomScale); c.strokePath()
        }
    }
}

@MainActor
final class RutasMapa: NSObject, ObservableObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
    static let shared = RutasMapa()
    private static let styleKey = "rutasVista", offlineKey = "rutasSateliteBajado"

    // Satélite es la vista principal.
    @Published var satellite = Local.d.string(forKey: RutasMapa.styleKey) != "mapa" {
        didSet { Local.d.set(satellite ? "satelite" : "mapa", forKey: Self.styleKey); applyStyle() }
    }
    // Usar el satélite bajado aunque el teléfono diga que hay señal.
    @Published var forceOffline = Local.bool(RutasMapa.offlineKey, false) { didSet { Local.d.set(forceOffline, forKey: Self.offlineKey); applyStyle() } }
    @Published private(set) var following = false
    @Published private(set) var online = true
    @Published private(set) var drawn = false        // ya se vio completo una vez
    var credit: String { satellite ? (usingOffline ? MapTiles.satCredit : "Satélite: Apple Maps") : MapTiles.mapCredit }
    private var usingOffline: Bool { ZonasMapa.shared.hasSatellite && (forceOffline || !online) }

    private(set) var map: MKMapView?
    private var freeing: Task<Void, Never>?
    private var base: MKTileOverlay?
    private var live: (overlay: LineaViva, renderer: DibujoVivo)?
    private var liveSegments: [[GeoPoint]] = []
    private var lines: [Linea] = []
    private var probe: PuntoMapa?, me: PuntoMapa?
    private var onPick: ((String) -> Void)?, onPhoto: ((RoutePhoto) -> Void)?
    private var programmatic = false
    private let monitor = NWPathMonitor()

    private override init() {
        super.init()
        monitor.pathUpdateHandler = { [weak self] p in
            let on = p.status == .satisfied
            Task { @MainActor in guard let self, self.online != on else { return }; self.online = on; self.applyStyle() }
        }
        monitor.start(queue: .main)
        // Con poca memoria se suelta si ya se salió de Rutas.
        NotificationCenter.default.addObserver(self, selector: #selector(lowMemory), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }
    @objc private func lowMemory() { if freeing != nil { free() } }

    // ---------- Vida del mapa ----------
    // Se puede llamar antes de abrir Rutas para que ya esté cargado.
    @discardableResult
    func warm() -> MKMapView {
        freeing?.cancel(); freeing = nil
        if let map { return map }
        let m = MKMapView(frame: UIScreen.main.bounds)
        m.delegate = self
        m.isPitchEnabled = false; m.isRotateEnabled = false
        m.showsCompass = false; m.showsScale = false
        m.backgroundColor = UIColor(hexRGB: "#0e1116")
        m.tintColor = UIColor(hexRGB: "#3b82f6")                    // el punto de "acá estás", siempre azul
        m.insetsLayoutMarginsFromSafeArea = false
        m.setRegion(MKCoordinateRegion(center: .init(latitude: 9.75, longitude: -84), latitudinalMeters: 330_000, longitudinalMeters: 330_000), animated: false)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self; tap.cancelsTouchesInView = false
        m.addGestureRecognizer(tap)
        map = m; drawn = false
        applyStyle()
        return m
    }
    func left() {
        freeing?.cancel()
        freeing = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000_000)
            guard !Task.isCancelled else { return }
            self?.free()
        }
    }
    private func free() {
        guard let m = map, m.window == nil else { return }
        clear(); m.showsUserLocation = false; m.delegate = nil; m.removeFromSuperview()
        map = nil; base = nil
    }

    private func applyStyle() {
        guard let m = map else { return }
        if let b = base { m.removeOverlay(b); base = nil }
        if satellite {
            m.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
            if usingOffline { base = SatOverlay() }
        } else {
            let c = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
            c.pointOfInterestFilter = .excludingAll; c.showsTraffic = false
            m.preferredConfiguration = c
            base = TrailOverlay()
        }
        m.overrideUserInterfaceStyle = satellite ? .dark : .light
        if let b = base { m.insertOverlay(b, at: 0, level: .aboveLabels) }
        objectWillChange.send()
    }
    func reloadOffline() { applyStyle() }

    // ---------- Qué se ve ----------
    func clear() {
        guard let m = map else { return }
        lines.forEach { m.removeOverlay($0) }; lines = []
        if let l = live { m.removeOverlay(l.overlay); live = nil }
        liveSegments = []
        m.removeAnnotations(m.annotations.filter { !($0 is MKUserLocation) })
        probe = nil; me = nil; onPick = nil; onPhoto = nil
    }
    private func add(_ l: Linea) { lines.append(l); map?.addOverlay(l, level: .aboveLabels) }

    private static let colors = ["#ff9f4a", "#0ee8e1", "#c084fc", "#4ade80", "#ffd166", "#7cc4ff", "#ff6464"]
    // Todas las rutas; tocar una la abre.
    func showAll(_ items: [RouteItem], pick: @escaping (String) -> Void) {
        warm(); clear()
        for i in items { add(.make(i.route.segments, .black, width: 6, alpha: 0.35)) }
        for (n, i) in items.enumerated() { add(.make(i.route.segments, UIColor(hexRGB: Self.colors[n % Self.colors.count]), width: 3.5, id: i.id)) }
        onPick = pick
    }
    // Una ruta con los colores por pendiente (si trae alturas).
    func show(_ r: Route, runs: [SlopeRun], photo: @escaping (RoutePhoto) -> Void) {
        let m = warm(); clear()
        let segs = r.segments.map { Geo.simplify($0, tol: 1.5) }
        add(.make(segs, UIColor(hexRGB: "#0b0d10"), width: 8, alpha: 0.6))
        if runs.isEmpty { add(.make(segs, UIColor(hexRGB: "#ff9f4a"), width: 4.5)) }
        else {
            // Los rojos encima: donde la ruta pasa dos veces se ve lo más difícil.
            for (k, cls) in SlopeClass.all.enumerated() {
                let own = runs.filter { $0.cls == k }.map(\.points)
                if !own.isEmpty { add(.make(own, UIColor(hexRGB: cls.hex), width: 4.5)) }
            }
        }
        let flat = r.segments.flatMap { $0 }
        if let a = flat.first, let b = flat.last {
            m.addAnnotations([PuntoMapa(b.lat, b.lon, .end), PuntoMapa(a.lat, a.lon, .start)])
        }
        points(r.waypoints, r.photos); onPhoto = photo
    }
    func points(_ w: [Waypoint], _ photos: [RoutePhoto] = []) {
        guard let m = map else { return }
        m.removeAnnotations(m.annotations.filter { if case .waypoint? = ($0 as? PuntoMapa)?.kind { return true }; if case .photo? = ($0 as? PuntoMapa)?.kind { return true }; return false })
        m.addAnnotations(w.map { PuntoMapa($0.lat, $0.lon, .waypoint($0)) })
        m.addAnnotations(photos.compactMap { p in p.lat.flatMap { la in p.lon.map { PuntoMapa(la, $0, .photo(p)) } } })
    }
    func guide(_ segments: [[GeoPoint]]) { warm(); add(.make(segments.map { Geo.simplify($0, tol: 1.5) }, UIColor(hexRGB: "#c084fc"), width: 6.5, alpha: 0.75)) }
    func setLive(_ segments: [[GeoPoint]]) {
        guard let m = map else { return }
        liveSegments = segments
        if live == nil {
            let o = LineaViva(); live = (o, DibujoVivo(overlay: o)); m.addOverlay(o, level: .aboveLabels)
        }
        live?.renderer.set(segments)
    }
    // El lugar que se está tocando en el perfil de altura.
    func setProbe(_ lat: Double, _ lon: Double) {
        guard let m = map else { return }
        let c = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        if let p = probe { p.coordinate = c } else { let p = PuntoMapa(lat, lon, .probe); probe = p; m.addAnnotation(p) }
        if !m.visibleMapRect.contains(MKMapPoint(c)) { m.setCenter(c, animated: true) }
    }
    // Posición inventada (solo en el iPhone simulado).
    func setDemoMe(_ lat: Double, _ lon: Double) {
        guard let m = map else { return }
        if let p = me { p.coordinate = .init(latitude: lat, longitude: lon) } else { let p = PuntoMapa(lat, lon, .me); me = p; m.addAnnotation(p) }
    }

    func fit(_ b: GeoBox?, _ pad: UIEdgeInsets, animated: Bool = false) {
        guard let m = map, let b else { return }
        let a = MKMapPoint(.init(latitude: b.north, longitude: b.west)), c = MKMapPoint(.init(latitude: b.south, longitude: b.east))
        var r = MKMapRect(x: a.x, y: a.y, width: max(1, c.x - a.x), height: max(1, c.y - a.y))
        // Una ruta muy corta no acerca más de unos 250 m.
        let least = 250 * MKMapPointsPerMeterAtLatitude((b.north + b.south) / 2)
        if r.width < least && r.height < least { r = r.insetBy(dx: (r.width - least) / 2, dy: (r.height - least) / 2) }
        if following { setFollowing(false) }
        // MapKit ya deja libre lo de los márgenes: solo se le suma lo que falta.
        let k = m.layoutMargins
        m.setVisibleMapRect(r, edgePadding: UIEdgeInsets(top: max(0, pad.top - k.top), left: max(0, pad.left - k.left), bottom: max(0, pad.bottom - k.bottom), right: max(0, pad.right - k.right)), animated: animated)
    }
    var visibleBox: GeoBox? {
        guard let r = map?.visibleMapRect else { return nil }
        let a = r.origin.coordinate, b = MKMapPoint(x: r.maxX, y: r.maxY).coordinate
        return GeoBox(west: a.longitude, south: b.latitude, east: b.longitude, north: a.latitude)
    }

    // ---------- Mi posición ----------
    func showMe(_ on: Bool) { map?.showsUserLocation = on && !Demo.fakeRoute }
    func setFollowing(_ on: Bool) {
        guard let m = map else { return }
        if on {
            showMe(true)
            // Seguir desde muy lejos no sirve: primero se acerca.
            let c = Demo.fakeRoute ? me?.coordinate : RouteSession.shared.last.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) } ?? m.userLocation.location?.coordinate
            if let c, m.region.span.latitudeDelta > 0.012 { m.setRegion(MKCoordinateRegion(center: c, latitudinalMeters: 450, longitudinalMeters: 450), animated: false) }
            else if Demo.fakeRoute, let c { m.setCenter(c, animated: false) }
        }
        if !Demo.fakeRoute { m.setUserTrackingMode(on ? .follow : .none, animated: true) }
        following = on
    }

    // ---------- MapKit ----------
    func mapViewDidFinishRenderingMap(_ m: MKMapView, fullyRendered: Bool) { if !drawn, m.window != nil { drawn = true } }
    func mapView(_ m: MKMapView, didChange mode: MKUserTrackingMode, animated: Bool) { if !Demo.fakeRoute { following = mode != .none } }
    func mapView(_ m: MKMapView, rendererFor o: MKOverlay) -> MKOverlayRenderer {
        if let t = o as? MKTileOverlay { return MKTileOverlayRenderer(tileOverlay: t) }
        if let l = live, o === l.overlay { return l.renderer }
        if let l = o as? Linea {
            let r = MKMultiPolylineRenderer(multiPolyline: l)
            r.strokeColor = l.color; r.lineWidth = l.width; r.alpha = l.alpha; r.lineJoin = .round; r.lineCap = .round
            return r
        }
        return MKOverlayRenderer(overlay: o)
    }
    func mapView(_ m: MKMapView, viewFor a: MKAnnotation) -> MKAnnotationView? {
        guard let p = a as? PuntoMapa else { return nil }
        let v = m.dequeueReusableAnnotationView(withIdentifier: "punto") as? PuntoVista ?? PuntoVista(annotation: a, reuseIdentifier: "punto")
        v.annotation = a; v.paint(p.kind)
        return v
    }
    func mapView(_ m: MKMapView, didSelect a: MKAnnotation) {
        guard case .photo(let p)? = (a as? PuntoMapa)?.kind else { return }
        m.deselectAnnotation(a, animated: false)
        onPhoto?(p)
    }
    // Tocar una línea abre esa ruta.
    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard let m = map, let onPick else { return }
        let at = g.location(in: m)
        var best: (Double, String)?
        for l in lines { if let id = l.routeId {
            for line in l.polylines {
                let pts = line.points()
                for i in 1..<max(1, line.pointCount) {
                    let a = m.convert(pts[i - 1].coordinate, toPointTo: m), b = m.convert(pts[i].coordinate, toPointTo: m)
                    let dx = Double(b.x - a.x), dy = Double(b.y - a.y), px = Double(at.x - a.x), py = Double(at.y - a.y)
                    let k = max(0, min(1, (px * dx + py * dy) / max(dx * dx + dy * dy, 0.001)))
                    let ex = k * dx - px, ey = k * dy - py, d = (ex * ex + ey * ey).squareRoot()
                    if d < 24, d < best?.0 ?? .infinity { best = (d, id) }
                }
            }
        } }
        if let id = best?.1 { Haptics.tap(); onPick(id) }
    }
    nonisolated func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }
}

// Puntos sobre el mapa. Al tocarlos, el nombre sale en una etiqueta oscura.
private final class PuntoVista: MKAnnotationView {
    private let dot = UIView(), icon = UIImageView()
    private var tag2: UIView?
    private var title = "", note = ""

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        canShowCallout = false
        addSubview(dot); dot.addSubview(icon)
        icon.contentMode = .scaleAspectFit
        layer.shadowColor = UIColor.black.cgColor; layer.shadowOpacity = 0.5; layer.shadowRadius = 2; layer.shadowOffset = CGSize(width: 0, height: 1)
    }
    required init?(coder: NSCoder) { nil }

    func paint(_ k: PuntoMapa.Kind) {
        setSelected(false, animated: false)
        title = ""; note = ""
        func set(_ size: CGFloat, _ color: UIColor, _ symbol: String?, border: CGFloat, borderColor: UIColor = .white, z: MKAnnotationViewZPriority) {
            // Zona para tocar de 40 pt aunque el punto sea chico.
            let hit: CGFloat = symbol == nil ? size : 40
            frame.size = CGSize(width: hit, height: hit)
            dot.frame = CGRect(x: (hit - size) / 2, y: (hit - size) / 2, width: size, height: size)
            dot.layer.cornerRadius = size / 2; dot.backgroundColor = color
            dot.layer.borderWidth = border; dot.layer.borderColor = borderColor.cgColor
            icon.isHidden = symbol == nil
            icon.image = symbol.flatMap { UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)) }
            icon.tintColor = UIColor(hexRGB: "#0b0d10")
            icon.frame = dot.bounds.insetBy(dx: size * 0.22, dy: size * 0.22)
            zPriority = z
            isEnabled = symbol != nil; isUserInteractionEnabled = symbol != nil
        }
        isAccessibilityElement = true
        switch k {
        case .waypoint(let w):
            set(28, UIColor(hexRGB: w.type.hex), w.type.symbol, border: 2, z: .init(rawValue: 700))
            title = w.name.isEmpty ? w.type.label : w.name; note = w.desc; accessibilityLabel = title
        case .photo: set(28, .white, "camera.fill", border: 2, borderColor: UIColor(hexRGB: "#0b0d10"), z: .init(rawValue: 650)); accessibilityLabel = "Foto"
        case .start: set(15, UIColor(hexRGB: "#4ade80"), nil, border: 2, z: .init(rawValue: 600)); accessibilityLabel = "Inicio"
        case .end: set(15, UIColor(hexRGB: "#ff6464"), nil, border: 2, z: .init(rawValue: 590)); accessibilityLabel = "Final"
        case .probe: set(18, .white, nil, border: 3, borderColor: UIColor(hexRGB: "#0b0d10"), z: .max); isAccessibilityElement = false
        case .me: set(20, UIColor(hexRGB: "#3b82f6"), nil, border: 3, z: .max); accessibilityLabel = "Tu posición"
        }
    }

    override func setSelected(_ on: Bool, animated: Bool) {
        super.setSelected(on, animated: animated)
        tag2?.removeFromSuperview(); tag2 = nil
        guard on, !title.isEmpty else { return }
        let t = NSMutableAttributedString(string: title, attributes: [.font: UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.bold), .foregroundColor: UIColor.white])
        if !note.isEmpty { t.append(NSAttributedString(string: "\n" + note, attributes: [.font: UIFont.preferredFont(forTextStyle: .footnote), .foregroundColor: UIColor(white: 1, alpha: 0.85)])) }
        let label = UILabel(); label.numberOfLines = 6; label.attributedText = t
        let size = label.sizeThatFits(CGSize(width: 220, height: 400)), w = min(220, size.width)
        let box = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
        box.frame = CGRect(x: bounds.midX - w / 2 - 12, y: -size.height - 20, width: w + 24, height: size.height + 18)
        box.layer.cornerRadius = 14; box.clipsToBounds = true
        box.contentView.backgroundColor = UIColor(hexRGB: "#0b0d10", alpha: 0.45)
        label.frame = CGRect(x: 12, y: 9, width: w, height: size.height)
        box.contentView.addSubview(label)
        addSubview(box); tag2 = box
        zPriority = .max
    }
}
private extension UIFont {
    func withWeight(_ w: UIFont.Weight) -> UIFont { UIFont(descriptor: fontDescriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: w]]), size: 0) }
}

// La caja donde cada pantalla muestra el mapa compartido.
struct MapaView: View {
    var insets = EdgeInsets()
    @ObservedObject private var map = RutasMapa.shared
    @State private var late = false
    @Environment(\.colorScheme) private var scheme
    // Que la hora y la señal se lean sobre cualquier mapa.
    private var shade: some View {
        LinearGradient(colors: [(scheme == .light ? Color.white : .black).opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
            .frame(height: 96).allowsHitTesting(false)
    }
    var body: some View {
        MapaBox(insets: insets)
            .overlay(alignment: .top) { shade }
            // Hasta que el mapa cargue, oscuro: MapKit empieza en gris claro.
            .overlay { if !map.drawn, !late { Color(hex: "#0e1116").allowsHitTesting(false).transition(.opacity) } }
            .animation(.easeOut(duration: 0.35), value: map.drawn)
            .task { try? await Task.sleep(nanoseconds: 5_000_000_000); late = true }
    }
}
private struct MapaBox: UIViewRepresentable {
    // Lo que tapan los botones: MapKit corre el centro y su marca legal.
    var insets = EdgeInsets()
    final class Box: UIView {
        var insets = UIEdgeInsets.zero
        override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { take() } }
        func take() {
            let m = RutasMapa.shared.warm()
            if m.superview !== self { m.removeFromSuperview(); addSubview(m); m.frame = bounds }
            if m.layoutMargins != insets { m.layoutMargins = insets }
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            if let m = RutasMapa.shared.map, m.superview === self, m.frame != bounds { m.frame = bounds }
        }
    }
    func makeUIView(context: Context) -> Box { let b = Box(); b.backgroundColor = UIColor(hexRGB: "#0e1116"); b.clipsToBounds = true; return b }
    func updateUIView(_ v: Box, context: Context) {
        v.insets = UIEdgeInsets(top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing)
        if v.window != nil, RutasMapa.shared.map?.superview === v { v.take() }
    }
}
