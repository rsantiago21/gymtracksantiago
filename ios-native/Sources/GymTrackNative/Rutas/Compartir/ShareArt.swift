// Dibuja lo que se comparte de una ruta: el sticker transparente, la imagen
// para Instagram y lo que va encima de los videos. Los mismos dibujos que
// share-draw.js de la web, en un lienzo de 1080×1920.
import CoreText
import GymTrackCore
import UIKit

// ---------- Lienzo ----------
enum Lienzo {
    static let W = ShareScene.width, H = ShareScene.height
    static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    // Con el origen arriba a la izquierda, como en la pantalla.
    static func make(_ w: Double, _ h: Double, opaque: Bool) -> CGContext? {
        let info = CGBitmapInfo.byteOrder32Little.rawValue | (opaque ? CGImageAlphaInfo.noneSkipFirst : .premultipliedFirst).rawValue
        guard let c = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info) else { return nil }
        flip(c, h)
        return c
    }
    static func flip(_ c: CGContext, _ h: Double) { c.translateBy(x: 0, y: h); c.scaleBy(x: 1, y: -1) }
    static func image(_ c: CGContext, _ img: CGImage, _ r: CGRect, alpha: Double = 1) {
        c.saveGState()
        c.setAlpha(alpha)
        c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: 1, y: -1)
        c.draw(img, in: CGRect(origin: .zero, size: r.size))
        c.restoreGState()
    }
    static func color(_ hex: String, _ a: Double = 1) -> CGColor { UIColor(hexRGB: hex, alpha: a).cgColor }
    static func white(_ a: Double) -> CGColor { CGColor(red: 1, green: 1, blue: 1, alpha: a) }
    static func dark(_ a: Double) -> CGColor { CGColor(red: 11 / 255, green: 13 / 255, blue: 16 / 255, alpha: a) }
    static func fade(_ c: CGContext, _ y0: Double, _ y1: Double, _ stops: [(Double, CGColor)]) {
        guard let g = CGGradient(colorsSpace: space, colors: stops.map { $0.1 } as CFArray, locations: stops.map { CGFloat($0.0) }) else { return }
        c.saveGState()
        c.clip(to: CGRect(x: 0, y: y0, width: W, height: y1 - y0))
        c.drawLinearGradient(g, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1), options: [])
        c.restoreGState()
    }
    static func dot(_ c: CGContext, _ p: CGPoint, _ r: Double, _ fill: CGColor, ring: CGColor = white(1), width: Double = 5) {
        let box = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        c.setFillColor(fill); c.fillEllipse(in: box)
        c.setStrokeColor(ring); c.setLineWidth(width); c.strokeEllipse(in: box)
    }

    // ---------- Texto ----------
    enum Align { case left, center }
    struct Style {
        var size: Double, weight = UIFont.Weight.heavy, align = Align.left, color = Lienzo.white(1)
        var halo = false, max = 0.0
    }
    private static func line(_ s: String, _ size: Double, _ weight: UIFont.Weight) -> CTLine {
        // Números del mismo ancho: así no tiemblan mientras suben.
        let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        let key = NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String)
        return CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font, key: true]))
    }
    static func width(_ s: String, _ size: Double, _ weight: UIFont.Weight = .heavy) -> Double {
        CTLineGetTypographicBounds(line(s, size, weight), nil, nil, nil)
    }
    // y es la línea de base. Con halo se lee sobre fotos claras y oscuras.
    static func text(_ c: CGContext, _ s: String, _ x: Double, _ y: Double, _ st: Style) {
        var size = st.size, l = line(s, size, st.weight), w = CTLineGetTypographicBounds(l, nil, nil, nil)
        if st.max > 0, w > st.max {
            size = (size * st.max / w).rounded(.down)
            l = line(s, size, st.weight); w = CTLineGetTypographicBounds(l, nil, nil, nil)
        }
        let at = CGPoint(x: st.align == .center ? x - w / 2 : x, y: y)
        c.saveGState()
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        if st.halo {
            c.saveGState()
            c.setShadow(offset: .zero, blur: size * 0.22, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.55))
            c.setLineJoin(.round); c.setLineWidth(Swift.max(3, size * 0.1)); c.setStrokeColor(dark(0.62))
            c.setTextDrawingMode(.stroke)
            c.textPosition = at; CTLineDraw(l, c)
            c.restoreGState()
            c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        }
        c.setTextDrawingMode(.fill); c.setFillColor(st.color)
        c.textPosition = at; CTLineDraw(l, c)
        c.restoreGState()
    }
    // Hasta dos líneas; si no cabe, termina en puntos.
    static func wrap(_ s: String, _ size: Double, _ max: Double, lines: Int = 2) -> [String] {
        func fits(_ t: String) -> Bool { width(t, size) <= max }
        func cut(_ t: String) -> String {
            var t = t
            while !t.isEmpty && !fits(t + "…") { t.removeLast(); while t.last == " " { t.removeLast() } }
            return t + "…"
        }
        var words = s.split(whereSeparator: \.isWhitespace).map(String.init), out: [String] = []
        while !words.isEmpty && out.count < lines {
            var n = words.count
            while n > 1 && !fits(words[..<n].joined(separator: " ")) { n -= 1 }
            var l = words[..<n].joined(separator: " ")
            words.removeFirst(n)
            if out.count == lines - 1 && !words.isEmpty { l = cut(([l] + words).joined(separator: " ")) } else if !fits(l) { l = cut(l) }
            out.append(l)
        }
        return out
    }

    // El logo de GymTrack y el nombre.
    static func brand(_ c: CGContext, _ cx: Double, _ y: Double, _ h: Double, halo: Bool = false) {
        let lw = h * 1.9, gap = h * 0.36, x = cx - (lw + gap + width("GymTrack", h)) / 2
        Logo.draw(c, in: CGRect(x: x, y: y - h * 0.36 - lw / Logo.ratio / 2, width: lw, height: lw / Logo.ratio), halo: halo)
        text(c, "GymTrack", x + lw + gap, y, Style(size: h, halo: halo))
    }
}

// ---------- La ruta ----------
// Cómo sale el video: un solo color para la ruta, el de la app, y los datos
// que él marcó (Santiago, 30 dic). La imagen y el sticker no lo usan.
struct VideoLook: Equatable, Sendable {
    var color: String
    var data: Set<VideoDatum>
}
struct ShareCard {                       // una foto o un nombre que pasa en el video
    let moment: ShareMoment
    let image: CGImage
    let size: CGSize
}

final class ShareArt: @unchecked Sendable {
    typealias L = Lienzo
    let scene: ShareScene
    let title: [String], titleSize: Double
    let mapTop: Double
    private static let pad = 76.0
    private static let prof = CGRect(x: 76, y: 1196, width: ShareScene.width - 152, height: 150)
    private let profLine: [(p: CGPoint, d: Double)]
    private static let muted = Lienzo.white(0.72)

    init(_ scene: ShareScene) {
        self.scene = scene
        // Se achica un poco para que quepa entero en dos líneas.
        var best: (Double, [String]) = (68, [])
        for size in [68.0, 60, 52] {
            best = (size, L.wrap(scene.name, size, L.W - Self.pad * 2))
            if best.1.last?.hasSuffix("…") != true { break }
        }
        (titleSize, title) = best
        mapTop = title.count > 1 ? 328 + titleSize * 2 + 10 + 58 + 56 : 540
        profLine = scene.profileLine(in: Self.prof)
    }

    // ---------- Línea ----------
    func line(_ c: CGContext, _ v: ShareView, width: Double, casing: Double = 8, color: CGColor? = nil, to end: ShareScene.Head? = nil, glow: Double = 0) {
        let parts = scene.strokes(v, to: end)
        c.saveGState()
        c.setLineJoin(.round); c.setLineCap(.round)
        if casing > 0 {
            c.saveGState()
            if glow > 0 { c.setShadow(offset: .zero, blur: glow, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45)) }
            c.setStrokeColor(L.dark(0.82)); c.setLineWidth(width + casing * 2)
            c.beginPath(); parts.forEach { c.addLines(between: $0.points) }; c.strokePath()
            c.restoreGState()
        }
        c.setLineWidth(width)
        if let color {
            c.setStrokeColor(color)
            c.beginPath(); parts.forEach { c.addLines(between: $0.points) }; c.strokePath()
        } else {
            // Dos pasadas: redonda para que no queden huecos en las curvas y
            // recta para que cada color termine parejo.
            for cap in [CGLineCap.round, .butt] {
                c.setLineCap(cap)
                for s in parts { c.setStrokeColor(L.color(ShareScene.hex(s.color))); c.beginPath(); c.addLines(between: s.points); c.strokePath() }
            }
        }
        c.restoreGState()
    }

    // ---------- Sticker transparente ----------
    func sticker() -> CGImage? {
        let m = 48.0, lineH = scene.stickerHeight, h = m + 20 + lineH + 70 + 190 + 84 + m
        guard let c = L.make(L.W, h, opaque: false) else { return nil }
        let v = scene.view(in: CGRect(x: m + 20, y: m + 20, width: L.W - m * 2 - 40, height: lineH))
        line(c, v, width: 15, casing: 7, glow: 16)
        let cells = scene.stickerCells, colW = (L.W - m * 2) / Double(cells.count), y = m + 20 + lineH + 70
        for (i, cell) in cells.enumerated() {
            let x = m + colW * (Double(i) + 0.5)
            L.text(c, cell.label, x, y + 40, .init(size: 38, weight: .bold, align: .center, halo: true, max: colW - 40))
            L.text(c, cell.value, x, y + 118, .init(size: 76, align: .center, halo: true, max: colW - 40))
        }
        L.brand(c, L.W / 2, h - m - 14, 44, halo: true)
        return c.makeImage()
    }

    // ---------- Marco común de la imagen y los videos ----------
    // Instagram pone sus botones en los ~250 px de arriba y los ~220 de abajo:
    // ahí no va nada que haya que leer.
    private func shade(_ c: CGContext, light: Bool, look: VideoLook? = nil) {
        func d(_ a: Double) -> CGColor { CGColor(red: 8 / 255, green: 10 / 255, blue: 13 / 255, alpha: a) }
        // Con pocos datos marcados se oscurece menos mapa.
        let names = look.map { $0.data.contains(.name) || $0.data.contains(.sub) } ?? true
        L.fade(c, 0, names ? 620 : 400, [(0, d(0.86)), (0.7, d(0.6)), (1, d(0))])
        if let look, !shows(look, .profile), !VideoDatum.numbers.contains(where: { shows(look, $0) }) {
            L.fade(c, 1700, L.H, [(0, d(0)), (0.6, d(0.45)), (1, d(light ? 0.3 : 0.6))])
            return
        }
        // light: abajo del todo queda claro para que se lea la marca del mapa de Apple.
        L.fade(c, 1080, L.H, light ? [(0, d(0)), (0.22, d(0.6)), (0.4, d(0.84)), (0.72, d(0.84)), (0.93, d(0.3)), (1, d(0.3))]
            : [(0, d(0)), (0.22, d(0.6)), (0.4, d(0.88)), (1, d(0.95))])
    }
    private func shows(_ look: VideoLook, _ k: VideoDatum) -> Bool { look.data.contains(k) && scene.available(places: true).contains(k) }
    private func header(_ c: CGContext, look: VideoLook? = nil) {
        L.brand(c, L.W / 2, 296, 40)
        let lh = titleSize + 10, named = look?.data.contains(.name) ?? true
        if named { for (i, l) in title.enumerated() { L.text(c, l, L.W / 2, 328 + titleSize + Double(i) * lh, .init(size: titleSize, align: .center)) } }
        guard look?.data.contains(.sub) ?? true else { return }
        let sub = [scene.sport, scene.date].filter { !$0.isEmpty }.joined(separator: " · ")
        L.text(c, sub, L.W / 2, named ? 328 + titleSize + Double(max(0, title.count - 1)) * lh + 58 : 372, .init(size: 36, weight: .semibold, align: .center, color: L.white(0.78)))
    }
    // Una sola línea, chica y abajo del todo.
    private func credit(_ c: CGContext, _ text: String) {
        L.text(c, text, L.W / 2, L.H - 26, .init(size: 22, weight: .medium, align: .center, color: L.white(0.62), max: L.W - 80))
    }

    // color: todo de uno (el video). Sin él, los colores por pendiente (la imagen).
    private func profile(_ c: CGContext, faint: Bool, color one: String? = nil) {
        guard let a = profLine.first, let z = profLine.last else { return }
        let base = Self.prof.maxY + 14
        c.saveGState()
        c.setLineJoin(.round); c.setLineCap(.round)
        c.beginPath()
        c.move(to: CGPoint(x: a.p.x, y: base))
        profLine.forEach { c.addLine(to: $0.p) }
        c.addLine(to: CGPoint(x: z.p.x, y: base)); c.closePath()
        c.setFillColor(L.white(faint ? 0.1 : 0.2)); c.fillPath()
        c.setLineWidth(6)
        if faint || one != nil {
            c.setStrokeColor(faint ? L.white(0.4) : L.color(one!)); c.beginPath(); c.addLines(between: profLine.map(\.p)); c.strokePath()
        } else {
            // El color de cada pedazo sale de la línea, a la misma distancia.
            var run = [a.p], color: Int?, j = 1, prev = a
            func paint() {
                guard run.count > 1, let k = color else { return }
                c.setStrokeColor(L.color(ShareScene.hex(k))); c.beginPath(); c.addLines(between: run); c.strokePath()
            }
            for q in profLine.dropFirst() {
                let mid = (q.d + prev.d) / 2
                while j < scene.path.count - 1 && scene.path[j].d < mid { j += 1 }
                let k = scene.path[j].color
                if k != color { paint(); color = k; run = [prev.p] }
                run.append(q.p); prev = q
            }
            paint()
        }
        c.restoreGState()
    }
    // Los números del video: hasta tres por fila y dos filas, alineadas.
    private func cells(_ c: CGContext, _ list: [ShareCell], under: Bool) {
        let rows = VideoDatum.rows(list.count), colW = (L.W - Self.pad * 2) / Double(max(1, rows.first ?? 1))
        var i = 0
        for (n, count) in rows.enumerated() {
            let y = (under ? 1452.0 : 1360) + Double(n) * 134
            for k in 0..<count {
                let x = Self.pad + Double(k) * colW, cell = list[i]
                L.text(c, cell.label, x, y, .init(size: 34, weight: .semibold, color: Self.muted, max: colW - 24))
                L.text(c, cell.value, x, y + 74, .init(size: 68, max: colW - 24))
                i += 1
            }
        }
    }

    // ---------- Imagen para la historia ----------
    func card(_ bg: SatImage?) -> CGImage? {
        guard let c = L.make(L.W, L.H, opaque: true) else { return nil }
        c.interpolationQuality = .high
        background(c, bg?.image, CGRect(x: 0, y: 0, width: L.W, height: L.H))
        shade(c, light: bg?.source == .apple)
        let v = scene.view(in: FlatFlight.rect(mapTop: mapTop), minMpp: 1.2)
        line(c, v, width: 13, casing: 6, glow: 12)
        L.dot(c, v.point(scene.path[0]), 15, L.color("#4ade80"))
        L.dot(c, v.point(scene.path[scene.path.count - 1]), 15, L.color("#ff6464"))
        header(c)
        profile(c, faint: false)
        let list = scene.cardCells, cols = list.count > 1 ? 2 : 1, colW = (L.W - Self.pad * 2) / Double(cols)
        for (i, cell) in list.enumerated() {
            let x = Self.pad + Double(i % cols) * colW, y = (profLine.isEmpty ? 1330.0 : 1430) + Double(i / cols) * 140
            L.text(c, cell.label, x, y, .init(size: 34, weight: .semibold, color: Self.muted))
            L.text(c, cell.value, x, y + 72, .init(size: 74, max: colW - 30))
        }
        if let t = bg?.credit { credit(c, t) }
        return c.makeImage()
    }
    private func background(_ c: CGContext, _ img: CGImage?, _ r: CGRect) {
        if let img {
            L.image(c, img, r)
            c.setFillColor(CGColor(red: 8 / 255, green: 10 / 255, blue: 13 / 255, alpha: 0.16))
            c.fill(CGRect(x: 0, y: 0, width: L.W, height: L.H))
        } else {
            L.fade(c, 0, L.H, [(0, L.color("#14202a")), (0.55, L.color("#0e1116")), (1, L.color("#0a0c10"))])
        }
    }

    // ---------- Lo que va encima de los videos ----------
    // Lo que no cambia se dibuja una sola vez.
    func frameOverlay(credit text: String?, light: Bool, look: VideoLook) -> CGImage? {
        guard let c = L.make(L.W, L.H, opaque: false) else { return nil }
        shade(c, light: light, look: look); header(c, look: look)
        if look.data.contains(.profile) { profile(c, faint: true) }
        if let text { credit(c, text) }
        return c.makeImage()
    }
    func profileImage(_ look: VideoLook) -> CGImage? {
        guard !profLine.isEmpty, look.data.contains(.profile), let c = L.make(L.W, L.H, opaque: false) else { return nil }
        profile(c, faint: false, color: look.color)
        return c.makeImage()
    }
    // El perfil pintado hasta donde va el punto, y los números.
    func progress(_ c: CGContext, _ p: Double, profile img: CGImage?, cells list: [ShareCell]) {
        if let img, let last = profLine.last {
            let x = Self.prof.minX + Self.prof.width * p
            if p > 0 {
                c.saveGState()
                c.clip(to: CGRect(x: 0, y: Self.prof.minY - 20, width: x, height: Self.prof.height + 60))
                L.image(c, img, CGRect(x: 0, y: 0, width: L.W, height: L.H))
                c.restoreGState()
            }
            let d = last.d * p, j = max(1, profLine.firstIndex { $0.d >= d } ?? profLine.count - 1)
            let a = profLine[j - 1], b = profLine[j], u = b.d > a.d ? max(0, min(1, (d - a.d) / (b.d - a.d))) : 1
            L.dot(c, CGPoint(x: x, y: a.p.y + (b.p.y - a.p.y) * u), 12, L.white(1), ring: L.dark(1))
        }
        cells(c, list, under: img != nil)
    }
    // ---------- Fotos y nombres ----------
    static func cardImage(_ m: ShareMoment, photo: UIImage?) -> ShareCard? {
        let icon = UIImage(systemName: m.type.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 26, weight: .bold))?
            .withTintColor(UIColor(hexRGB: "#0b0d10"), renderingMode: .alwaysOriginal)
        let name = L.wrap(m.label, 32, 420, lines: 1).first ?? "", textW = L.width(name, 32, .bold)
        let pic = photo.map { p -> CGSize in
            let r = max(0.75, min(1.5, p.size.width / max(1, p.size.height)))
            return r >= 1 ? CGSize(width: 390, height: 390 / r) : CGSize(width: 300 * r, height: 300)
        }
        let pill = CGSize(width: 64 + textW + 28, height: 60), m0 = 20.0
        let size = CGSize(width: max(pic?.width ?? 0, pill.width) + m0 * 2, height: (pic.map { $0.height + 14 } ?? 0) + pill.height + m0 * 2)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1; f.opaque = false
        let img = UIGraphicsImageRenderer(size: size, format: f).image { r in
            let c = r.cgContext
            if let photo, let pic {
                let box = CGRect(x: m0, y: m0, width: pic.width, height: pic.height), path = UIBezierPath(roundedRect: box, cornerRadius: 26)
                c.saveGState(); c.setShadow(offset: .zero, blur: 16, color: UIColor.black.withAlphaComponent(0.5).cgColor)
                UIColor.black.setFill(); path.fill(); c.restoreGState()
                c.saveGState(); path.addClip()
                let k = max(box.width / photo.size.width, box.height / photo.size.height), w = photo.size.width * k, h = photo.size.height * k
                photo.draw(in: CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h))
                c.restoreGState()
                UIColor.white.setStroke(); path.lineWidth = 6; path.stroke()
            }
            let y = size.height - m0 - pill.height, box = CGRect(x: m0, y: y, width: pill.width, height: pill.height)
            c.saveGState(); c.setShadow(offset: .zero, blur: 12, color: UIColor.black.withAlphaComponent(0.45).cgColor)
            c.setFillColor(L.dark(0.78)); c.addPath(CGPath(roundedRect: box, cornerWidth: 30, cornerHeight: 30, transform: nil)); c.fillPath(); c.restoreGState()
            c.setFillColor(L.color(m.type.hex)); c.fillEllipse(in: CGRect(x: box.minX + 8, y: y + 8, width: 44, height: 44))
            if let icon { icon.draw(in: CGRect(x: box.minX + 30 - min(28, icon.size.width) / 2, y: y + 30 - min(28, icon.size.height) / 2, width: min(28, icon.size.width), height: min(28, icon.size.height))) }
            L.text(c, name, box.minX + 64, y + 41, .init(size: 32, weight: .bold))
        }
        return img.cgImage.map { ShareCard(moment: m, image: $0, size: size) }
    }
    static func draw(_ c: CGContext, _ cards: [ShareCard], at t: Double) {
        for k in cards {
            let a = k.moment.alpha(t)
            guard a > 0 else { continue }
            let e = shareEase(a)
            Lienzo.image(c, k.image, CGRect(x: pad - 20, y: 1150 - k.size.height + (1 - e) * 26, width: k.size.width, height: k.size.height), alpha: e)
        }
    }
}

// ---------- Video plano ----------
// El mapa visto desde arriba, como el de la web.
final class FlatArt: @unchecked Sendable {
    let art: ShareArt, flight: FlatFlight, bg: CGImage?, look: VideoLook
    private let over: CGImage?, prof: CGImage?, credit: String?
    private let plans: [Double: [ShareCard]]              // qué foto o nombre pasa y cuándo, por duración

    convenience init(_ art: ShareArt, _ route: Route, bg: SatImage?, photos: [String: UIImage], lengths: [Int], credit: Bool, look: VideoLook) {
        var made: [String: ShareCard] = [:], plans: [Double: [ShareCard]] = [:]
        for n in lengths {
            let s = Double(n)
            plans[s] = ShareMoment.plan(route, total: art.scene.total, intro: FlatFlight.intro, end: s - FlatFlight.outro).compactMap { m in
                if made[m.id] == nil { made[m.id] = ShareArt.cardImage(m, photo: photos[m.id]) }
                return made[m.id].map { ShareCard(moment: m, image: $0.image, size: $0.size) }
            }
        }
        self.init(art, FlatFlight(art.scene, mapTop: art.mapTop), bg?.image, credit ? bg?.credit : nil, plans, look)
    }
    private init(_ art: ShareArt, _ flight: FlatFlight, _ bg: CGImage?, _ credit: String?, _ plans: [Double: [ShareCard]], _ look: VideoLook) {
        self.art = art; self.flight = flight; self.bg = bg; self.credit = credit; self.plans = plans; self.look = look
        over = art.frameOverlay(credit: credit, light: false, look: look)
        prof = art.profileImage(look)
    }
    // El mismo video con otros datos marcados.
    func with(_ look: VideoLook) -> FlatArt { FlatArt(art, flight, bg, credit, plans, look) }
    func draw(_ c: CGContext, _ t: Double, seconds: Double) {
        let W = Lienzo.W, H = Lienzo.H, s = art.scene, f = flight.frame(t, seconds: seconds), v = f.view
        c.interpolationQuality = .medium
        if let bg {
            Lienzo.image(c, bg, CGRect(x: f.ox, y: f.oy, width: W * f.zoom, height: H * f.zoom))
            c.setFillColor(CGColor(red: 8 / 255, green: 10 / 255, blue: 13 / 255, alpha: 0.16)); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
        } else {
            Lienzo.fade(c, 0, H, [(0, Lienzo.color("#14202a")), (0.55, Lienzo.color("#0e1116")), (1, Lienzo.color("#0a0c10"))])
        }
        let w = 12 + 3 * f.near
        art.line(c, v, width: w * 0.55, casing: 0, color: Lienzo.white(0.42))
        if f.p > 0 { art.line(c, v, width: w, casing: 6, color: Lienzo.color(look.color), to: f.p < 1 ? f.head : nil) }
        Lienzo.dot(c, v.point(s.path[0]), 13, Lienzo.color("#4ade80"))
        let head = v.point(f.head.x, f.head.y)
        c.setFillColor(Lienzo.white(0.28)); c.fillEllipse(in: CGRect(x: head.x - 34, y: head.y - 34, width: 68, height: 68))
        Lienzo.dot(c, head, 17, Lienzo.color(look.color), width: 7)
        if let over { Lienzo.image(c, over, CGRect(x: 0, y: 0, width: W, height: H)) }
        if look.data.contains(.places) { ShareArt.draw(c, plans[seconds] ?? [], at: t) }
        art.progress(c, f.p, profile: prof, cells: s.cells(f.p, look.data))
    }
}
